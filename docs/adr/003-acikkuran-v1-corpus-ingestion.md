# ADR-003: Açık Kuran API v1 as Offline Corpus Ingestion Source

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

Phase 1 requires building a canonical, read-only SQLite database (`AskQuranApp/Resources/quran.sqlite`) containing all 114 surahs and 6,236 verses (Arabic script, transliterations, and curated Turkish + English translations) with SQLite FTS5 full-text search.

AskQuran (`Kuran'a Sor`) is a free, ad-free, non-commercial study application without paywalls or gated features (optional voluntary developer support only, via Apple-compliant StoreKit 2 Tip Jar).

## Decision

We adopt **Açık Kuran API v1 (`https://api.acikkuran.com/v1`)** as our **build-time / offline ingestion source** to generate the bundled `quran.sqlite` corpus and seed our Phase 2 Supabase `pgvector` index.

### Strict Architectural & Compliance Rules

1. **Build-Time Only (Zero Runtime Dependency):** The iOS app NEVER calls `api.acikkuran.com` at runtime and NEVER embeds `ACIKKURAN_API_KEY`. The key lives strictly in local `.env` (gitignored) and is used solely by `scripts/build_quran_corpus.py`.
2. **Attribution & License (`CC BY-NC-SA 4.0`):**
   - Açık Kuran is licensed under **Creative Commons Attribution-NonCommercial-ShareAlike 4.0** (`CC BY-NC-SA 4.0`).
   - AskQuran remains free, ad-free, and non-commercial (no feature paywalls).
   - Explicit attribution to **Açık Kuran (`https://acikkuran.com`)** and each included translator is stored inside `corpus_metadata` and `authors` tables and displayed prominently in the app's About / Sources screen and `README.md`.
3. **Deterministic Integrity Verification:** The ingestion CLI enforces canonical Hafs verse counts across all 114 surahs (totaling exactly 6,236 verses), verifies non-empty Arabic and translation text, validates FTS5 indexing, and writes `quran.sqlite` atomically.
4. **Rate-Limit Respect & Resumability:** The CLI enforces client-side pacing below the 60 req/min API limit, respects `429 Retry-After` headers, and caches raw JSON responses locally under `scripts/.cache/` (gitignored).

## Consequences

### Positive

- High-quality Arabic text, Turkish & English transliterations, multiple curated TR/EN translations, footnotes, and Mushaf page/juz metadata from a single clean API.
- Zero runtime network latency, zero runtime rate-limit exposure, and 100% offline verse & context (`±3`) rendering.
- Reproducible corpus rebuilds whenever adding or updating a curated translation.

### Trade-offs

- Under `CC BY-NC-SA 4.0`, introducing commercial paywalls or ad monetization in the future would require either written commercial permission from Açık Kuran / translators or swapping the ingestion adapter to a commercially permissive source (e.g., Tanzil.net `CC BY 3.0` + public-domain translations).
