import Foundation
import Observation
import QuranCore

/// User-selectable language preference for responses and Quran translations.
enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case turkish = "tr"
    case english = "en"

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .system:
            "settings.language.system"
        case .turkish:
            "settings.language.turkish"
        case .english:
            "settings.language.english"
        }
    }
}

/// Observable user reading and language preferences persisted in `UserDefaults`.
@Observable
@MainActor
final class AppPreferences {
    private enum Keys {
        static let showArabicText = "askquran.preferences.showArabicText"
        static let languageOverride = "askquran.preferences.languageOverride"
    }

    private let userDefaults: UserDefaults
    private let fallbackLanguage: SupportedLanguage

    var showArabicText: Bool {
        didSet {
            userDefaults.set(showArabicText, forKey: Keys.showArabicText)
        }
    }

    var languageOverride: AppLanguagePreference {
        didSet {
            userDefaults.set(languageOverride.rawValue, forKey: Keys.languageOverride)
        }
    }

    /// Effective language resolved from the user's explicit override or device locale.
    var effectiveLanguage: SupportedLanguage {
        switch languageOverride {
        case .system:
            fallbackLanguage
        case .turkish:
            .turkish
        case .english:
            .english
        }
    }

    init(
        userDefaults: UserDefaults = .standard,
        fallbackLanguage: SupportedLanguage = .resolved()
    ) {
        self.userDefaults = userDefaults
        self.fallbackLanguage = fallbackLanguage

        if userDefaults.object(forKey: Keys.showArabicText) != nil {
            self.showArabicText = userDefaults.bool(forKey: Keys.showArabicText)
        } else {
            self.showArabicText = true
        }

        if let rawOverride = userDefaults.string(forKey: Keys.languageOverride),
            let parsed = AppLanguagePreference(rawValue: rawOverride)
        {
            self.languageOverride = parsed
        } else {
            self.languageOverride = .system
        }
    }
}
