/// Typed errors surfaced by `QuranRepositoryProtocol` implementations.
public enum QuranRepositoryError: Error, Sendable, Equatable {
    case databaseNotFound
    case surahNotFound(Int)
    case verseNotFound(VerseReference)
    case translatorNotFound(Int)
    case invalidSearchQuery
    case storageError(String)
}
