import Foundation

/// Runs an offline full-text search across the selected (or default) translation.
public struct SearchVersesUseCase: Sendable {
    private let repository: any QuranRepositoryProtocol

    public init(repository: any QuranRepositoryProtocol) {
        self.repository = repository
    }

    public func execute(
        query: String,
        language: SupportedLanguage,
        translatorID: Int? = nil,
        limit: Int = 30
    ) async throws(QuranRepositoryError) -> [VerseSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            return []
        }

        let resolvedTranslatorID: Int
        if let translatorID {
            resolvedTranslatorID = translatorID
        } else {
            resolvedTranslatorID = try await repository.defaultTranslator(for: language).id
        }

        return try await repository.searchVerses(
            query: trimmed,
            translatorID: resolvedTranslatorID,
            limit: limit
        )
    }
}
