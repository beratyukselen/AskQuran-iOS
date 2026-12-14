import CoreNetworking
import Foundation
import QuranCore

/// Root dependency assembly graph using pure Swift protocol-based constructor injection.
@MainActor
final class AppDependencyContainer {
    let environment: AppEnvironment
    let preferences: AppPreferences
    let httpClient: any HTTPClientProtocol
    let apiClient: any AskQuranAPIClientProtocol
    let quranRepository: any QuranRepositoryProtocol
    let userDataStore: any UserDataStoreProtocol

    var language: SupportedLanguage {
        preferences.effectiveLanguage
    }

    init(
        environment: AppEnvironment = .live(),
        preferences: AppPreferences? = nil,
        httpClient: (any HTTPClientProtocol)? = nil,
        apiClient: (any AskQuranAPIClientProtocol)? = nil,
        quranRepository: (any QuranRepositoryProtocol)? = nil,
        userDataStore: (any UserDataStoreProtocol)? = nil,
        language: SupportedLanguage = .resolved(),
        inMemoryPersistence: Bool = false,
        bundle: Bundle = .main
    ) {
        self.environment = environment
        self.preferences =
            preferences
            ?? AppPreferences(
                userDefaults: inMemoryPersistence
                    ? UserDefaults(suiteName: "askquran.preview") ?? .standard : .standard,
                fallbackLanguage: language
            )
        let resolvedHTTPClient = httpClient ?? URLSessionHTTPClient(baseURL: environment.apiBaseURL)
        self.httpClient = resolvedHTTPClient
        self.apiClient = apiClient ?? AskQuranAPIClient(httpClient: resolvedHTTPClient)
        self.quranRepository = quranRepository ?? Self.makeBundledQuranRepository(bundle: bundle)
        self.userDataStore =
            userDataStore ?? Self.makeUserDataStore(inMemory: inMemoryPersistence)
    }

    func makeChatHomeViewModel() -> ChatHomeViewModel {
        ChatHomeViewModel(
            preferences: preferences,
            apiClient: apiClient,
            quranRepository: quranRepository,
            hydrateCitationsUseCase: makeHydrateCitationsUseCase(),
            userDataStore: userDataStore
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
            quranRepository: quranRepository,
            userDataStore: userDataStore
        )
    }

    func makeReportResponseViewModel(for target: ReportTarget) -> ReportResponseViewModel {
        ReportResponseViewModel(target: target, apiClient: apiClient)
    }

    func makeLibraryViewModel() -> LibraryViewModel {
        LibraryViewModel(
            userDataStore: userDataStore,
            quranRepository: quranRepository,
            preferences: preferences
        )
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(
            preferences: preferences,
            quranRepository: quranRepository,
            userDataStore: userDataStore
        )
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

    private static func makeUserDataStore(inMemory: Bool) -> any UserDataStoreProtocol {
        if let container = try? SwiftDataUserDataStore.makeModelContainer(inMemory: inMemory) {
            return SwiftDataUserDataStore(modelContainer: container)
        }
        if let fallbackContainer = try? SwiftDataUserDataStore.makeModelContainer(inMemory: true) {
            return SwiftDataUserDataStore(modelContainer: fallbackContainer)
        }
        return EphemeralUserDataStore()
    }
}

/// Pure in-memory fallback store used only if SwiftData container initialization fails.
@MainActor
private final class EphemeralUserDataStore: UserDataStoreProtocol {
    private var conversations: [UUID: (summary: ConversationSummary, messages: [ChatMessage])] = [:]
    private var bookmarks: [String: SavedBookmark] = [:]

    func fetchConversations() throws -> [ConversationSummary] {
        conversations.values.map(\.summary).sorted { $0.updatedAt > $1.updatedAt }
    }

    func fetchMessages(conversationID: UUID) throws -> [ChatMessage] {
        conversations[conversationID]?.messages ?? []
    }

    func saveConversation(
        id: UUID,
        title: String,
        language: SupportedLanguage,
        messages: [ChatMessage]
    ) throws {
        let summary = ConversationSummary(
            id: id,
            title: title,
            language: language,
            messageCount: messages.count,
            updatedAt: Date()
        )
        conversations[id] = (summary, messages)
    }

    func deleteConversation(id: UUID) throws {
        conversations.removeValue(forKey: id)
    }

    func deleteAllConversations() throws {
        conversations.removeAll()
    }

    func fetchBookmarks() throws -> [SavedBookmark] {
        bookmarks.values.sorted { $0.createdAt > $1.createdAt }
    }

    func bookmarkedIdentifiers() throws -> Set<String> {
        Set(bookmarks.keys)
    }

    func toggleBookmark(reference: VerseReference) throws -> Bool {
        if bookmarks.removeValue(forKey: reference.identifier) != nil {
            return false
        }
        bookmarks[reference.identifier] = SavedBookmark(reference: reference, createdAt: Date())
        return true
    }

    func deleteAllBookmarks() throws {
        bookmarks.removeAll()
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
