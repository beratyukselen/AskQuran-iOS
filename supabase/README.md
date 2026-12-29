# Supabase Backend (`pgvector` + Edge Functions)

Backend-for-Frontend (BFF) infrastructure for **AskQuran** (`Kuran'a Sor`) as defined in `docs/adr/002-bff-proxy-for-gemini-api.md`.

## Architecture

- **Database:** PostgreSQL + `pgvector` (768-dim L2-normalized `gemini-embedding-001` vectors + HNSW cosine index).
- **Hybrid Retrieval:** `public.hybrid_search_verses` combines semantic cosine similarity with PostgreSQL full-text search (`turkish` / `english` stemming) via **Reciprocal Rank Fusion (RRF)**.
- **Caching & Compliance:** `public.semantic_cache` serves high-similarity repeated standalone questions (`>= 0.95` cosine similarity); `public.response_reports` stores user flags for App Store compliance.
- **Edge Functions (Zero-Dependency Deno):**
  - `POST /functions/v1/ask` — Sliding-window rate limit, bilingual self-harm/crisis guardrail, query embedding, semantic cache lookup, hybrid RRF search, grounded Gemini SSE streaming (`GEMINI_MODEL`, default `gemini-3.5-flash-lite`), and `StreamingCitationSanitizer` enforcing the canonical 6,236-verse + retrieved-context whitelist before bytes reach the wire.
  - `POST /functions/v1/report` — Validates and persists user-flagged responses to `public.response_reports`.
- **Security:** Row Level Security (RLS) is enabled on all tables with zero anonymous table access. All client requests enter through Supabase Edge Functions using server-side secrets (`GEMINI_API_KEY` never ships in the iOS binary).

## SSE Event Contract (`/functions/v1/ask`)

```text
event: meta
data: {"cached":false,"model":"gemini-3.5-flash-lite","promptVersion":"v2","retrievedCount":14}

event: delta
data: {"text":"Zina, Kur'an'da açıkça yasaklanan fiillerden biridir [[17:32]]..."}

event: citations
data: {"references":["17:32","25:68"]}

event: followups
data: {"suggestions":["Zina sonrası tövbe Kur'an'da nasıl geçer?","İffeti koruma konusunda hangi ayetler vardır?"]}

event: done
data: {"finishReason":"STOP"}
```

On mid-stream failures, the server emits `event: error` with `{ code, message }` without exposing internal stack traces or secrets.

## Setup, Testing & Deployment

1. Apply migrations in `supabase/migrations/` in chronological order via Supabase SQL Editor or `npx supabase db push`.
2. Add your local-only secrets to `.env` (never commit `.env`):
   ```bash
   GEMINI_API_KEY=AIza...
   SUPABASE_URL=https://<project-ref>.supabase.co
   SUPABASE_SECRET_KEY=sb_secret_...
   ```
3. Embed and upsert all 6,236 canonical verses from `AskQuranApp/Resources/quran.sqlite`:
   ```bash
   python3 scripts/seed_supabase_vectors.py seed
   ```
4. Run Edge Function typechecks and unit tests offline with Deno:
   ```bash
   deno check supabase/functions/ask/index.ts supabase/functions/report/index.ts
   deno test supabase/functions
   ```
5. Configure Edge Function secrets and deploy:
   ```bash
   npx supabase secrets set GEMINI_API_KEY="AIza..." GEMINI_MODEL="gemini-3.5-flash-lite" --project-ref <project-ref>
   npx supabase functions deploy ask --no-verify-jwt --project-ref <project-ref>
   npx supabase functions deploy report --no-verify-jwt --project-ref <project-ref>
   ```
