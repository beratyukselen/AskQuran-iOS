# Delivery Roadmap — AskQuran (`Kuran'a Sor`)

Each milestone is broken down into focused, reviewable Pull Requests. No work is committed directly to `main` after initial bootstrap.

---

## Phase 0 — Engineering Foundation & Repo Hygiene

- [x] **PR #1 (`docs/project-foundation`):** Add PRD, System Architecture, Roadmap, ADRs (`001`, `002`), and `AGENTS.md`.
- [x] **PR #2 (`chore/xcode-modular-skeleton`):** Create iOS 17+ / Swift 6 Xcode project with Local Swift Packages (`QuranCore`, `CoreNetworking`, `DesignSystem`), String Catalogs (`en`/`tr`), and `swift-format` / SwiftLint config.
- [x] **PR #3 (`ci/github-actions`):** Add GitHub Actions workflow to build packages + app and run Swift Testing suites on every PR.

## Phase 1 — Local Quran Engine & Design System

- [x] **PR #4 (`feat/quran-sqlite-corpus`):** Build reproducible data-ingestion script to package the verified 6,236-verse corpus (Arabic + curated TR & EN translations + FTS5 index) into a bundled read-only `quran.sqlite` database.
- [x] **PR #5 (`feat/quran-core-repository`):** Implement `QuranCore` domain models, `VerseReference` parser, GRDB-backed `SQLiteQuranRepository`, `FetchVerseContextUseCase` (`±3` verses), and comprehensive unit tests.
- [x] **PR #6 (`feat/design-system`):** Build `DesignSystem` package (color tokens, typography scale with Dynamic Type, dark mode, `VerseCardView`, prompt chips, loading/error states).

## Phase 2 — Backend RAG Pipeline (Supabase + Gemini)

- [x] **PR #7 (`feat/supabase-pgvector-schema`):** Add Supabase PostgreSQL migration for `verses`, `verse_embeddings` (`pgvector`), `semantic_cache`, and `hybrid_search_verses` RPC function + embedding seeding script.
- [x] **PR #8 (`feat/edge-function-ask`):** Implement `/ask` Supabase Edge Function (rate limiting, crisis guardrail, hybrid search, strict Quran-only Gemini streaming prompt, citation whitelist validator, SSE streaming) + `/report` endpoint.

## Phase 3 — Core iOS Networking & Chat Experience

- [x] **PR #9 (`feat/core-networking-sse`):** Implement native `URLSession` `HTTPClient`, SSE `AsyncThrowingStream` parser (handling UTF-8 chunk splits and cancellation), and deterministic unit tests using custom `URLProtocol` mocks.
- [x] **PR #10 (`feat/chat-experience`):** Implement `ChatView`, `ChatViewModel`, streaming markdown + inline verified `VerseCardView` rendering, `VerseContextSheet` (`±3` verses), cold-start suggestions, and Report Response flow.
- [x] **PR #11 (`feat/history-bookmarks-settings`):** Integrate `SwiftData` for local chat history & bookmarked verses, curate single-translation corpus (Erhan Aktaş TR / Mustafa Khattab EN), plus `SettingsView` (language selector, Arabic text toggle, attribution & methodology disclaimer).
- [ ] **PR #12 (`feat/conversational-rag-v2`):** Upgrade `/ask` to Conversational RAG v2 (contextual follow-up query rewriting, previous citation & explicit verse-range carryover, warm zero-fatwa conversational tone `v2`, and clickable follow-up suggestion chips end-to-end).

## Phase 4 — Polish, Accessibility & App Store Readiness

- [ ] **PR #13 (`chore/polish-localization-tests`):** Complete EN/TR localization audit, VoiceOver & Dynamic Type audit, optional voluntary StoreKit 2 Tip Jar, UI tests for critical flows, App Store metadata/screenshots, and TestFlight release checklist.
