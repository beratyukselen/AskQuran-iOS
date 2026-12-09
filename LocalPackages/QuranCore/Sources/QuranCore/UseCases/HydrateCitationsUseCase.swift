/// Zero-hallucination citation hydration: extracts canonical `[[surah:ayah]]` tokens
/// from assistant text and fetches verified scripture directly from local SQLite storage.
public struct HydrateCitationsUseCase: Sendable {
    private let repository: any QuranRepositoryProtocol

    public init(repository: any QuranRepositoryProtocol) {
        self.repository = repository
    }

    public func execute(
        fromAssistantText text: String,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse] {
        let references = VerseCitationParser.extractReferences(from: text)
        guard !references.isEmpty else {
            return []
        }
        return try await repository.fetchVerses(references: references, translatorID: translatorID)
    }
}
