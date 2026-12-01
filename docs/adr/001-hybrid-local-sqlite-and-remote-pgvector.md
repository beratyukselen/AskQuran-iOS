# ADR-001: Hybrid Local SQLite Corpus + Remote `pgvector` Search

- **Status:** Accepted
- **Date:** 2026-12-02

## Context

AskQuran's primary value proposition is **strictly verse-only answers with zero hallucinated citations**. An LLM quoting Quranic verses directly from model weights introduces three severe risks:

1. **Citation hallucination:** Incorrect surah/ayah numbering or fabricated wording—catastrophic for user trust in a religious text application.
2. **Latency & offline fragility:** Fetching verse text and surrounding context (`±3` verses) over the network on every tap degrades UX.
3. **Conceptual search limitations:** Users frequently ask about concepts using modern terms (e.g., *"kul hakkı"*) that do not appear verbatim in the text, requiring semantic vector search rather than simple keyword lookup alone.

## Decision

We adopt a **hybrid storage architecture**:

1. **Local Bundled SQLite (`GRDB` + FTS5) on iOS:** Ship the complete, audited 6,236-verse corpus (Arabic text + curated Turkish and English translations) inside the app bundle (~4–6 MB).
2. **Remote PostgreSQL + `pgvector` on Supabase:** Store verse embeddings and full-text search indexes remotely for server-side hybrid retrieval (vector similarity + keyword ranking) during RAG execution.
3. **Local `SwiftData` on iOS:** Store mutable user-generated state (chat threads, messages, bookmarks) separately from the immutable Quran corpus.

## Consequences

### Positive

- **Zero Hallucination Guarantee:** The backend emits verified `[[surah:ayah]]` references; the iOS app renders the canonical text strictly from the bundled SQLite database.
- **Instant Context Inspection:** Tapping any verse card opens the surrounding `±3` verses in < 50 ms, even offline.
- **Instant Translation Switching:** Switching translations in Settings re-renders every card locally without extra network calls.
- **Clean Separation of Concerns:** Static relational corpus (SQLite/GRDB) is cleanly separated from mutable user graphs (SwiftData).

### Trade-offs

- Slightly increases initial `.ipa` download size (~4–6 MB), which is negligible for modern iOS apps.
- Updating or adding a new translation requires either an app update or a future downloadable translation pack mechanism.
