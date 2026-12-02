import Foundation

/// Boundary contract for reading verified Quran scripture from local storage.
/// Concrete SQLite (GRDB) implementation is introduced in Phase 1.
public protocol QuranRepositoryProtocol: Sendable {
    /// Checks whether a verse reference exists in the canonical 6,236-verse corpus.
    func contains(_ reference: VerseReference) async throws -> Bool
}
