# AskQuran (`Kuran'a Sor`) — iOS

[![iOS CI](https://github.com/beratyukselen/AskQuran-iOS/actions/workflows/ios-ci.yml/badge.svg)](https://github.com/beratyukselen/AskQuran-iOS/actions/workflows/ios-ci.yml)

> A verse-only Quran Q&A assistant for iOS. Every answer is grounded strictly in the text of the Quran—no hadith, no external narrations, no sectarian commentary, and zero hallucinated citations.

## Overview

**AskQuran** (localized as **Kuran'a Sor** in Turkey) helps users ask questions in natural language and immediately explore the relevant Quranic verses with full surrounding context.

Instead of relying on an LLM's memory to quote scripture, the app combines a **Retrieval-Augmented Generation (RAG)** backend with an **offline, bundled, verified Quran SQLite corpus**. The backend returns structured verse references (`surah:ayah`), and the iOS client renders verified Arabic text and translations directly from local storage.

## Key Engineering Highlights

- **Modern Swift & iOS Architecture:** Swift 6 (Strict Concurrency), iOS 17+, SwiftUI with `@Observable`, Pragmatic Clean MVVM, protocol-oriented Constructor Dependency Injection.
- **Modular Local Swift Packages:** Clear architectural boundaries across `DesignSystem`, `CoreNetworking`, and `QuranCore`.
- **Zero-Hallucination Citation Pipeline:** Backend returns verified verse IDs; the iOS app renders exact scripture from a read-only bundled SQLite database (with FTS5 full-text search & instant ±3 verse context viewing).
- **Dual Local Persistence:** Bundled read-only SQLite (`GRDB`) for the 6,236-verse Quran corpus + `SwiftData` for user chat history and bookmarks.
- **Secure Backend-for-Frontend (BFF):** No AI API keys embedded in the `.ipa`. The iOS client streams responses via Server-Sent Events (SSE) from Supabase Edge Functions backed by PostgreSQL (`pgvector`) and Gemini API.
- **Production Engineering Practices:** Swift Testing (`@Test`), SwiftLint, GitHub Actions CI, String Catalogs (`.xcstrings`) for EN/TR localization, Conventional Commits, and Architecture Decision Records (ADRs).

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Platform** | iOS 17.0+, Swift 6, SwiftUI |
| **Architecture** | Pragmatic Clean MVVM + Local Swift Packages (SPM) |
| **Networking** | Native `URLSession` (`async/await` + `AsyncThrowingStream` SSE) |
| **Local Storage** | Bundled SQLite (`GRDB` + FTS5) & `SwiftData` |
| **Backend / DB** | Supabase (PostgreSQL, `pgvector`, Edge Functions) |
| **AI / Embeddings** | Google Gemini API (`gemini-2.5-flash`, `gemini-embedding-001`) |
| **Quality & CI** | Swift Testing, SwiftLint, GitHub Actions |

## Documentation

- [Product Requirements Document (PRD)](docs/PRD.md)
- [System & iOS Architecture](docs/ARCHITECTURE.md)
- [Delivery Roadmap](docs/ROADMAP.md)
- [Architecture Decision Records (ADRs)](docs/adr/)
- [Engineering & Agent Guidelines](AGENTS.md)

## Git Workflow

- `main` is always buildable and releasable.
- All changes land via feature branches (`feat/...`, `fix/...`, `docs/...`, `chore/...`) and Pull Requests.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/).
- All code, comments, commit messages, PR descriptions, and technical docs are written in English.

## Data Source & Attribution

- Quran text, transliterations, and curated Turkish/English translations in the bundled offline corpus (`quran.sqlite`) are sourced at build time from [Açık Kuran](https://acikkuran.com) (`https://api.acikkuran.com/v1`), licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
- AskQuran (`Kuran'a Sor`) is a free, ad-free, non-commercial study application.

