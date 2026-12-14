import Foundation
import QuranCore
import Testing

@testable import AskQuranApp

@Suite("SwiftData Persistence, Library & Settings")
@MainActor
struct PersistenceAndSettingsTests {
    private func makeBundledRepository() throws -> SQLiteQuranRepository {
        let url = try #require(Bundle.main.url(forResource: "quran", withExtension: "sqlite"))
        return try SQLiteQuranRepository(databaseURL: url)
    }

    private func makeInMemoryStore() throws -> SwiftDataUserDataStore {
        let container = try SwiftDataUserDataStore.makeModelContainer(inMemory: true)
        return SwiftDataUserDataStore(modelContainer: container)
    }

    @Test("SwiftDataUserDataStore saves, updates in place, orders, and deletes conversations cleanly")
    func savesUpdatesAndDeletesConversations() throws {
        let store = try makeInMemoryStore()
        let conversationID = UUID()
        let ref1 = try #require(VerseReference(surah: 17, ayah: 32))
        let ref2 = try #require(VerseReference(surah: 24, ayah: 2))

        let user1 = ChatMessage(role: .user, text: "Zina günah mı?")
        let assistant1 = ChatMessage(
            role: .assistant,
            text: "Kur'an metnine göre [[17:32]].",
            citedReferences: [ref1]
        )

        try store.saveConversation(
            id: conversationID,
            title: "Zina günah mı?",
            language: .turkish,
            messages: [user1, assistant1]
        )

        // Update same conversation with an additional turn (exercises in-place upsert without unique collision).
        let user2 = ChatMessage(role: .user, text: "Başka ayet var mı?")
        let assistant2 = ChatMessage(
            role: .assistant,
            text: "Ayrıca [[24:2]].",
            citedReferences: [ref2]
        )

        try store.saveConversation(
            id: conversationID,
            title: "Zina günah mı?",
            language: .turkish,
            messages: [user1, assistant1, user2, assistant2]
        )

        let conversations = try store.fetchConversations()
        #expect(conversations.count == 1)
        #expect(conversations[0].messageCount == 4)

        let messages = try store.fetchMessages(conversationID: conversationID)
        #expect(
            messages.map(\.text) == [
                "Zina günah mı?",
                "Kur'an metnine göre [[17:32]].",
                "Başka ayet var mı?",
                "Ayrıca [[24:2]].",
            ])
        #expect(messages[1].citedReferences == [ref1])
        #expect(messages[3].citedReferences == [ref2])

        try store.deleteConversation(id: conversationID)
        #expect(try store.fetchConversations().isEmpty)
    }

    @Test("AppPreferences persists showArabicText and languageOverride across instances")
    func persistsPreferencesInUserDefaults() throws {
        let suiteName = "askquran.prefs.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = AppPreferences(userDefaults: defaults, fallbackLanguage: .turkish)
        #expect(first.showArabicText == true)
        #expect(first.effectiveLanguage == .turkish)

        first.showArabicText = false
        first.languageOverride = .english

        let second = AppPreferences(userDefaults: defaults, fallbackLanguage: .turkish)
        #expect(second.showArabicText == false)
        #expect(second.languageOverride == .english)
        #expect(second.effectiveLanguage == .english)
    }

    @Test("LibraryViewModel loads history and hydrates bookmarked verses from bundled SQLite")
    func loadsHistoryAndHydratesBookmarks() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let suiteName = "askquran.library.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = AppPreferences(userDefaults: defaults, fallbackLanguage: .turkish)
        let ref = try #require(VerseReference(surah: 2, ayah: 153))

        try store.saveConversation(
            id: UUID(),
            title: "Sabır ayetleri",
            language: .turkish,
            messages: [
                ChatMessage(role: .user, text: "Sabır ayetleri"),
                ChatMessage(role: .assistant, text: "Sabır [[2:153]].", citedReferences: [ref]),
            ]
        )
        #expect(try store.toggleBookmark(reference: ref) == true)

        let viewModel = LibraryViewModel(
            userDataStore: store,
            quranRepository: repository,
            preferences: preferences
        )
        await viewModel.load()

        #expect(viewModel.conversations.count == 1)
        #expect(viewModel.bookmarkedVerses.count == 1)
        #expect(viewModel.bookmarkedVerses[0].verse.reference == ref)
        #expect(viewModel.bookmarkedVerses[0].verse.translatorID == 105)

        viewModel.removeBookmark(reference: ref)
        #expect(viewModel.bookmarkedVerses.isEmpty)
        #expect(try store.fetchBookmarks().isEmpty)
    }

    @Test("SettingsViewModel exposes single curated TR/EN translators and clears storage cleanly")
    func exposesCuratedTranslatorsAndClearsData() async throws {
        let repository = try makeBundledRepository()
        let store = try makeInMemoryStore()
        let suiteName = "askquran.settings.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = AppPreferences(userDefaults: defaults, fallbackLanguage: .turkish)
        let ref = try #require(VerseReference(surah: 1, ayah: 1))
        try store.saveConversation(
            id: UUID(),
            title: "Fatiha",
            language: .turkish,
            messages: [
                ChatMessage(role: .user, text: "Fatiha"), ChatMessage(role: .assistant, text: "[[1:1]]"),
            ]
        )
        _ = try store.toggleBookmark(reference: ref)

        let viewModel = SettingsViewModel(
            preferences: preferences,
            quranRepository: repository,
            userDataStore: store
        )
        await viewModel.load()

        #expect(viewModel.activeTranslator?.id == 105)
        #expect(viewModel.activeTranslator?.name == "Erhan Aktaş")
        #expect(viewModel.corpusMetadata?.surahCount == 114)
        #expect(viewModel.corpusMetadata?.verseCount == 6_236)
        #expect(viewModel.conversationCount == 1)
        #expect(viewModel.bookmarkCount == 1)

        preferences.languageOverride = .english
        await viewModel.refreshTranslatorAndMetadata()
        #expect(viewModel.activeTranslator?.id == 112)
        #expect(viewModel.activeTranslator?.name == "Mustafa Khattab")

        viewModel.clearAllConversations()
        viewModel.clearAllBookmarks()
        #expect(viewModel.conversationCount == 0)
        #expect(viewModel.bookmarkCount == 0)
        #expect(try store.fetchConversations().isEmpty)
        #expect(try store.fetchBookmarks().isEmpty)
    }
}
