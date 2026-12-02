import Foundation

/// Languages supported by the AskQuran corpus and user interface.
public enum SupportedLanguage: String, CaseIterable, Sendable, Codable, Identifiable {
    case english = "en"
    case turkish = "tr"

    public var id: String { rawValue }

    /// Resolves a device/app locale identifier to the closest supported language.
    public static func resolved(from locale: Locale = .current) -> SupportedLanguage {
        let code = locale.language.languageCode?.identifier.lowercased()
        if code == SupportedLanguage.turkish.rawValue {
            return .turkish
        }
        return .english
    }
}
