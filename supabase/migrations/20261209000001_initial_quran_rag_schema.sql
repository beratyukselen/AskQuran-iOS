-- Initial AskQuran RAG schema for Supabase (PostgreSQL + pgvector)
-- Provides:
--   1. `quran_verses`       — 6,236 canonical verses with Turkish + English full-text search indexes
--   2. `verse_embeddings`   — 768-dim L2-normalized gemini-embedding-001 vectors with HNSW cosine index
--   3. `semantic_cache`     — High-similarity answer cache to minimize latency & LLM spend
--   4. `response_reports`   — App Store compliant user flagging table
--   5. `hybrid_search_verses` & `match_semantic_cache` RPC functions using Reciprocal Rank Fusion (RRF)

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- ---------------------------------------------------------------------------
-- 1. Canonical Verses Table (mirrors bundled offline quran.sqlite)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.quran_verses (
    id INTEGER PRIMARY KEY CHECK (id BETWEEN 1 AND 6236),
    surah_id INTEGER NOT NULL CHECK (surah_id BETWEEN 1 AND 114),
    verse_number INTEGER NOT NULL CHECK (verse_number >= 1),
    reference TEXT GENERATED ALWAYS AS (surah_id::text || ':' || verse_number::text) STORED,
    surah_name_tr TEXT NOT NULL,
    surah_name_en TEXT NOT NULL,
    arabic_text TEXT NOT NULL,
    text_tr TEXT NOT NULL,
    text_en TEXT NOT NULL,
    search_tsv_tr TSVECTOR GENERATED ALWAYS AS (
        to_tsvector('turkish', coalesce(surah_name_tr, '') || ' ' || coalesce(text_tr, ''))
    ) STORED,
    search_tsv_en TSVECTOR GENERATED ALWAYS AS (
        to_tsvector('english', coalesce(surah_name_en, '') || ' ' || coalesce(text_en, ''))
    ) STORED,
    UNIQUE (surah_id, verse_number)
);

CREATE INDEX IF NOT EXISTS idx_quran_verses_reference
    ON public.quran_verses (reference);

CREATE INDEX IF NOT EXISTS idx_quran_verses_tsv_tr
    ON public.quran_verses USING gin (search_tsv_tr);

CREATE INDEX IF NOT EXISTS idx_quran_verses_tsv_en
    ON public.quran_verses USING gin (search_tsv_en);

-- ---------------------------------------------------------------------------
-- 2. Verse Embeddings (768-dim MRL L2-normalized gemini-embedding-001)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.verse_embeddings (
    verse_id INTEGER PRIMARY KEY REFERENCES public.quran_verses (id) ON DELETE CASCADE,
    model_name TEXT NOT NULL DEFAULT 'gemini-embedding-001',
    embedding extensions.vector(768) NOT NULL,
    embedded_text_hash TEXT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_verse_embeddings_hnsw
    ON public.verse_embeddings
    USING hnsw (embedding extensions.vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

-- ---------------------------------------------------------------------------
-- 3. Semantic Cache (high-frequency repeated questions)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.semantic_cache (
    id UUID PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    language TEXT NOT NULL CHECK (language IN ('tr', 'en')),
    question_text TEXT NOT NULL,
    query_embedding extensions.vector(768) NOT NULL,
    answer_markdown TEXT NOT NULL,
    cited_references TEXT[] NOT NULL DEFAULT '{}',
    model_name TEXT NOT NULL,
    prompt_version TEXT NOT NULL DEFAULT 'v1',
    hit_count INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_hit_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_semantic_cache_hnsw
    ON public.semantic_cache
    USING hnsw (query_embedding extensions.vector_cosine_ops)
    WITH (m = 16, ef_construction = 64);

CREATE INDEX IF NOT EXISTS idx_semantic_cache_lang_prompt
    ON public.semantic_cache (language, prompt_version);

-- ---------------------------------------------------------------------------
-- 4. User Response Reports (App Store AI safety compliance)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.response_reports (
    id UUID PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    language TEXT NOT NULL CHECK (language IN ('tr', 'en')),
    question_text TEXT NOT NULL,
    answer_markdown TEXT NOT NULL,
    cited_references TEXT[] NOT NULL DEFAULT '{}',
    reason TEXT NOT NULL,
    details TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 5. Row Level Security (strict server-side BFF access via service_role only)
-- ---------------------------------------------------------------------------
ALTER TABLE public.quran_verses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.verse_embeddings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.semantic_cache ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.response_reports ENABLE ROW LEVEL SECURITY;

-- No anon/authenticated policies are granted intentionally; all client traffic
-- enters through validated Supabase Edge Functions (ADR-002).

-- ---------------------------------------------------------------------------
-- 6. Hybrid Search RPC using Reciprocal Rank Fusion (RRF)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.hybrid_search_verses(
    query_text TEXT,
    query_embedding extensions.vector(768),
    match_language TEXT DEFAULT 'tr',
    match_count INTEGER DEFAULT 12,
    full_text_weight DOUBLE PRECISION DEFAULT 0.35,
    semantic_weight DOUBLE PRECISION DEFAULT 0.65,
    rrf_k INTEGER DEFAULT 60
)
RETURNS TABLE (
    verse_id INTEGER,
    surah_id INTEGER,
    verse_number INTEGER,
    reference TEXT,
    surah_name_tr TEXT,
    surah_name_en TEXT,
    arabic_text TEXT,
    text_tr TEXT,
    text_en TEXT,
    semantic_similarity DOUBLE PRECISION,
    rrf_score DOUBLE PRECISION
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, extensions
AS $$
WITH semantic_candidates AS (
    SELECT
        ve.verse_id,
        1.0 - (ve.embedding <=> query_embedding) AS similarity,
        row_number() OVER (ORDER BY ve.embedding <=> query_embedding ASC) AS rank_ix
    FROM public.verse_embeddings ve
    ORDER BY ve.embedding <=> query_embedding ASC
    LIMIT GREATEST(match_count * 3, 30)
),
lexical_candidates AS (
    SELECT
        qv.id AS verse_id,
        row_number() OVER (
            ORDER BY
                CASE
                    WHEN match_language = 'en' THEN
                        ts_rank_cd(qv.search_tsv_en, websearch_to_tsquery('english', query_text))
                    ELSE
                        ts_rank_cd(qv.search_tsv_tr, websearch_to_tsquery('turkish', query_text))
                END DESC,
                qv.id ASC
        ) AS rank_ix
    FROM public.quran_verses qv
    WHERE
        CASE
            WHEN match_language = 'en' THEN
                qv.search_tsv_en @@ websearch_to_tsquery('english', query_text)
            ELSE
                qv.search_tsv_tr @@ websearch_to_tsquery('turkish', query_text)
        END
    LIMIT GREATEST(match_count * 3, 30)
),
fused AS (
    SELECT
        COALESCE(s.verse_id, l.verse_id) AS verse_id,
        COALESCE(s.similarity, 0.0) AS semantic_similarity,
        COALESCE(semantic_weight / (rrf_k + s.rank_ix), 0.0)
            + COALESCE(full_text_weight / (rrf_k + l.rank_ix), 0.0) AS rrf_score
    FROM semantic_candidates s
    FULL OUTER JOIN lexical_candidates l ON s.verse_id = l.verse_id
)
SELECT
    qv.id AS verse_id,
    qv.surah_id,
    qv.verse_number,
    qv.reference,
    qv.surah_name_tr,
    qv.surah_name_en,
    qv.arabic_text,
    qv.text_tr,
    qv.text_en,
    f.semantic_similarity,
    f.rrf_score
FROM fused f
JOIN public.quran_verses qv ON qv.id = f.verse_id
ORDER BY f.rrf_score DESC, f.semantic_similarity DESC
LIMIT GREATEST(1, LEAST(match_count, 30));
$$;

-- ---------------------------------------------------------------------------
-- 7. Semantic Cache Lookup & Hit Counter RPCs
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.match_semantic_cache(
    query_embedding extensions.vector(768),
    match_language TEXT,
    target_prompt_version TEXT DEFAULT 'v1',
    similarity_threshold DOUBLE PRECISION DEFAULT 0.94
)
RETURNS TABLE (
    id UUID,
    question_text TEXT,
    answer_markdown TEXT,
    cited_references TEXT[],
    model_name TEXT,
    similarity DOUBLE PRECISION
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public, extensions
AS $$
SELECT
    sc.id,
    sc.question_text,
    sc.answer_markdown,
    sc.cited_references,
    sc.model_name,
    1.0 - (sc.query_embedding <=> query_embedding) AS similarity
FROM public.semantic_cache sc
WHERE sc.language = match_language
  AND sc.prompt_version = target_prompt_version
  AND (1.0 - (sc.query_embedding <=> query_embedding)) >= similarity_threshold
ORDER BY sc.query_embedding <=> query_embedding ASC
LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.increment_semantic_cache_hit(cache_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY INVOKER
SET search_path = public
AS $$
UPDATE public.semantic_cache
SET hit_count = hit_count + 1,
    last_hit_at = now()
WHERE id = cache_id;
$$;

-- Restrict table & RPC privileges strictly to service_role (Edge Functions BFF).
GRANT USAGE ON SCHEMA public, extensions TO service_role;
GRANT ALL ON TABLE
    public.quran_verses,
    public.verse_embeddings,
    public.semantic_cache,
    public.response_reports
TO service_role;

REVOKE ALL ON FUNCTION public.hybrid_search_verses(TEXT, extensions.vector, TEXT, INTEGER, DOUBLE PRECISION, DOUBLE PRECISION, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.hybrid_search_verses(TEXT, extensions.vector, TEXT, INTEGER, DOUBLE PRECISION, DOUBLE PRECISION, INTEGER) TO service_role;

REVOKE ALL ON FUNCTION public.match_semantic_cache(extensions.vector, TEXT, TEXT, DOUBLE PRECISION) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_semantic_cache(extensions.vector, TEXT, TEXT, DOUBLE PRECISION) TO service_role;

REVOKE ALL ON FUNCTION public.increment_semantic_cache_hit(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.increment_semantic_cache_hit(UUID) TO service_role;
