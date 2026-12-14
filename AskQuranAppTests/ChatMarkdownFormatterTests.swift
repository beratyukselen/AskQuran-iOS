import Foundation
import QuranCore
import Testing

@testable import AskQuranApp

@Suite("ChatMarkdownFormatter")
struct ChatMarkdownFormatterTests {
    @Test("Converts canonical [[surah:ayah]] tokens into tappable askquran://verse deep links")
    func convertsCitationsToDeepLinks() throws {
        let raw = "Kur'an metnine göre zina yasaktır [[17:32]]. Uydurma [[1:99]] çıkarılır [[24:2]]."
        let formatted = ChatMarkdownFormatter.displayMarkdown(from: raw)

        #expect(formatted.contains("[(17:32)](askquran://verse/17:32)"))
        #expect(formatted.contains("[(24:2)](askquran://verse/24:2)"))
        #expect(!formatted.contains("1:99"))

        let deepLink = try #require(URL(string: "askquran://verse/17:32"))
        #expect(ChatMarkdownFormatter.verseReference(from: deepLink) == VerseReference(surah: 17, ayah: 32))

        let externalURL = try #require(URL(string: "https://findahelpline.com"))
        #expect(ChatMarkdownFormatter.verseReference(from: externalURL) == nil)
    }

    @Test("Strips trailing partial citation bracket tokens while streaming to prevent UI flicker")
    func stripsIncompleteTrailingTokenDuringStreaming() {
        #expect(
            ChatMarkdownFormatter.displayMarkdown(from: "Ayet referansı [[17:", isStreaming: true)
                == "Ayet referansı ")
        #expect(
            ChatMarkdownFormatter.displayMarkdown(from: "Ayet referansı [", isStreaming: true)
                == "Ayet referansı ")
        #expect(
            ChatMarkdownFormatter.displayMarkdown(from: "Ayet referansı [[17:32]] [[24:", isStreaming: true)
                == "Ayet referansı [(17:32)](askquran://verse/17:32) ")
        #expect(
            ChatMarkdownFormatter.displayMarkdown(from: "Ayet referansı [[17:32]]", isStreaming: true)
                == "Ayet referansı [(17:32)](askquran://verse/17:32)"
        )
    }

    @Test("Formats plain text cleanly for clipboard sharing without deep link URLs")
    func formatsPlainTextForClipboard() {
        let raw = "Sabır vurgulanır [[2:153]] ve [[1:99]] yok sayılır."
        #expect(ChatMarkdownFormatter.plainText(from: raw) == "Sabır vurgulanır (2:153) ve  yok sayılır.")
    }
}
