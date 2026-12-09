# Supabase Backend (`pgvector` + Edge Functions)

Backend-for-Frontend (BFF) infrastructure for **AskQuran** (`Kuran'a Sor`) as defined in `docs/adr/002-bff-proxy-for-gemini-api.md`.

## Architecture

- **Database:** PostgreSQL + `pgvector` (768-dim L2-normalized `gemini-embedding-001` vectors + HNSW cosine index).
- **Hybrid Retrieval:** `public.hybrid_search_verses` combines semantic cosine similarity with PostgreSQL full-text search (`turkish` / `english` stemming) via **Reciprocal Rank Fusion (RRF)**.
- **Caching & Compliance:** `public.semantic_cache` serves high-similarity repeated questions; `public.response_reports` stores user flags for App Store compliance.
- **Security:** Row Level Security (RLS) is enabled on all tables with zero anonymous write access. All client requests enter through Supabase Edge Functions using server-side secrets.

## Setup & Seeding

1. Apply the initial migration (`supabase/migrations/20261209000001_initial_quran_rag_schema.sql`) via Supabase SQL Editor or Supabase CLI (`supabase db push`).
2. Add your local-only secrets to `.env` (never commit `.env`):
   ```bash
   GEMINI_API_KEY=AIza...
   SUPABASE_URL=https://<project-ref>.supabase.co
   SUPABASE_SERVICE_ROLE_KEY=eyJ...
   ```
3. Embed and upsert all 6,236 canonical verses from `AskQuranApp/Resources/quran.sqlite`:
   ```bash
   python3 scripts/seed_supabase_vectors.py seed
   ```
4. Smoke-test live hybrid semantic + lexical retrieval:
   ```bash
   python3 scripts/seed_supabase_vectors.py test-search "Kul hakkı yemenin cezası nedir?" --language tr
   python3 scripts/seed_supabase_vectors.py test-search "What does the Quran say about patience?" --language en
   ```
