import Foundation
import Observation
import QuranCore

/// Presentation model for `VerseContextSheet`, loading the target verse plus its `±3`
/// surrounding verses instantaneously from the bundled offline SQLite database.
@Observable
@MainActor
final class VerseContextViewModel {
    enum LoadState: Equatable, Sendable {
        case loading
        case loaded(VerseContext)
        case failed
    }

    let reference: VerseReference
    let language: SupportedLanguage
    let showArabicText: Bool

    private let fetchVerseContextUseCase: FetchVerseContextUseCase
    private let quranRepository: any QuranRepositoryProtocol
    private let userDataStore: (any UserDataStoreProtocol)?
    private let window: Int

    private(set) var state: LoadState = .loading
    private(set) var bookmarkedIdentifiers: Set<String> = []

    init(
        reference: VerseReference,
        language: SupportedLanguage,
        showArabicText: Bool = true,
        window: Int = 3,
        fetchVerseContextUseCase: FetchVerseContextUseCase,
        quranRepository: any QuranRepositoryProtocol,
        userDataStore: (any UserDataStoreProtocol)? = nil
    ) {
        self.reference = reference
        self.language = language
        self.showArabicText = showArabicText
        self.window = window
        self.fetchVerseContextUseCase = fetchVerseContextUseCase
        self.quranRepository = quranRepository
        self.userDataStore = userDataStore
        self.bookmarkedIdentifiers = (try? userDataStore?.bookmarkedIdentifiers()) ?? []
    }

    func load() async {
        state = .loading
        bookmarkedIdentifiers = (try? userDataStore?.bookmarkedIdentifiers()) ?? []
        do {
            let translator = try await quranRepository.defaultTranslator(for: language)
            let context = try await fetchVerseContextUseCase.execute(
                for: reference,
                translatorID: translator.id,
                window: window
            )
            state = .loaded(context)
        } catch {
            state = .failed
        }
    }

    func toggleBookmark(for reference: VerseReference) {
        guard let isBookmarked = try? userDataStore?.toggleBookmark(reference: reference) else {
            return
        }
        if isBookmarked {
            bookmarkedIdentifiers.insert(reference.identifier)
        } else {
            bookmarkedIdentifiers.remove(reference.identifier)
        }
    }
}
