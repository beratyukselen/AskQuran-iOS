import Testing

@testable import QuranCore

private final class MockQuranRepository: QuranRepositoryProtocol, Sendable {
    let surahsByID: [Int: Surah]
    let versesByRef: [VerseReference: Verse]
    let defaultTranslatorTR: Translator

    init() {
        self.defaultTranslatorTR = Translator(
            id: 105,
            name: "Erhan Aktaş",
            description: "Kerim Kur'an",
            language: .turkish,
            isDefault: true
        )

        let baqarah = Surah(
            id: 2,
            nameTurkish: "Bakara",
            nameEnglish: "Al-Baqarah",
            nameArabic: "سورة البقرة",
            slug: "bakara",
            verseCount: 286,
            startPage: 1
        )
        let kawthar = Surah(
            id: 108,
            nameTurkish: "Kevser",
            nameEnglish: "Al-Kawthar",
            nameArabic: "سورة الكوثر",
            slug: "kevser",
            verseCount: 3,
            startPage: 602
        )
        self.surahsByID = [2: baqarah, 108: kawthar]

        var verses: [VerseReference: Verse] = [:]
        var nextID = 1
        for surah in [baqarah, kawthar] {
            for ayah in 1...surah.verseCount {
                if let ref = VerseReference(surah: surah.id, ayah: ayah) {
                    verses[ref] = Verse(
                        id: nextID,
                        reference: ref,
                        surahNameTurkish: surah.nameTurkish,
                        surahNameEnglish: surah.nameEnglish,
                        surahNameArabic: surah.nameArabic,
                        arabicText: "عربي \(ref.identifier)",
                        arabicPlain: "عربي \(ref.identifier)",
                        transcriptionTurkish: "okunus \(ref.identifier)",
                        transcriptionEnglish: "trans \(ref.identifier)",
                        pageNumber: surah.startPage,
                        juzNumber: 1,
                        translationText: "Verse \(ref.identifier)",
                        translatorID: 105,
                        translatorName: "Erhan Aktaş",
                        language: .turkish
                    )
                    nextID += 1
                }
            }
        }
        self.versesByRef = verses
    }

    func metadata() async throws(QuranRepositoryError) -> CorpusMetadata {
        CorpusMetadata(
            schemaVersion: "1",
            sourceName: "Mock",
            sourceURL: "https://acikkuran.com",
            license: "CC BY-NC-SA 4.0",
            surahCount: 114,
            verseCount: 6_236
        )
    }

    func fetchTranslators(for language: SupportedLanguage?) async throws(QuranRepositoryError) -> [Translator]
    {
        [defaultTranslatorTR]
    }

    func defaultTranslator(for language: SupportedLanguage) async throws(QuranRepositoryError) -> Translator {
        defaultTranslatorTR
    }

    func fetchSurahs() async throws(QuranRepositoryError) -> [Surah] {
        Array(surahsByID.values).sorted { $0.id < $1.id }
    }

    func fetchSurah(id: Int) async throws(QuranRepositoryError) -> Surah? {
        surahsByID[id]
    }

    func contains(_ reference: VerseReference) async throws(QuranRepositoryError) -> Bool {
        versesByRef[reference] != nil
    }

    func fetchVerse(reference: VerseReference, translatorID: Int) async throws(QuranRepositoryError) -> Verse
    {
        guard let verse = versesByRef[reference] else {
            throw .verseNotFound(reference)
        }
        return verse
    }

    func fetchVerses(references: [VerseReference], translatorID: Int) async throws(QuranRepositoryError)
        -> [Verse]
    {
        references.compactMap { versesByRef[$0] }
    }

    func fetchVerseRange(
        surahID: Int,
        range: ClosedRange<Int>,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse] {
        range.compactMap { ayah in
            guard let ref = VerseReference(surah: surahID, ayah: ayah) else {
                return nil
            }
            return versesByRef[ref]
        }
    }

    func searchVerses(
        query: String,
        translatorID: Int,
        limit: Int
    ) async throws(QuranRepositoryError) -> [VerseSearchResult] {
        guard let ref = VerseReference(surah: 2, ayah: 153), let verse = versesByRef[ref] else {
            return []
        }
        return [VerseSearchResult(verse: verse, rank: -5.0)]
    }
}

@Suite("QuranCore UseCases")
struct QuranUseCasesTests {
    @Test("Clamps ±3 context window at surah start, middle, end, and short surahs")
    func clampsContextWindowAtBoundaries() async throws {
        let repository = MockQuranRepository()
        let useCase = FetchVerseContextUseCase(repository: repository)

        let startRef = try #require(VerseReference(surah: 2, ayah: 1))
        let startContext = try await useCase.execute(for: startRef, translatorID: 105)
        #expect(startContext.target.reference == startRef)
        #expect(startContext.verses.map(\.reference.ayah) == [1, 2, 3, 4])

        let middleRef = try #require(VerseReference(surah: 2, ayah: 188))
        let middleContext = try await useCase.execute(for: middleRef, translatorID: 105)
        #expect(middleContext.verses.map(\.reference.ayah) == [185, 186, 187, 188, 189, 190, 191])

        let endRef = try #require(VerseReference(surah: 2, ayah: 286))
        let endContext = try await useCase.execute(for: endRef, translatorID: 105)
        #expect(endContext.verses.map(\.reference.ayah) == [283, 284, 285, 286])

        let shortRef = try #require(VerseReference(surah: 108, ayah: 2))
        let shortContext = try await useCase.execute(for: shortRef, translatorID: 105)
        #expect(shortContext.verses.map(\.reference.ayah) == [1, 2, 3])
    }

    @Test("Hydrates only verified citations and ignores hallucinated references")
    func hydratesVerifiedCitationsOnly() async throws {
        let repository = MockQuranRepository()
        let useCase = HydrateCitationsUseCase(repository: repository)

        let assistantOutput = "See [[2:188]], duplicate [[2:188]], invalid [[2:999]], and [[108:1]]."
        let verses = try await useCase.execute(fromAssistantText: assistantOutput, translatorID: 105)

        #expect(verses.map(\.reference.identifier) == ["2:188", "108:1"])
    }

    @Test("Short-circuits single-character queries and resolves default translator")
    func searchesUsingDefaultTranslator() async throws {
        let repository = MockQuranRepository()
        let useCase = SearchVersesUseCase(repository: repository)

        let empty = try await useCase.execute(query: "a", language: .turkish)
        #expect(empty.isEmpty)

        let hits = try await useCase.execute(query: "sabır", language: .turkish)
        #expect(hits.count == 1)
        #expect(hits[0].verse.reference.identifier == "2:153")
    }
}
