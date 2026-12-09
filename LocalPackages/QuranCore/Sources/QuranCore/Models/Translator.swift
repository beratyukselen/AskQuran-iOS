/// A Quran translator bundled in the offline SQLite corpus.
public struct Translator: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    public let name: String
    public let description: String
    public let language: SupportedLanguage
    public let isDefault: Bool

    public init(
        id: Int,
        name: String,
        description: String,
        language: SupportedLanguage,
        isDefault: Bool
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.language = language
        self.isDefault = isDefault
    }
}
