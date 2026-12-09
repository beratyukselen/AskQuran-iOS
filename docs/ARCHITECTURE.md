# System & iOS Architecture — AskQuran (`Kuran'a Sor`)

## 1. End-to-End System Overview

AskQuran separates **semantic retrieval & AI synthesis** (remote backend) from **verified scripture rendering & user state** (local iOS client). This guarantees both API key security and zero verse hallucination.

```mermaid
flowchart LR
    subgraph iOS["iOS Client (Swift 6 / SwiftUI)"]
        UI["ChatView & VerseContextSheet"]
        VM["ChatViewModel (@Observable, @MainActor)"]
        UC["AskQuestionUseCase"]
        NET["CoreNetworking (URLSession + SSE)"]
        QDB["QuranCore (Bundled SQLite + GRDB / FTS5)"]
        SD["SwiftData (Chat History & Bookmarks)"]
    end

    subgraph Backend["Supabase Backend-for-Frontend (BFF)"]
        EF["Edge Function: /ask (Rate Limit + Guardrails)"]
        PG["PostgreSQL + pgvector (Hybrid Search + Semantic Cache)"]
        VAL["Citation Validator (6,236 Verse Whitelist)"]
    end

    subgraph AI["Google AI"]
        EMB["Gemini Embedding API"]
        LLM["Gemini Flash (Configurable Model, Grounded Prompt)"]
    end

    UI --> VM
    VM --> UC
    UC --> NET
    UC --> QDB
    VM --> SD
    NET -- "HTTPS POST + SSE Stream" --> EF
    EF --> EMB
    EF --> PG
    EF --> LLM
    LLM --> VAL
    VAL -- "Streamed text + verified [surah:ayah] IDs" --> NET
```

### Request Lifecycle (Zero-Hallucination Pipeline)

1. User submits a question in Turkish or English.
2. iOS client sends `{ question, language, conversationHistory }` to the Supabase Edge Function (`/ask`) over HTTPS.
3. Edge Function enforces rate limits and safety checks, then checks the **Semantic Cache** for high-frequency identical queries.
4. Edge Function generates an embedding via Gemini Embedding API and runs a **Hybrid Search** (pgvector cosine similarity + PostgreSQL full-text search) across all 6,236 verses to retrieve the top-K relevant passages (plus surrounding context windows).
5. Edge Function calls **Gemini** (configurable via server-side `GEMINI_MODEL`, defaulting to `gemini-3.5-flash-lite`) with a strict system prompt:
   - Use **only** the retrieved verses as evidence.
   - Never cite hadith, external narrations, or sectarian rulings.
   - Cite verses strictly using machine-readable tokens (e.g., `[[2:188]]`, `[[17:32]]`) rather than reproducing long verse texts from memory.
6. The Citation Validator strips any malformed or out-of-range citation tokens before streaming chunks over **Server-Sent Events (SSE)**.
7. The iOS client parses the SSE stream via `AsyncThrowingStream`, extracts `[[surah:ayah]]` references, and hydrates each verse card directly from the **bundled, read-only SQLite Quran database**.

---

## 2. iOS Architecture: Pragmatic Clean MVVM

We follow **Clean Architecture** boundaries without unnecessary boilerplate, adhering strictly to **SOLID** principles and **Swift 6 Strict Concurrency**.

### Layer Responsibilities

- **Presentation Layer (`Features/`)**
  - Declarative SwiftUI views kept thin and stateless wherever possible.
  - `@Observable @MainActor final class` ViewModels managing view state (`idle`, `streaming`, `failed`) and user intents.
  - UIKit bridges (`UIViewRepresentable`) introduced **only** where SwiftUI has a verified technical limitation.
- **Domain Layer (`QuranCore`)**
  - Pure `Sendable` value types (`Surah`, `Verse`, `VerseReference`, `Translation`, `ChatMessage`).
  - Repository protocols (`QuranRepositoryProtocol`, `ChatStreamingRepositoryProtocol`, `FeedbackRepositoryProtocol`) enforcing Dependency Inversion.
  - Focused Use Cases (`AskQuestionUseCase`, `FetchVerseContextUseCase`, `SearchVersesUseCase`).
- **Data Layer (`CoreNetworking`, `QuranCore`, Persistence)**
  - Protocol-oriented `HTTPClient` built natively on `URLSession` (`async/await` + SSE line parser).
  - DTOs (`Decodable`) isolated from Domain models via explicit mappers.
  - Bundled SQLite store (`GRDB.swift`) for the static Quran corpus and FTS5 offline search.
  - `SwiftData` models for mutable user data (conversations, messages, bookmarks).

### Modular Structure (Local Swift Packages)

```text
AskQuran-iOS/
├── AskQuranApp/                     # Main iOS application target
│   ├── App/                         # Entry point, AppDependencyContainer, Navigation
│   ├── Features/
│   │   ├── Chat/                    # ChatView, ChatViewModel, VerseCardView, Composer
│   │   ├── VerseContext/            # VerseContextSheet (±3 surrounding verses)
│   │   ├── History/                 # Conversation list & bookmarks (SwiftData)
│   │   └── Settings/                # Translation selector, appearance, about/disclaimer
│   └── Resources/                   # Localizable.xcstrings, Assets, bundled quran.sqlite
├── LocalPackages/
│   ├── QuranCore/                   # Domain models, UseCases, Repository protocols, GRDB SQLite store
│   ├── CoreNetworking/              # URLSession HTTPClient, SSE parser, Endpoint protocol, API errors
│   └── DesignSystem/                # Colors, Typography, Spacing, reusable UI components
├── supabase/                        # Edge Functions & SQL migrations (pgvector schema)
├── docs/                            # PRD, Architecture, Roadmap, ADRs
└── .github/                         # Workflows (CI) & PR templates
```

---

## 3. Dependency Injection

No third-party DI container is used. All dependencies flow through **constructor injection** assembled once in `AppDependencyContainer` at app launch. Every ViewModel and UseCase accepts protocols, making SwiftUI Previews and unit tests completely deterministic and offline-runnable.

## 4. Concurrency & Safety Rules (Swift 6)

- Strict Concurrency Checking set to **`Complete`**.
- All Domain models, DTOs, and repository outputs conform to `Sendable`.
- ViewModels are isolated to `@MainActor`.
- Network streaming returns `AsyncThrowingStream<ChatStreamEvent, Error>` with proper task cancellation (`Task` cancelled on view disappearance or user stop action).
- SQLite read operations run off the main actor via GRDB's async database pool.

## 5. Testing & CI Strategy

- **Framework:** Apple's modern **Swift Testing** (`@Test`, `#expect`, `#require`) for all unit and integration tests.
- **Test Coverage Priorities:**
  1. `VerseReference` parser & citation extractor (edge cases, invalid surah/ayah rejection).
  2. SSE stream parser (chunk boundaries, multi-byte UTF-8 Turkish characters split across packets, `[DONE]`, error events).
  3. `QuranSQLiteRepository` (`±3` context window at surah start/end boundaries, FTS5 search).
  4. `ChatViewModel` state transitions with mocked `ChatStreamingRepositoryProtocol`.
- **CI Pipeline (GitHub Actions):** Runs on every Pull Request targeting `main`—builds all Swift packages & iOS app target, executes unit test suites, and verifies lint/formatting rules.
