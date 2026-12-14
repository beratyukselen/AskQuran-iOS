import CoreNetworking
import DesignSystem
import Foundation
import QuranCore

/// Role of a single chat bubble in a conversation.
enum ChatMessageRole: Sendable, Equatable {
    case user
    case assistant
}

/// Recoverable presentation error kinds mapped from `NetworkError`.
enum ChatErrorKind: Sendable, Equatable {
    case rateLimited(retryAfterSeconds: Int?)
    case offline
    case server(message: String)
    case generic

    init(networkError: NetworkError) {
        switch networkError {
        case .rateLimited(let retryAfterSeconds):
            self = .rateLimited(retryAfterSeconds: retryAfterSeconds)
        case .serverError(_, let message):
            self = .server(message: message)
        case .transportError(let description):
            let lower = description.lowercased()
            if lower.contains("offline") || lower.contains("internet") || lower.contains("network") {
                self = .offline
            } else {
                self = .generic
            }
        case .invalidURL, .invalidResponse, .httpStatusCode, .decodingFailed, .cancelled:
            self = .generic
        }
    }
}

/// Lifecycle state of an assistant or user message.
enum ChatMessageStatus: Sendable, Equatable {
    case streaming
    case completed
    case stopped
    case failed(ChatErrorKind)
}

/// A single message in an AskQuran conversation thread.
struct ChatMessage: Identifiable, Sendable, Equatable {
    let id: UUID
    let role: ChatMessageRole
    var text: String
    var citedReferences: [VerseReference]
    var hydratedVerses: [Verse]
    var followUpSuggestions: [String]
    var status: ChatMessageStatus
    var isCrisisGuardrail: Bool
    var wasCached: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: ChatMessageRole,
        text: String,
        citedReferences: [VerseReference] = [],
        hydratedVerses: [Verse] = [],
        followUpSuggestions: [String] = [],
        status: ChatMessageStatus = .completed,
        isCrisisGuardrail: Bool = false,
        wasCached: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.citedReferences = citedReferences
        self.hydratedVerses = hydratedVerses
        self.followUpSuggestions = followUpSuggestions
        self.status = status
        self.isCrisisGuardrail = isCrisisGuardrail
        self.wasCached = wasCached
        self.createdAt = createdAt
    }
}

/// Context bundle passed into `ReportResponseSheet` when a user flags an assistant answer.
struct ReportTarget: Identifiable, Sendable, Equatable {
    let id: UUID
    let question: String
    let answer: String
    let citedReferences: [VerseReference]
    let language: SupportedLanguage
}

/// Converts raw assistant markdown containing `[[surah:ayah]]` tokens into tappable
/// inline markdown links (`askquran://verse/surah:ayah`) and strips trailing partial
/// bracket tokens while streaming to avoid visual flicker.
enum ChatMarkdownFormatter: Sendable {
    static let verseURLScheme = "askquran"
    static let verseURLHost = "verse"

    /// Extracts a canonical `VerseReference` from a custom `askquran://verse/17:32` deep link.
    static func verseReference(from url: URL) -> VerseReference? {
        guard
            url.scheme == verseURLScheme,
            url.host == verseURLHost
        else {
            return nil
        }

        let rawIdentifier = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return VerseReference(identifier: rawIdentifier)
    }

    /// Formats raw assistant text into clean display markdown where canonical `[[surah:ayah]]`
    /// tokens become tappable inline links (`[(17:32)](askquran://verse/17:32)`).
    static func displayMarkdown(from rawText: String, isStreaming: Bool = false) -> String {
        var text = rawText
        if isStreaming {
            text = stripTrailingIncompleteCitation(from: text)
        }

        var output = ""
        var cursor = text.startIndex

        while cursor < text.endIndex {
            guard let openRange = text.range(of: "[[", range: cursor..<text.endIndex) else {
                output.append(contentsOf: text[cursor..<text.endIndex])
                break
            }

            output.append(contentsOf: text[cursor..<openRange.lowerBound])

            guard let closeRange = text.range(of: "]]", range: openRange.upperBound..<text.endIndex) else {
                // Unclosed `[[` at end of finished text; keep remaining text as-is.
                output.append(contentsOf: text[openRange.lowerBound..<text.endIndex])
                break
            }

            let rawToken = String(text[openRange.upperBound..<closeRange.lowerBound])
            if let reference = VerseReference(identifier: rawToken) {
                let id = reference.identifier
                output.append("[(\(id))](\(verseURLScheme)://\(verseURLHost)/\(id))")
            }

            cursor = closeRange.upperBound
        }

        return output
    }

    /// Formats raw assistant text into clean plain text suitable for clipboard sharing
    /// by converting canonical `[[surah:ayah]]` tokens to `(surah:ayah)`.
    static func plainText(from rawText: String) -> String {
        var output = ""
        var cursor = rawText.startIndex

        while cursor < rawText.endIndex {
            guard let openRange = rawText.range(of: "[[", range: cursor..<rawText.endIndex) else {
                output.append(contentsOf: rawText[cursor..<rawText.endIndex])
                break
            }

            output.append(contentsOf: rawText[cursor..<openRange.lowerBound])

            guard
                let closeRange = rawText.range(
                    of: "]]",
                    range: openRange.upperBound..<rawText.endIndex
                )
            else {
                output.append(contentsOf: rawText[openRange.lowerBound..<rawText.endIndex])
                break
            }

            let rawToken = String(rawText[openRange.upperBound..<closeRange.lowerBound])
            if let reference = VerseReference(identifier: rawToken) {
                output.append("(\(reference.identifier))")
            }

            cursor = closeRange.upperBound
        }

        return output
    }

    /// Parses display markdown into a SwiftUI-ready `AttributedString` preserving paragraphs & inline links.
    static func attributedString(from rawText: String, isStreaming: Bool = false) -> AttributedString {
        let formatted = displayMarkdown(from: rawText, isStreaming: isStreaming)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let parsed = try? AttributedString(markdown: formatted, options: options) {
            return parsed
        }
        return AttributedString(formatted)
    }

    private static func stripTrailingIncompleteCitation(from text: String) -> String {
        if let lastDoubleOpen = text.range(of: "[[", options: .backwards) {
            let tail = text[lastDoubleOpen.lowerBound...]
            if !tail.contains("]]"), !tail.contains("\n"), tail.count <= 12 {
                return String(text[..<lastDoubleOpen.lowerBound])
            }
        }

        if text.hasSuffix("[") {
            return String(text.dropLast())
        }

        return text
    }
}

extension Verse {
    /// Maps a verified `QuranCore.Verse` into a decoupled `DesignSystem.VerseCardModel`.
    func makeCardModel(
        language: SupportedLanguage,
        showArabic: Bool = true,
        isHighlighted: Bool = false,
        isBookmarked: Bool = false
    ) -> VerseCardModel {
        VerseCardModel(
            id: reference.identifier,
            surahName: localizedSurahName(for: language),
            referenceBadge: reference.identifier,
            arabicText: arabicText,
            translationText: translationText,
            translatorName: translatorName,
            showArabic: showArabic,
            isHighlighted: isHighlighted,
            isBookmarked: isBookmarked
        )
    }
}

extension ResponseReportReason {
    /// Localization key in `Localizable.xcstrings` for displaying this report reason.
    var localizationKey: String {
        switch self {
        case .inaccurateCitation:
            "report.reason.inaccurate_citation"
        case .nonQuranicSource:
            "report.reason.non_quranic_source"
        case .inappropriateTone:
            "report.reason.inappropriate_tone"
        case .technicalError:
            "report.reason.technical_error"
        case .other:
            "report.reason.other"
        }
    }
}
