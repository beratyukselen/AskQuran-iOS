import Foundation
import Observation
import QuranCore

/// Hydrated bookmark pairing a persisted SwiftData record with its verified offline `Verse`.
struct BookmarkedVerseItem: Identifiable, Hashable, Sendable {
    var id: String { bookmark.id }
    let bookmark: SavedBookmark
    let verse: Verse
}

/// Active tab displayed inside `LibrarySheet`.
enum LibrarySection: String, CaseIterable, Identifiable, Sendable {
    case history
    case bookmarks

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .history:
            "library.tab.history"
        case .bookmarks:
            "library.tab.bookmarks"
        }
    }
}

/// Presentation model for `LibrarySheet` managing persisted chat history and saved Quran verses.
@Observable
@MainActor
final class LibraryViewModel {
    private let userDataStore: any UserDataStoreProtocol
    private let quranRepository: any QuranRepositoryProtocol
    let preferences: AppPreferences

    var selectedSection: LibrarySection = .history
    private(set) var conversations: [ConversationSummary] = []
    private(set) var bookmarkedVerses: [BookmarkedVerseItem] = []
    private(set) var isLoading: Bool = false

    init(
        userDataStore: any UserDataStoreProtocol,
        quranRepository: any QuranRepositoryProtocol,
        preferences: AppPreferences
    ) {
        self.userDataStore = userDataStore
        self.quranRepository = quranRepository
        self.preferences = preferences
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }

        conversations = (try? userDataStore.fetchConversations()) ?? []

        let savedBookmarks = (try? userDataStore.fetchBookmarks()) ?? []
        guard !savedBookmarks.isEmpty else {
            bookmarkedVerses = []
            return
        }

        let language = preferences.effectiveLanguage
        guard
            let translator = try? await quranRepository.defaultTranslator(for: language),
            let fetchedVerses = try? await quranRepository.fetchVerses(
                references: savedBookmarks.map(\.reference),
                translatorID: translator.id
            )
        else {
            bookmarkedVerses = []
            return
        }

        let versesByID = Dictionary(
            uniqueKeysWithValues: fetchedVerses.map { ($0.reference.identifier, $0) }
        )
        bookmarkedVerses = savedBookmarks.compactMap { bookmark in
            guard let verse = versesByID[bookmark.id] else {
                return nil
            }
            return BookmarkedVerseItem(bookmark: bookmark, verse: verse)
        }
    }

    func deleteConversation(id: UUID) {
        try? userDataStore.deleteConversation(id: id)
        conversations.removeAll { $0.id == id }
    }

    func removeBookmark(reference: VerseReference) {
        _ = try? userDataStore.toggleBookmark(reference: reference)
        bookmarkedVerses.removeAll { $0.bookmark.reference == reference }
    }
}
