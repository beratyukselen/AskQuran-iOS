-- Add cached follow-up question suggestions to `public.semantic_cache` for RAG v2.

ALTER TABLE public.semantic_cache
    ADD COLUMN IF NOT EXISTS follow_up_suggestions TEXT[] NOT NULL DEFAULT '{}';

DROP FUNCTION IF EXISTS public.match_semantic_cache(extensions.vector, TEXT, TEXT, DOUBLE PRECISION);

CREATE FUNCTION public.match_semantic_cache(
    query_embedding extensions.vector(768),
    match_language TEXT,
    target_prompt_version TEXT DEFAULT 'v2',
    similarity_threshold DOUBLE PRECISION DEFAULT 0.95
)
RETURNS TABLE (
    id UUID,
    question_text TEXT,
    answer_markdown TEXT,
    cited_references TEXT[],
    follow_up_suggestions TEXT[],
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
    sc.follow_up_suggestions,
    sc.model_name,
    1.0 - (sc.query_embedding <=> match_semantic_cache.query_embedding) AS similarity
FROM public.semantic_cache sc
WHERE sc.language = match_language
  AND sc.prompt_version = target_prompt_version
  AND (1.0 - (sc.query_embedding <=> match_semantic_cache.query_embedding)) >= similarity_threshold
ORDER BY sc.query_embedding <=> match_semantic_cache.query_embedding ASC
LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public.match_semantic_cache(extensions.vector, TEXT, TEXT, DOUBLE PRECISION) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.match_semantic_cache(extensions.vector, TEXT, TEXT, DOUBLE PRECISION) TO service_role;
