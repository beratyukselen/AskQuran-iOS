import Foundation
import Testing

@testable import QuranCore

@Suite("VerseReference")
struct VerseReferenceTests {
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

    @Test("Rejects invalid surah numbers, zero ayah, and malformed identifiers")
    func rejectsInvalidIdentifiers() {
        #expect(VerseReference(surah: 0, ayah: 1) == nil)
        #expect(VerseReference(surah: 115, ayah: 1) == nil)
        #expect(VerseReference(surah: 1, ayah: 0) == nil)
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

    @Test("Resolves Turkish and English locales cleanly")
    func resolvesSupportedLanguages() {
        #expect(SupportedLanguage.resolved(from: Locale(identifier: "tr_TR")) == .turkish)
        #expect(SupportedLanguage.resolved(from: Locale(identifier: "en_US")) == .english)
        #expect(SupportedLanguage.resolved(from: Locale(identifier: "de_DE")) == .english)
    }
}
