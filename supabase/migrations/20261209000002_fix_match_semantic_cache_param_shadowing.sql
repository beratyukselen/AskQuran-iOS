-- Fix PostgreSQL column-shadows-parameter bug in `public.match_semantic_cache`.
-- In `LANGUAGE sql` functions, an unqualified identifier matching both a table column
-- (`sc.query_embedding`) and a function parameter (`query_embedding`) resolves to the
-- table column, causing `sc.query_embedding <=> query_embedding` to evaluate to 0.0.
-- Qualifying the parameter as `match_semantic_cache.query_embedding` fixes cosine matching.

CREATE OR REPLACE FUNCTION public.match_semantic_cache(
    query_embedding extensions.vector(768),
    match_language TEXT,
    target_prompt_version TEXT DEFAULT 'v1',
    similarity_threshold DOUBLE PRECISION DEFAULT 0.95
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
