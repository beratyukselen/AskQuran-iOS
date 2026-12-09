/// Loads a verse together with its surrounding context window (default ±3 verses)
/// clamped safely to the boundaries of the same surah.
public struct FetchVerseContextUseCase: Sendable {
    private let repository: any QuranRepositoryProtocol

    public init(repository: any QuranRepositoryProtocol) {
        self.repository = repository
    }

    public func execute(
        for reference: VerseReference,
        translatorID: Int,
        window: Int = 3
    ) async throws(QuranRepositoryError) -> VerseContext {
        guard let surah = try await repository.fetchSurah(id: reference.surah) else {
            throw .surahNotFound(reference.surah)
        }

        let safeWindow = max(0, window)
        let lowerBound = max(1, reference.ayah - safeWindow)
        let upperBound = min(surah.verseCount, reference.ayah + safeWindow)

        let verses = try await repository.fetchVerseRange(
            surahID: reference.surah,
            range: lowerBound...upperBound,
            translatorID: translatorID
        )

        guard let target = verses.first(where: { $0.reference == reference }) else {
            throw .verseNotFound(reference)
        }

        return VerseContext(surah: surah, target: target, verses: verses)
    }
}
