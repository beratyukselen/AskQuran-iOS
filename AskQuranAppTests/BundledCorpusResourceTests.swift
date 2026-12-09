import Foundation
import QuranCore
import Testing

@testable import AskQuranApp

@Suite("BundledQuranCorpus")
struct BundledCorpusResourceTests {
    @Test("Ships verified quran.sqlite inside the AskQuranApp bundle")
    func shipsBundledSQLiteDatabase() throws {
        let databaseURL = try #require(
            Bundle.main.url(forResource: "quran", withExtension: "sqlite")
        )
        let attributes = try FileManager.default.attributesOfItem(atPath: databaseURL.path)
        let fileSize = try #require(attributes[.size] as? NSNumber)

        #expect(fileSize.int64Value > 1_000_000)
    }

    @Test("Queries real 6,236-verse bundled corpus end-to-end via AppDependencyContainer")
    @MainActor
    func queriesRealBundledCorpusEndToEnd() async throws {
        let container = AppDependencyContainer(language: .turkish)
        let repository = container.quranRepository

        let metadata = try await repository.metadata()
        #expect(metadata.surahCount == 114)
        #expect(metadata.verseCount == 6_236)
        #expect(metadata.license == "CC BY-NC-SA 4.0")

        let translators = try await repository.fetchTranslators(for: nil)
        #expect(translators.count == 5)
        let defaultTR = try await repository.defaultTranslator(for: .turkish)
        let defaultEN = try await repository.defaultTranslator(for: .english)
        #expect(defaultTR.id == 105)
        #expect(defaultEN.id == 112)

        let contextUseCase = container.makeFetchVerseContextUseCase()
        let baqarah188 = try #require(VerseReference(surah: 2, ayah: 188))
        let context = try await contextUseCase.execute(for: baqarah188, translatorID: defaultTR.id)
        #expect(context.surah.id == 2)
        #expect(context.verses.count == 7)
        #expect(context.verses.map(\.reference.ayah) == [185, 186, 187, 188, 189, 190, 191])

        let searchUseCase = container.makeSearchVersesUseCase()
        let trHits = try await searchUseCase.execute(query: "sabir", language: .turkish)
        #expect(!trHits.isEmpty)
        let enHits = try await searchUseCase.execute(query: "patience", language: .english)
        #expect(!enHits.isEmpty)

        let hydrateUseCase = container.makeHydrateCitationsUseCase()
        let hydrated = try await hydrateUseCase.execute(
            fromAssistantText: "Evidence: [[2:188]] and [[17:32]]. Hallucinated [[1:99]] ignored.",
            translatorID: defaultEN.id
        )
        #expect(hydrated.map(\.reference.identifier) == ["2:188", "17:32"])
    }
}
