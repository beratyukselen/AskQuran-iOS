import Foundation

/// A canonically validated reference to a specific verse in the Quran (`surah:ayah`).
public struct VerseReference: Hashable, Sendable, Codable, Comparable, Identifiable, CustomStringConvertible {
    public let surah: Int
    public let ayah: Int

    public var id: String {
        identifier
    }

    public init?(surah: Int, ayah: Int) {
        guard QuranCanon.isValid(surah: surah, ayah: ayah) else {
            return nil
        }
        self.surah = surah
        self.ayah = ayah
    }

    /// Parses a canonical `"surah:ayah"` identifier (for example, `"2:188"`).
    public init?(identifier: String) {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard
            components.count == 2,
            let surah = Int(components[0]),
            let ayah = Int(components[1])
        else {
            return nil
        }
        self.init(surah: surah, ayah: ayah)
    }

    /// Canonical machine-readable identifier (`"surah:ayah"`).
    public var identifier: String {
        "\(surah):\(ayah)"
    }

    public var description: String {
        identifier
    }

    public static func < (lhs: VerseReference, rhs: VerseReference) -> Bool {
        if lhs.surah != rhs.surah {
            return lhs.surah < rhs.surah
        }
        return lhs.ayah < rhs.ayah
    }
}
