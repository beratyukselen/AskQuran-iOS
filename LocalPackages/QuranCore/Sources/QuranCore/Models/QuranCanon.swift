/// Canonical Hafs 'an 'Asim structure of the Quran (114 surahs, 6,236 verses).
/// Used as a compile-time whitelist to reject hallucinated or out-of-range verse citations.
public enum QuranCanon: Sendable {
    public static let surahCount = 114
    public static let totalVerseCount = 6_236

    /// Exact ayah counts indexed by `surah - 1` (`1...114`).
    public static let verseCountsBySurah: [Int] = [
        7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
        123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
        112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
        34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
        54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
        60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
        14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
        28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
        29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
        15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
        11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
        5, 4, 5, 6,
    ]

    /// Returns the canonical ayah count for a 1-based surah number, or `nil` if out of range.
    public static func verseCount(forSurah surah: Int) -> Int? {
        guard (1...surahCount).contains(surah) else {
            return nil
        }
        return verseCountsBySurah[surah - 1]
    }

    /// Returns `true` iff `(surah, ayah)` exists in the canonical 6,236-verse corpus.
    public static func isValid(surah: Int, ayah: Int) -> Bool {
        guard let maxAyah = verseCount(forSurah: surah) else {
            return false
        }
        return (1...maxAyah).contains(ayah)
    }
}
