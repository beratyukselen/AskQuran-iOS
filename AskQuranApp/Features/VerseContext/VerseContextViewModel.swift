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
    private let window: Int

    private(set) var state: LoadState = .loading

    init(
        reference: VerseReference,
        language: SupportedLanguage,
        showArabicText: Bool = true,
        window: Int = 3,
        fetchVerseContextUseCase: FetchVerseContextUseCase,
        quranRepository: any QuranRepositoryProtocol
    ) {
        self.reference = reference
        self.language = language
        self.showArabicText = showArabicText
        self.window = window
        self.fetchVerseContextUseCase = fetchVerseContextUseCase
        self.quranRepository = quranRepository
    }

    func load() async {
        state = .loading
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
}
