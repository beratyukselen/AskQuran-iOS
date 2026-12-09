import Foundation
import GRDB
import Testing

@testable import QuranCore

@Suite("SQLiteQuranRepository")
struct SQLiteQuranRepositoryTests {
    @Test("Reads metadata, translators, surahs, verses, footnotes, and FTS5 hits")
    func performsEndToEndSQLiteQueries() async throws {
        let repository = try makeFixtureRepository()

        let metadata = try await repository.metadata()
        #expect(metadata.sourceName == "Açık Kuran API v1")
        #expect(metadata.license == "CC BY-NC-SA 4.0")

        let turkishTranslators = try await repository.fetchTranslators(for: .turkish)
        #expect(turkishTranslators.count == 1)
        let defaultTR = try await repository.defaultTranslator(for: .turkish)
        #expect(defaultTR.id == 105)

        let surah = try #require(try await repository.fetchSurah(id: 1))
        #expect(surah.localizedName(for: .turkish) == "Fatiha")
        #expect(surah.localizedName(for: .english) == "Al-Fatiha")

        let ref1 = try #require(VerseReference(surah: 1, ayah: 1))
        let ref2 = try #require(VerseReference(surah: 1, ayah: 2))
        let missingRef = try #require(VerseReference(surah: 1, ayah: 7))

        #expect(try await repository.contains(ref1))
        #expect(!(try await repository.contains(missingRef)))

        let verse = try await repository.fetchVerse(reference: ref1, translatorID: 105)
        #expect(verse.translationText.contains("Rahmeti Bol"))
        #expect(verse.footnotes.count == 1)
        #expect(verse.footnotes[0].number == 1)

        // Batch fetch must preserve caller order (ref2 before ref1).
        let batch = try await repository.fetchVerses(references: [ref2, ref1], translatorID: 105)
        #expect(batch.map(\.reference) == [ref2, ref1])

        // Turkish dotless-i search (`sabir` -> `sabır`) and punctuation safety.
        let trHits = try await repository.searchVerses(query: "sabir?", translatorID: 105, limit: 10)
        #expect(trHits.map(\.verse.reference) == [ref2])

        // English FTS5 search (`patience`).
        let enHits = try await repository.searchVerses(query: "patience", translatorID: 112, limit: 10)
        #expect(enHits.map(\.verse.reference) == [ref2])
    }

    @Test("Throws verseNotFound when verse or translator does not exist")
    func throwsVerseNotFound() async throws {
        let repository = try makeFixtureRepository()
        let missingRef = try #require(VerseReference(surah: 1, ayah: 7))

        await #expect(throws: QuranRepositoryError.verseNotFound(missingRef)) {
            _ = try await repository.fetchVerse(reference: missingRef, translatorID: 105)
        }
    }

    @Test("Throws databaseNotFound when SQLite file path does not exist")
    func throwsDatabaseNotFoundForMissingFile() {
        let missingURL = URL(fileURLWithPath: "/nonexistent/askquran-missing.sqlite")
        #expect(throws: QuranRepositoryError.databaseNotFound) {
            _ = try SQLiteQuranRepository(databaseURL: missingURL)
        }
    }

    private func makeFixtureRepository() throws -> SQLiteQuranRepository {
        let queue = try DatabaseQueue()
        try queue.write { db in
            try db.execute(
                sql: """
                    CREATE TABLE corpus_metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                    CREATE TABLE surahs (
                        id INTEGER PRIMARY KEY,
                        name_tr TEXT NOT NULL,
                        name_en TEXT NOT NULL,
                        name_arabic TEXT NOT NULL,
                        slug TEXT NOT NULL,
                        verse_count INTEGER NOT NULL,
                        start_page INTEGER NOT NULL
                    );
                    CREATE TABLE authors (
                        id INTEGER PRIMARY KEY,
                        name TEXT NOT NULL,
                        description TEXT NOT NULL DEFAULT '',
                        language TEXT NOT NULL,
                        is_default INTEGER NOT NULL DEFAULT 0
                    );
                    CREATE TABLE verses (
                        id INTEGER PRIMARY KEY,
                        surah_id INTEGER NOT NULL,
                        verse_number INTEGER NOT NULL,
                        arabic_text TEXT NOT NULL,
                        arabic_plain TEXT NOT NULL,
                        transcription_tr TEXT NOT NULL DEFAULT '',
                        transcription_en TEXT NOT NULL DEFAULT '',
                        page_number INTEGER NOT NULL,
                        juz_number INTEGER NOT NULL
                    );
                    CREATE TABLE translations (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        verse_id INTEGER NOT NULL,
                        surah_id INTEGER NOT NULL,
                        verse_number INTEGER NOT NULL,
                        author_id INTEGER NOT NULL,
                        language TEXT NOT NULL,
                        text TEXT NOT NULL,
                        footnotes_json TEXT
                    );
                    CREATE VIRTUAL TABLE translations_fts USING fts5(
                        text,
                        content='',
                        tokenize='unicode61 remove_diacritics 2'
                    );
                    """
            )

            try db.execute(
                sql: """
                    INSERT INTO corpus_metadata (key, value) VALUES
                        ('schema_version', '1'),
                        ('source_name', 'Açık Kuran API v1'),
                        ('source_url', 'https://acikkuran.com'),
                        ('license', 'CC BY-NC-SA 4.0'),
                        ('surah_count', '114'),
                        ('verse_count', '6236');
                    INSERT INTO surahs VALUES (1, 'Fatiha', 'Al-Fatiha', 'سورة الفاتحة', 'fatiha', 7, 0);
                    INSERT INTO authors VALUES
                        (105, 'Erhan Aktaş', 'Kerim Kur''an', 'tr', 1),
                        (112, 'Mustafa Khattab', 'The Clear Quran', 'en', 1);
                    INSERT INTO verses VALUES
                        (1, 1, 1, 'بِسْمِ اللّٰهِ', 'بسم الله', 'Bismillah', 'Bismillah', 0, 1),
                        (2, 1, 2, 'اَلْحَمْدُ لِلّٰهِ', 'الحمد لله', 'Elhamdulillah', 'Alhamdulillah', 0, 1);
                    INSERT INTO translations (id, verse_id, surah_id, verse_number, author_id, language, text, footnotes_json) VALUES
                        (1, 1, 1, 1, 105, 'tr', 'Rahmeti Bol Olan Allah''ın Adıyla', '[{"number":1,"text":"Merhamet sahibi"}]'),
                        (2, 2, 1, 2, 105, 'tr', 'Hamd sabır ve şükür ile Allah''adır.', NULL),
                        (3, 1, 1, 1, 112, 'en', 'In the Name of Allah.', NULL),
                        (4, 2, 1, 2, 112, 'en', 'All praise is for Allah, Lord of patience.', NULL);
                    """
            )

            let rows = try Row.fetchAll(db, sql: "SELECT id, text FROM translations")
            for row in rows {
                let id: Int = row["id"]
                let text: String = row["text"]
                try db.execute(
                    sql: "INSERT INTO translations_fts (rowid, text) VALUES (?, ?)",
                    arguments: [id, TurkishSearchNormalizer.fold(text)]
                )
            }
        }
        return SQLiteQuranRepository(databaseQueue: queue)
    }
}
