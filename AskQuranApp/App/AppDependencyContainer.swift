import CoreNetworking
import Foundation
import QuranCore

/// Root dependency assembly graph using pure Swift protocol-based constructor injection.
@MainActor
final class AppDependencyContainer {
    let environment: AppEnvironment
    let httpClient: any HTTPClientProtocol
    let apiClient: any AskQuranAPIClientProtocol
    let quranRepository: any QuranRepositoryProtocol
    let language: SupportedLanguage

    init(
        environment: AppEnvironment = .live(),
        httpClient: (any HTTPClientProtocol)? = nil,
        apiClient: (any AskQuranAPIClientProtocol)? = nil,
        quranRepository: (any QuranRepositoryProtocol)? = nil,
        language: SupportedLanguage = .resolved(),
        bundle: Bundle = .main
    ) {
        self.environment = environment
        let resolvedHTTPClient = httpClient ?? URLSessionHTTPClient(baseURL: environment.apiBaseURL)
        self.httpClient = resolvedHTTPClient
        self.apiClient = apiClient ?? AskQuranAPIClient(httpClient: resolvedHTTPClient)
        self.quranRepository = quranRepository ?? Self.makeBundledQuranRepository(bundle: bundle)
        self.language = language
    }

    func makeChatHomeViewModel() -> ChatHomeViewModel {
        ChatHomeViewModel(
            language: language,
            apiClient: apiClient,
            quranRepository: quranRepository,
            hydrateCitationsUseCase: makeHydrateCitationsUseCase()
        )
    }

    func makeVerseContextViewModel(
        for reference: VerseReference,
        showArabicText: Bool = true
    ) -> VerseContextViewModel {
        VerseContextViewModel(
            reference: reference,
            language: language,
            showArabicText: showArabicText,
            fetchVerseContextUseCase: makeFetchVerseContextUseCase(),
            quranRepository: quranRepository
        )
    }

    func makeReportResponseViewModel(for target: ReportTarget) -> ReportResponseViewModel {
        ReportResponseViewModel(target: target, apiClient: apiClient)
    }

    func makeFetchVerseContextUseCase() -> FetchVerseContextUseCase {
        FetchVerseContextUseCase(repository: quranRepository)
    }

    func makeSearchVersesUseCase() -> SearchVersesUseCase {
        SearchVersesUseCase(repository: quranRepository)
    }

    func makeHydrateCitationsUseCase() -> HydrateCitationsUseCase {
        HydrateCitationsUseCase(repository: quranRepository)
    }

    private static func makeBundledQuranRepository(bundle: Bundle) -> any QuranRepositoryProtocol {
        guard
            let databaseURL = bundle.url(forResource: "quran", withExtension: "sqlite"),
            let repository = try? SQLiteQuranRepository(databaseURL: databaseURL)
        else {
            return UnavailableQuranRepository()
        }
        return repository
    }
}

/// Safe non-crashing fallback used only if an isolated preview lacks `quran.sqlite`.
private struct UnavailableQuranRepository: QuranRepositoryProtocol {
    func metadata() async throws(QuranRepositoryError) -> CorpusMetadata {
        throw .databaseNotFound
    }

    func fetchTranslators(for language: SupportedLanguage?) async throws(QuranRepositoryError) -> [Translator]
    {
        throw .databaseNotFound
    }

    func defaultTranslator(for language: SupportedLanguage) async throws(QuranRepositoryError) -> Translator {
        throw .databaseNotFound
    }

    func fetchSurahs() async throws(QuranRepositoryError) -> [Surah] {
        throw .databaseNotFound
    }

    func fetchSurah(id: Int) async throws(QuranRepositoryError) -> Surah? {
        throw .databaseNotFound
    }

    func contains(_ reference: VerseReference) async throws(QuranRepositoryError) -> Bool {
        throw .databaseNotFound
    }

    func fetchVerse(reference: VerseReference, translatorID: Int) async throws(QuranRepositoryError) -> Verse
    {
        throw .databaseNotFound
    }

    func fetchVerses(references: [VerseReference], translatorID: Int) async throws(QuranRepositoryError)
        -> [Verse]
    {
        throw .databaseNotFound
    }

    func fetchVerseRange(
        surahID: Int,
        range: ClosedRange<Int>,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse] {
        throw .databaseNotFound
    }

    func searchVerses(
        query: String,
        translatorID: Int,
        limit: Int
    ) async throws(QuranRepositoryError) -> [VerseSearchResult] {
        throw .databaseNotFound
    }
}
