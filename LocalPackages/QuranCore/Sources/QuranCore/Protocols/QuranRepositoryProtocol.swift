/// Boundary contract for reading verified Quran scripture from local storage.
public protocol QuranRepositoryProtocol: Sendable {
    /// Returns corpus provenance and attribution metadata (`source_name`, `license`, counts).
    func metadata() async throws(QuranRepositoryError) -> CorpusMetadata

    /// Lists available bundled translators, optionally filtered by language.
    func fetchTranslators(for language: SupportedLanguage?) async throws(QuranRepositoryError) -> [Translator]

    /// Returns the default translator configured for the given language.
    func defaultTranslator(for language: SupportedLanguage) async throws(QuranRepositoryError) -> Translator

    /// Returns all 114 surahs ordered canonically (`1...114`).
    func fetchSurahs() async throws(QuranRepositoryError) -> [Surah]

    /// Returns metadata for a single surah, or `nil` if the ID is out of range.
    func fetchSurah(id: Int) async throws(QuranRepositoryError) -> Surah?

    /// Checks whether a verse reference exists in the canonical 6,236-verse corpus.
    func contains(_ reference: VerseReference) async throws(QuranRepositoryError) -> Bool

    /// Fetches a single verified verse in the chosen translation.
    func fetchVerse(
        reference: VerseReference,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> Verse

    /// Fetches multiple verified verses in a single read transaction, preserving requested order.
    func fetchVerses(
        references: [VerseReference],
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse]

    /// Fetches a contiguous range of verses within a single surah (used for `±3` context views).
    func fetchVerseRange(
        surahID: Int,
        range: ClosedRange<Int>,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse]

    /// Runs an offline SQLite FTS5 full-text search ranked by `bm25`.
    func searchVerses(
        query: String,
        translatorID: Int,
        limit: Int
    ) async throws(QuranRepositoryError) -> [VerseSearchResult]
}
