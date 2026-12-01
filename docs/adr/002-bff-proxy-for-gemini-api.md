# ADR-002: Backend-for-Frontend (BFF) Proxy for Gemini API & RAG

- **Status:** Accepted
- **Date:** 2026-12-02

## Context

Connecting the iOS application directly to the Google Gemini API from Swift code is tempting during early prototyping, but creates critical production and security vulnerabilities:

1. **API Key Exposure:** Any secret bundled inside an iOS `.ipa` (Swift code, `Info.plist`, or `.xcconfig`) can be extracted via static binary inspection or HTTPS proxying, leading to quota theft and unbounded billing.
2. **Prompt & Guardrail Integrity:** Embedding system prompts client-side allows tampering and prevents updating guardrails or model versions without waiting for App Store review.
3. **RAG Execution:** Running `pgvector` hybrid retrieval, semantic caching, and citation whitelist validation requires server-side orchestration close to the database.

## Decision

The iOS client will **never** communicate directly with the Gemini API or hold any AI provider credentials. Instead, all chat queries pass through a **Supabase Edge Function (`/ask`)** acting as a lightweight Backend-for-Frontend (BFF):

- Holds the Gemini API key securely in server-side environment secrets.
- Enforces per-user/IP rate limits and safety guardrails.
- Executes hybrid `pgvector` + FTS retrieval and semantic caching.
- Calls Gemini (`gemini-2.5-flash`) with server-controlled strict Quran-only instructions.
- Validates every cited `surah:ayah` token against the canonical 6,236-verse index before streaming SSE chunks to iOS.

## Consequences

### Positive

- Zero secrets in the iOS binary.
- Ability to iterate on prompts, model upgrades, retrieval thresholds, and caching server-side without an iOS release.
- Cleaner iOS networking layer focused purely on domain API contracts and SSE streaming.

### Trade-offs

- Adds one network hop (~50–100 ms), largely offset by SSE streaming and semantic caching.
- Requires maintaining a small TypeScript/Deno Edge Function alongside the iOS codebase.
