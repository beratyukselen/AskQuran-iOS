import Foundation
import Testing

@testable import QuranCore

@Suite("QuranCanon & VerseReference")
struct VerseReferenceTests {
    @Test("Canonical Quran table contains 114 surahs totaling exactly 6,236 verses")
    func canonicalTableMatchesHafsCorpus() {
        #expect(QuranCanon.verseCountsBySurah.count == 114)
        #expect(QuranCanon.verseCountsBySurah.reduce(0, +) == 6_236)
        #expect(QuranCanon.verseCount(forSurah: 1) == 7)
        #expect(QuranCanon.verseCount(forSurah: 2) == 286)
        #expect(QuranCanon.verseCount(forSurah: 108) == 3)
        #expect(QuranCanon.verseCount(forSurah: 114) == 6)
        #expect(QuranCanon.verseCount(forSurah: 0) == nil)
        #expect(QuranCanon.verseCount(forSurah: 115) == nil)
    }

    @Test("Parses valid canonical surah:ayah identifiers")
    func parsesValidIdentifier() throws {
        let reference = try #require(VerseReference(identifier: "2:188"))
        #expect(reference.surah == 2)
        #expect(reference.ayah == 188)
        #expect(reference.identifier == "2:188")
    }

    @Test("Trims surrounding whitespace when parsing")
    func trimsWhitespace() throws {
        let reference = try #require(VerseReference(identifier: "  17:32 \n"))
        #expect(reference == VerseReference(surah: 17, ayah: 32))
    }

    @Test("Rejects out-of-range ayah numbers, invalid surahs, and malformed identifiers")
    func rejectsInvalidIdentifiers() {
        #expect(VerseReference(surah: 0, ayah: 1) == nil)
        #expect(VerseReference(surah: 115, ayah: 1) == nil)
        #expect(VerseReference(surah: 1, ayah: 0) == nil)
        #expect(VerseReference(surah: 1, ayah: 8) == nil)
        #expect(VerseReference(surah: 2, ayah: 287) == nil)
        #expect(VerseReference(surah: 112, ayah: 5) == nil)
        #expect(VerseReference(identifier: "2:188:1") == nil)
        #expect(VerseReference(identifier: "al-baqarah:1") == nil)
        #expect(VerseReference(identifier: "") == nil)
    }

    @Test("Orders references canonically by surah then ayah")
    func ordersCanonically() throws {
        let first = try #require(VerseReference(surah: 2, ayah: 255))
        let second = try #require(VerseReference(surah: 2, ayah: 286))
        let third = try #require(VerseReference(surah: 17, ayah: 1))

        #expect(first < second)
        #expect(second < third)
    }

    @Test("Extracts deduplicated canonical citations and discards hallucinated tokens")
    func extractsCanonicalCitationsOnly() throws {
        let text = """
            The Quran forbids consuming wealth unjustly [[2:188]] and commands justice [[4:135]].
            Duplicate [[2:188]] should appear once, while hallucinated [[1:99]] and [[115:1]]
            and malformed [[foo:bar]] must be ignored. Final verse [[17:32]].
            """
        let references = VerseCitationParser.extractReferences(from: text)

        #expect(
            references == [
                try #require(VerseReference(surah: 2, ayah: 188)),
                try #require(VerseReference(surah: 4, ayah: 135)),
                try #require(VerseReference(surah: 17, ayah: 32)),
            ]
        )
    }

    @Test("Folds Turkish dotless i and sanitizes FTS5 operators safely")
    func normalizesTurkishAndSanitizesFTS5() {
        #expect(TurkishSearchNormalizer.fold("Sabır ve Şükür — İHLAS") == "sabir ve sukur — ihlas")
        #expect(TurkishSearchNormalizer.makeFTS5MatchQuery(from: "sabır") == "\"sabir\"*")
        #expect(
            TurkishSearchNormalizer.makeFTS5MatchQuery(from: "Allah'ın adaleti?")
                == "\"allah\" \"in\" \"adaleti\"*")
        #expect(TurkishSearchNormalizer.makeFTS5MatchQuery(from: "   ?!* ") == nil)
    }

    @Test("Resolves Turkish and English locales cleanly")
    func resolvesSupportedLanguages() {
        #expect(SupportedLanguage.resolved(from: Locale(identifier: "tr_TR")) == .turkish)
        #expect(SupportedLanguage.resolved(from: Locale(identifier: "en_US")) == .english)
        #expect(SupportedLanguage.resolved(from: Locale(identifier: "de_DE")) == .english)
    }
}
