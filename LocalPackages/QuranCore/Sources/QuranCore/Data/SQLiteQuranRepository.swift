import Foundation
import GRDB

/// GRDB-backed read-only repository over the bundled `quran.sqlite` corpus.
///
/// Uses `DatabaseQueue` configured with `readonly = true` rather than `DatabasePool`
/// because physical iOS `.app` bundles live on a read-only filesystem where SQLite
/// cannot create `-wal`/`-shm` sidecar files.
public final class SQLiteQuranRepository: QuranRepositoryProtocol, Sendable {
    private let dbQueue: DatabaseQueue

    public convenience init(databaseURL: URL) throws(QuranRepositoryError) {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw .databaseNotFound
        }

        var configuration = Configuration()
        configuration.readonly = true
        configuration.label = "com.beratyukselen.askquran.corpus"

        do {
            let queue = try DatabaseQueue(path: databaseURL.path, configuration: configuration)
            self.init(databaseQueue: queue)
        } catch {
            throw .storageError(error.localizedDescription)
        }
    }

    public init(databaseQueue: DatabaseQueue) {
        self.dbQueue = databaseQueue
    }

    public func metadata() async throws(QuranRepositoryError) -> CorpusMetadata {
        try await executeRead { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM corpus_metadata")
            var values: [String: String] = [:]
            for row in rows {
                let key: String = row["key"]
                let value: String = row["value"]
                values[key] = value
            }
            return CorpusMetadata(
                schemaVersion: values["schema_version"] ?? "1",
                sourceName: values["source_name"] ?? "",
                sourceURL: values["source_url"] ?? "",
                license: values["license"] ?? "",
                surahCount: Int(values["surah_count"] ?? "") ?? QuranCanon.surahCount,
                verseCount: Int(values["verse_count"] ?? "") ?? QuranCanon.totalVerseCount
            )
        }
    }

    public func fetchTranslators(
        for language: SupportedLanguage? = nil
    ) async throws(QuranRepositoryError) -> [Translator] {
        try await executeRead { db in
            let rows: [Row]
            if let language {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT id, name, description, language, is_default
                        FROM authors
                        WHERE language = ?
                        ORDER BY is_default DESC, id ASC
                        """,
                    arguments: [language.rawValue]
                )
            } else {
                rows = try Row.fetchAll(
                    db,
                    sql: """
                        SELECT id, name, description, language, is_default
                        FROM authors
                        ORDER BY language ASC, is_default DESC, id ASC
                        """
                )
            }
            return rows.compactMap(Self.mapTranslator)
        }
    }

    public func defaultTranslator(
        for language: SupportedLanguage
    ) async throws(QuranRepositoryError) -> Translator {
        let translators = try await fetchTranslators(for: language)
        if let preferred = translators.first(where: { $0.isDefault }) ?? translators.first {
            return preferred
        }
        throw .translatorNotFound(-1)
    }

    public func fetchSurahs() async throws(QuranRepositoryError) -> [Surah] {
        try await executeRead { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT id, name_tr, name_en, name_arabic, slug, verse_count, start_page
                    FROM surahs
                    ORDER BY id ASC
                    """
            )
            return rows.map(Self.mapSurah)
        }
    }

    public func fetchSurah(id: Int) async throws(QuranRepositoryError) -> Surah? {
        guard (1...QuranCanon.surahCount).contains(id) else {
            return nil
        }
        return try await executeRead { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                    SELECT id, name_tr, name_en, name_arabic, slug, verse_count, start_page
                    FROM surahs
                    WHERE id = ?
                    """,
                arguments: [id]
            )
            return row.map(Self.mapSurah)
        }
    }

    public func contains(_ reference: VerseReference) async throws(QuranRepositoryError) -> Bool {
        try await executeRead { db in
            let count = try Int.fetchOne(
                db,
                sql: "SELECT COUNT(*) FROM verses WHERE surah_id = ? AND verse_number = ?",
                arguments: [reference.surah, reference.ayah]
            )
            return (count ?? 0) > 0
        }
    }

    public func fetchVerse(
        reference: VerseReference,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> Verse {
        try await executeRead { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                    \(Self.verseSelectSQL)
                    WHERE t.surah_id = ? AND t.verse_number = ? AND t.author_id = ?
                    LIMIT 1
                    """,
                arguments: [reference.surah, reference.ayah, translatorID]
            )
            guard let row, let verse = Self.mapVerse(from: row) else {
                throw QuranRepositoryError.verseNotFound(reference)
            }
            return verse
        }
    }

    public func fetchVerses(
        references: [VerseReference],
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse] {
        guard !references.isEmpty else {
            return []
        }

        return try await executeRead { db in
            var hydrated: [Verse] = []
            hydrated.reserveCapacity(references.count)

            for reference in references {
                let row = try Row.fetchOne(
                    db,
                    sql: """
                        \(Self.verseSelectSQL)
                        WHERE t.surah_id = ? AND t.verse_number = ? AND t.author_id = ?
                        LIMIT 1
                        """,
                    arguments: [reference.surah, reference.ayah, translatorID]
                )
                if let row, let verse = Self.mapVerse(from: row) {
                    hydrated.append(verse)
                }
            }
            return hydrated
        }
    }

    public func fetchVerseRange(
        surahID: Int,
        range: ClosedRange<Int>,
        translatorID: Int
    ) async throws(QuranRepositoryError) -> [Verse] {
        try await executeRead { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    \(Self.verseSelectSQL)
                    WHERE t.surah_id = ?
                      AND t.verse_number BETWEEN ? AND ?
                      AND t.author_id = ?
                    ORDER BY t.verse_number ASC
                    """,
                arguments: [surahID, range.lowerBound, range.upperBound, translatorID]
            )
            return rows.compactMap(Self.mapVerse)
        }
    }

    public func searchVerses(
        query: String,
        translatorID: Int,
        limit: Int = 30
    ) async throws(QuranRepositoryError) -> [VerseSearchResult] {
        guard let ftsQuery = TurkishSearchNormalizer.makeFTS5MatchQuery(from: query) else {
            return []
        }
        let clampedLimit = max(1, min(limit, 100))

        return try await executeRead { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT
                        v.id AS verse_id,
                        v.surah_id,
                        v.verse_number,
                        s.name_tr AS surah_name_tr,
                        s.name_en AS surah_name_en,
                        s.name_arabic AS surah_name_arabic,
                        v.arabic_text,
                        v.arabic_plain,
                        v.transcription_tr,
                        v.transcription_en,
                        v.page_number,
                        v.juz_number,
                        t.text AS translation_text,
                        t.author_id,
                        a.name AS author_name,
                        t.language,
                        t.footnotes_json,
                        bm25(translations_fts) AS rank
                    FROM translations_fts
                    JOIN translations t ON t.id = translations_fts.rowid
                    JOIN verses v ON v.id = t.verse_id
                    JOIN surahs s ON s.id = v.surah_id
                    JOIN authors a ON a.id = t.author_id
                    WHERE translations_fts MATCH ?
                      AND t.author_id = ?
                    ORDER BY rank ASC, v.id ASC
                    LIMIT ?
                    """,
                arguments: [ftsQuery, translatorID, clampedLimit]
            )
            return rows.compactMap { row in
                guard let verse = Self.mapVerse(from: row) else {
                    return nil
                }
                let rank: Double = row["rank"]
                return VerseSearchResult(verse: verse, rank: rank)
            }
        }
    }

    private func executeRead<T: Sendable>(
        _ block: @Sendable @escaping (Database) throws -> T
    ) async throws(QuranRepositoryError) -> T {
        do {
            return try await dbQueue.read(block)
        } catch let repositoryError as QuranRepositoryError {
            throw repositoryError
        } catch {
            throw .storageError(error.localizedDescription)
        }
    }

    private static let verseSelectSQL = """
        SELECT
            v.id AS verse_id,
            v.surah_id,
            v.verse_number,
            s.name_tr AS surah_name_tr,
            s.name_en AS surah_name_en,
            s.name_arabic AS surah_name_arabic,
            v.arabic_text,
            v.arabic_plain,
            v.transcription_tr,
            v.transcription_en,
            v.page_number,
            v.juz_number,
            t.text AS translation_text,
            t.author_id,
            a.name AS author_name,
            t.language,
            t.footnotes_json
        FROM translations t
        JOIN verses v ON v.id = t.verse_id
        JOIN surahs s ON s.id = v.surah_id
        JOIN authors a ON a.id = t.author_id
        """

    private static func mapSurah(from row: Row) -> Surah {
        Surah(
            id: row["id"],
            nameTurkish: row["name_tr"],
            nameEnglish: row["name_en"],
            nameArabic: row["name_arabic"],
            slug: row["slug"],
            verseCount: row["verse_count"],
            startPage: row["start_page"]
        )
    }

    private static func mapTranslator(from row: Row) -> Translator? {
        let rawLanguage: String = row["language"]
        guard let language = SupportedLanguage(rawValue: rawLanguage) else {
            return nil
        }
        let isDefaultInt: Int = row["is_default"]
        return Translator(
            id: row["id"],
            name: row["name"],
            description: row["description"],
            language: language,
            isDefault: isDefaultInt != 0
        )
    }

    private static func mapVerse(from row: Row) -> Verse? {
        let surahID: Int = row["surah_id"]
        let verseNumber: Int = row["verse_number"]
        let rawLanguage: String = row["language"]

        guard
            let reference = VerseReference(surah: surahID, ayah: verseNumber),
            let language = SupportedLanguage(rawValue: rawLanguage)
        else {
            return nil
        }

        let footnotesJSON: String? = row["footnotes_json"]
        let footnotes = decodeFootnotes(from: footnotesJSON)

        return Verse(
            id: row["verse_id"],
            reference: reference,
            surahNameTurkish: row["surah_name_tr"],
            surahNameEnglish: row["surah_name_en"],
            surahNameArabic: row["surah_name_arabic"],
            arabicText: row["arabic_text"],
            arabicPlain: row["arabic_plain"],
            transcriptionTurkish: row["transcription_tr"],
            transcriptionEnglish: row["transcription_en"],
            pageNumber: row["page_number"],
            juzNumber: row["juz_number"],
            translationText: row["translation_text"],
            translatorID: row["author_id"],
            translatorName: row["author_name"],
            language: language,
            footnotes: footnotes
        )
    }

    private static func decodeFootnotes(from jsonString: String?) -> [VerseFootnote] {
        guard let jsonString, let data = jsonString.data(using: .utf8) else {
            return []
        }
        return (try? JSONDecoder().decode([VerseFootnote].self, from: data)) ?? []
    }
}
