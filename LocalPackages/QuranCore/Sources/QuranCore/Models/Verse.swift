/// An optional translator footnote attached to a specific verse translation.
public struct VerseFootnote: Hashable, Sendable, Codable {
    public let number: Int
    public let text: String

    public init(number: Int, text: String) {
        self.number = number
        self.text = text
    }
}

/// A verified Quranic verse hydrated from the bundled offline SQLite corpus.
public struct Verse: Hashable, Sendable, Codable, Identifiable {
    public let id: Int
    public let reference: VerseReference
    public let surahNameTurkish: String
    public let surahNameEnglish: String
    public let surahNameArabic: String
    public let arabicText: String
    public let arabicPlain: String
    public let transcriptionTurkish: String
    public let transcriptionEnglish: String
    public let pageNumber: Int
    public let juzNumber: Int
    public let translationText: String
    public let translatorID: Int
    public let translatorName: String
    public let language: SupportedLanguage
    public let footnotes: [VerseFootnote]

    public init(
        id: Int,
        reference: VerseReference,
        surahNameTurkish: String,
        surahNameEnglish: String,
        surahNameArabic: String,
        arabicText: String,
        arabicPlain: String,
        transcriptionTurkish: String,
        transcriptionEnglish: String,
        pageNumber: Int,
        juzNumber: Int,
        translationText: String,
        translatorID: Int,
        translatorName: String,
        language: SupportedLanguage,
        footnotes: [VerseFootnote] = []
    ) {
        self.id = id
        self.reference = reference
        self.surahNameTurkish = surahNameTurkish
        self.surahNameEnglish = surahNameEnglish
        self.surahNameArabic = surahNameArabic
        self.arabicText = arabicText
        self.arabicPlain = arabicPlain
        self.transcriptionTurkish = transcriptionTurkish
        self.transcriptionEnglish = transcriptionEnglish
        self.pageNumber = pageNumber
        self.juzNumber = juzNumber
        self.translationText = translationText
        self.translatorID = translatorID
        self.translatorName = translatorName
        self.language = language
        self.footnotes = footnotes
    }

    public func localizedSurahName(for language: SupportedLanguage) -> String {
        switch language {
        case .turkish:
            surahNameTurkish
        case .english:
            surahNameEnglish
        }
    }

    public func localizedTranscription(for language: SupportedLanguage) -> String {
        switch language {
        case .turkish:
            transcriptionTurkish
        case .english:
            transcriptionEnglish
        }
    }
}

/// A target verse accompanied by its surrounding verses (for example, ±3 ayahs) within the same surah.
public struct VerseContext: Hashable, Sendable {
    public let surah: Surah
    public let target: Verse
    public let verses: [Verse]

    public init(surah: Surah, target: Verse, verses: [Verse]) {
        self.surah = surah
        self.target = target
        self.verses = verses
    }
}

/// An offline FTS5 search hit ranked by SQLite `bm25`.
public struct VerseSearchResult: Hashable, Sendable, Identifiable {
    public var id: String {
        "\(verse.translatorID)-\(verse.reference.identifier)"
    }

    public let verse: Verse
    public let rank: Double

    public init(verse: Verse, rank: Double) {
        self.verse = verse
        self.rank = rank
    }
}

/// Provenance and attribution metadata stored inside `quran.sqlite`.
public struct CorpusMetadata: Hashable, Sendable, Codable {
    public let schemaVersion: String
    public let sourceName: String
    public let sourceURL: String
    public let license: String
    public let surahCount: Int
    public let verseCount: Int

    public init(
        schemaVersion: String,
        sourceName: String,
        sourceURL: String,
        license: String,
        surahCount: Int,
        verseCount: Int
    ) {
        self.schemaVersion = schemaVersion
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        self.license = license
        self.surahCount = surahCount
        self.verseCount = verseCount
    }
}
