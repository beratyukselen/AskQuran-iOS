# Product Requirements Document (PRD) — AskQuran (`Kuran'a Sor`)

## 1. Product Vision

**AskQuran** (localized as **Kuran'a Sor** for Turkey) is an iOS-first Q&A and verse discovery assistant grounded **exclusively in the text of the Quran**.

Users ask natural-language questions (e.g., *"Is backbiting forbidden?"*, *"Kul hakkı yemenin cezası nedir?"*, *"Kabir azabı Kur'an'da geçiyor mu?"*) and receive concise, neutral answers anchored by **verified Quranic verses**—strictly excluding hadith, external narrations, and sectarian juristic rulings.

## 2. Positioning & Brand Strategy

| Market | Display Name | App Store Title (≤30 chars) | App Store Subtitle (≤30 chars) |
| :--- | :--- | :--- | :--- |
| **Global (EN)** | `AskQuran` | `AskQuran: Verse-Only Q&A` | `Answers Strictly From Quran` |
| **Turkey (TR)** | `Kuran'a Sor` | `Kuran'a Sor: Ayet Asistanı` | `Sadece Kuran Ayetleriyle Cevap` |

### Core Editorial & Tone Principles

1. **Research Assistant, Not a Mufti:** The app never issues religious rulings (*fatwa*). It surfaces relevant Quranic passages and explains what the text explicitly states.
2. **Strict Quran-Only Boundary:** No hadith, no *tafsir* anecdotes, no sectarian jurisprudence.
3. **Intellectual Honesty on Unmentioned Topics:** If a queried concept does not appear verbatim in the Quran (e.g., *"kabir azabı"* / punishment of the grave), the assistant explicitly states that the term does not appear verbatim and surfaces the closest related passages (e.g., afterlife / *barzakh* verses) so the reader can inspect them directly.
4. **Methodological Neutrality:** App messaging frames the Quran-only focus neutrally as a text-focused study methodology rather than attacking other traditions.
5. **Zero Verse Hallucination:** The AI never generates Quranic text from memory; all verse cards are hydrated from an audited, local SQLite corpus using verified `surah:ayah` identifiers.

## 3. Target Users

- **Primary:** Turkish and global English-speaking readers seeking direct, source-verified Quranic answers without sifting through conflicting commentary.
- **Secondary:** Students, researchers, and curious readers who want fast conceptual search across the Quran with immediate surrounding context.

## 4. MVP Scope (v1.0)

### Must-Have Features

1. **Chat-First Home Screen**
   - Clean conversational interface with streaming responses (SSE).
   - Cold-start suggested prompt chips in the active language (e.g., *Patience*, *Justice & Rights*, *Interest/Riba*, *Gratitude*).
   - Clear, unobtrusive disclaimer indicating verse-only scope and non-fatwa nature.
2. **Inline Verified Verse Cards**
   - Every cited verse renders as a distinct card showing Surah name, `Surah:Ayah` badge, Arabic script (optional toggle), and selected translation.
   - Tapping any verse card opens the **Verse Context Sheet** showing the preceding 3 and following 3 verses (`±3`) from local storage—instantly and offline—to prevent out-of-context reading.
3. **Curated Single Translation per Language**
   - Ships one carefully vetted translation per language (**Erhan Aktaş** for Turkish, **Mustafa Khattab — The Clear Quran** for English) with full attribution, keeping the offline corpus crisp, consistent, and compact (~8 MB uncompressed).
4. **Local Chat History & Bookmarks**
   - Conversations and bookmarked verses persist locally via `SwiftData`.
   - Ability to start a new chat, browse previous threads, and delete conversations.
5. **Safety & App Store Compliance**
   - Built-in **"Report / Flag Response"** action on every assistant message (required best practice for AI apps on App Store).
   - Crisis/self-harm safety guardrail handled gracefully on the backend.
6. **Localization & Accessibility**
   - Full English (`en`) and Turkish (`tr`) localization via String Catalogs (`.xcstrings`).
   - Full Dark Mode support, Dynamic Type scaling, and VoiceOver labels.

### Out of Scope for MVP (Planned for v1.1 / v2.0)

- Side-by-side dual translation comparison.
- Audio Quran recitation playback per verse card.
- Visual share-card export (Instagram Story / WhatsApp).
- Cloud sync across devices & StoreKit 2 Pro subscriptions.
- Additional languages (Arabic, Indonesian, Urdu, German).

## 5. Non-Functional Requirements

| Category | Target |
| :--- | :--- |
| **Time to First Token (TTFT)** | < 2.0 seconds on standard LTE/Wi-Fi |
| **Verse Card & Context Render** | < 50 ms (100% local SQLite lookup, works offline) |
| **Citation Accuracy** | 100% valid `surah:ayah` references verified against the 6,236-verse index |
| **Security** | Zero API keys or backend secrets embedded in the iOS binary |
| **Minimum OS** | iOS 17.0+ |
| **App Binary Size Impact** | Bundled Quran SQLite DB kept under 8 MB |
