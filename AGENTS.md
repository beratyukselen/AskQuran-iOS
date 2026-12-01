# Engineering & Collaboration Guidelines — AskQuran (`Kuran'a Sor`)

Read `docs/PRD.md`, `docs/ARCHITECTURE.md`, and `docs/ROADMAP.md` before making architectural changes.

## 1. Language Rules

- **Repository artifacts are 100% English:** All Swift/TypeScript/SQL code, identifiers, comments, documentation, commit messages, branch names, and PR descriptions MUST be written in clear, idiomatic English.
- **User-facing UI copy:** Managed exclusively via Xcode String Catalogs (`.xcstrings`) supporting `en` and `tr`. Never hardcode user-visible strings in views or ViewModels.

## 2. iOS Engineering Standards

- **Platform & Toolchain:** Target iOS 17.0+, Swift 6 with Strict Concurrency Checking (`Complete`). Zero concurrency warnings allowed.
- **UI Framework:** SwiftUI first. Introduce UIKit bridges (`UIViewRepresentable` / `UIViewControllerRepresentable`) only when SwiftUI has a documented technical limitation.
- **Architecture:** Pragmatic Clean MVVM (`@Observable`, `@MainActor` ViewModels) with protocol-based Constructor Dependency Injection (`AppDependencyContainer`). Avoid over-engineering—only introduce protocols at genuine architectural boundaries (Networking, Repositories, Use Cases, Analytics).
- **Modularity:** Keep domain logic (`QuranCore`), networking (`CoreNetworking`), and UI tokens/components (`DesignSystem`) cleanly separated in `LocalPackages/`.
- **Minimal Dependencies:** Prefer native Apple frameworks (`URLSession`, `SwiftData`, `Observation`, `Swift Testing`) over third-party libraries unless a clear technical justification exists (e.g., `GRDB` for read-only bundled SQLite + FTS5).
- **Testing:** Every new UseCase, Repository, Parser, and ViewModel must include unit tests written with **Swift Testing** (`@Test`, `#expect`).

## 3. Product & Security Non-Negotiables

- **Zero API Keys in Client:** Never embed Gemini API keys or backend secrets inside the iOS app bundle, Swift files, `Info.plist`, or committed `.xcconfig` files. All AI inference goes through the Supabase Edge Function BFF.
- **Strict Quran-Only & Zero Hallucination:** The AI prompt must strictly forbid hadith, external narrations, and sectarian rulings. Verse cards must ALWAYS hydrate scripture text from the verified local SQLite corpus using validated `surah:ayah` IDs—never raw LLM-generated verse quotes.
- **Neutral Research Tone:** Frame answers objectively as textual evidence from the Quran, never as religious rulings (*fatwa*).

## 4. Git & Pull Request Discipline

- Never commit directly to `main` after initial repository bootstrap.
- Branch naming: `feat/<scope>`, `fix/<scope>`, `refactor/<scope>`, `test/<scope>`, `docs/<scope>`, `chore/<scope>`.
- Commit messages follow **Conventional Commits** (e.g., `feat(networking): add SSE stream line parser`).
- Every PR must be focused, cleanly scoped to a single roadmap item, pass build + tests + lint, and explain architectural decisions clearly.
