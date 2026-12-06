import Foundation
import Observation
import QuranCore

/// Presentation model for the Chat Home landing screen.
/// Full streaming conversation state is wired in Phase 3.
@Observable
@MainActor
final class ChatHomeViewModel {
    struct SuggestedPrompt: Identifiable, Hashable, Sendable {
        let id: String
        let localizationKey: String
    }

    let language: SupportedLanguage
    let suggestedPrompts: [SuggestedPrompt]

    init(language: SupportedLanguage) {
        self.language = language
        self.suggestedPrompts = [
            SuggestedPrompt(id: "patience", localizationKey: "chat.suggestion.patience"),
            SuggestedPrompt(id: "justice", localizationKey: "chat.suggestion.justice"),
            SuggestedPrompt(id: "gratitude", localizationKey: "chat.suggestion.gratitude"),
        ]
    }
}
