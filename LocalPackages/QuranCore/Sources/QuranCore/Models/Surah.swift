/// Metadata for one of the 114 surahs of the Quran.
public struct Surah: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    public let nameTurkish: String
    public let nameEnglish: String
    public let nameArabic: String
    public let slug: String
    public let verseCount: Int
    public let startPage: Int

    public init(
        id: Int,
        nameTurkish: String,
        nameEnglish: String,
        nameArabic: String,
        slug: String,
        verseCount: Int,
        startPage: Int
    ) {
        self.id = id
        self.nameTurkish = nameTurkish
        self.nameEnglish = nameEnglish
        self.nameArabic = nameArabic
        self.slug = slug
        self.verseCount = verseCount
        self.startPage = startPage
    }

    public func localizedName(for language: SupportedLanguage) -> String {
        switch language {
        case .turkish:
            nameTurkish
        case .english:
            nameEnglish
        }
    }
}
