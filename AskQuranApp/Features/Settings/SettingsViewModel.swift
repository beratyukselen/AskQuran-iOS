import Foundation
import Observation
import QuranCore

/// Presentation model for `SettingsSheet`, managing reading preferences, curated
/// single-translation attribution, local data cleanup, and corpus provenance metadata.
@Observable
@MainActor
final class SettingsViewModel {
    let preferences: AppPreferences
    private let quranRepository: any QuranRepositoryProtocol
    private let userDataStore: any UserDataStoreProtocol

    private(set) var activeTranslator: Translator?
    private(set) var corpusMetadata: CorpusMetadata?
    private(set) var conversationCount: Int = 0
    private(set) var bookmarkCount: Int = 0

    init(
        preferences: AppPreferences,
        quranRepository: any QuranRepositoryProtocol,
        userDataStore: any UserDataStoreProtocol
    ) {
        self.preferences = preferences
        self.quranRepository = quranRepository
        self.userDataStore = userDataStore
    }

    func load() async {
        await refreshTranslatorAndMetadata()
        refreshStorageCounts()
    }

    func refreshTranslatorAndMetadata() async {
        let language = preferences.effectiveLanguage
        activeTranslator = try? await quranRepository.defaultTranslator(for: language)
        if corpusMetadata == nil {
            corpusMetadata = try? await quranRepository.metadata()
        }
    }

    func refreshStorageCounts() {
        conversationCount = (try? userDataStore.fetchConversations().count) ?? 0
        bookmarkCount = (try? userDataStore.bookmarkedIdentifiers().count) ?? 0
    }

    func clearAllConversations() {
        try? userDataStore.deleteAllConversations()
        conversationCount = 0
    }

    func clearAllBookmarks() {
        try? userDataStore.deleteAllBookmarks()
        bookmarkCount = 0
    }
}
