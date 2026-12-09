"""Unit tests for the offline AskQuran SQLite corpus builder."""

from __future__ import annotations

import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import build_quran_corpus as corpus  # noqa: E402


class TestCanonicalCorpusConstants(unittest.TestCase):
    def test_canonical_surah_counts_sum_to_6236(self) -> None:
        self.assertEqual(len(corpus.CANONICAL_SURAH_VERSE_COUNTS), 114)
        self.assertEqual(sum(corpus.CANONICAL_SURAH_VERSE_COUNTS), 6236)
        self.assertEqual(corpus.CANONICAL_SURAH_VERSE_COUNTS[0], 7)   # Al-Fatiha
        self.assertEqual(corpus.CANONICAL_SURAH_VERSE_COUNTS[1], 286)  # Al-Baqarah
        self.assertEqual(corpus.CANONICAL_SURAH_VERSE_COUNTS[111], 4)  # Al-Ikhlas
        self.assertEqual(corpus.CANONICAL_SURAH_VERSE_COUNTS[113], 6)  # An-Nas


class TestTextNormalization(unittest.TestCase):
    def test_strip_arabic_diacritics_normalizes_text(self) -> None:
        vocalized = "قُلْ هُوَ اللّٰهُ أَحَدٌ"
        plain = corpus.strip_arabic_diacritics(vocalized)
        self.assertEqual(plain, "قل هو الله احد")

    def test_clean_translation_text_strips_inline_footnote_markers(self) -> None:
        raw = 'De ki: "O Allah[1] Ehad\'dır.[2]" (Tek ve eşsizdir).'
        cleaned = corpus.clean_translation_text(raw)
        self.assertEqual(cleaned, 'De ki: "O Allah Ehad\'dır." (Tek ve eşsizdir).')

    def test_load_dotenv_parses_quoted_and_unquoted_values(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            env_file = Path(tmp) / ".env"
            env_file.write_text(
                '# comment\n\nACIKKURAN_API_KEY="ak_test_123"\nOTHER=value\n',
                encoding="utf-8",
            )
            parsed = corpus.load_dotenv(env_file)
            self.assertEqual(parsed["ACIKKURAN_API_KEY"], "ak_test_123")
            self.assertEqual(parsed["OTHER"], "value")


class TestPayloadParsingAndSQLiteBuild(unittest.TestCase):
    def test_ignores_synthetic_verse_zero_basmala_and_builds_fts5_database(self) -> None:
        author_tr = corpus.AuthorRecord(
            id=105,
            name="Erhan Aktaş",
            description="Kerim Kur'an",
            language="tr",
            is_default=True,
        )
        author_en = corpus.AuthorRecord(
            id=34,
            name="The Monotheist Group",
            description="The Quran",
            language="en",
            is_default=True,
        )

        surah_payload_tr = {
            "id": 1,
            "verses": [
                {
                    "verse_number": 0,
                    "verse": "بِسْمِ اللّٰهِ",
                    "translation": {"text": "Synthetic basmala should be ignored"},
                },
                {
                    "verse_number": 1,
                    "verse": "قُلْ هُوَ اللّٰهُ اَحَدٌ",
                    "page": 604,
                    "juz_number": 30,
                    "transcription": "Kul huvallahu ehad.",
                    "transcription_en": "Qul huwa Allahu ahad.",
                    "translation": {
                        "text": "De ki: O Allah[1] birdir, şükür O'nadır.",
                        "footnotes": [{"number": 1, "text": "Tek olan ilah"}],
                    },
                },
                {
                    "verse_number": 2,
                    "verse": "اَللّٰهُ الصَّمَدُ",
                    "page": 604,
                    "juz_number": 30,
                    "transcription": "Allahu's-samed.",
                    "transcription_en": "Allahu as-samad.",
                    "translation": {
                        "text": "Allah Samed'dir, sabır ve adalet sahibidir.",
                        "footnotes": None,
                    },
                },
            ],
        }

        surah_payload_en = {
            "id": 1,
            "verses": [
                {
                    "verse_number": 1,
                    "verse": "قُلْ هُوَ اللّٰهُ اَحَدٌ",
                    "page": 604,
                    "juz_number": 30,
                    "transcription": "Kul huvallahu ehad.",
                    "transcription_en": "Qul huwa Allahu ahad.",
                    "translation": {
                        "text": "Say: He is God, the One[1].",
                        "footnotes": [],
                    },
                },
                {
                    "verse_number": 2,
                    "verse": "اَللّٰهُ الصَّمَدُ",
                    "page": 604,
                    "juz_number": 30,
                    "transcription": "Allahu's-samed.",
                    "transcription_en": "Allahu as-samad.",
                    "translation": {
                        "text": "God, the Eternal Refuge of justice and patience.",
                    },
                },
            ],
        }

        verses_tr, tr_rows = corpus.parse_surah_verses_and_translations(surah_payload_tr, author_tr)
        _, en_rows = corpus.parse_surah_verses_and_translations(surah_payload_en, author_en)

        self.assertEqual(len(verses_tr), 2)
        self.assertEqual([v.verse_number for v in verses_tr], [1, 2])
        self.assertEqual(tr_rows[0].text, "De ki: O Allah birdir, şükür O'nadır.")
        self.assertEqual(json.loads(tr_rows[0].footnotes_json or "[]")[0]["number"], 1)

        surahs = [
            corpus.SurahRecord(
                id=1,
                name_tr="İhlas",
                name_en="Al-Ikhlas",
                name_arabic="سورة الإخلاص",
                slug="ihlas",
                verse_count=2,
                start_page=604,
            )
        ]

        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "quran.sqlite"
            corpus.build_sqlite_database(
                output_path=db_path,
                surahs=surahs,
                authors=[author_tr, author_en],
                verses=verses_tr,
                translations=tr_rows + en_rows,
                expected_surah_counts=(2,),
            )

            summary = corpus.verify_sqlite_database(db_path, expected_surah_counts=(2,))
            self.assertEqual(summary["verses"], 2)
            self.assertEqual(summary["translations"], 4)
            self.assertEqual(summary["license"], "CC BY-NC-SA 4.0")

            # Verify Turkish dotless-i (`sabir` -> `sabır`) & diacritic (`sukur` -> `şükür`) FTS5 search.
            conn = sqlite3.connect(db_path)
            try:
                tr_sukur = conn.execute(
                    """
                    SELECT t.surah_id, t.verse_number
                    FROM translations_fts
                    JOIN translations t ON t.id = translations_fts.rowid
                    WHERE translations_fts MATCH ?
                    """,
                    (corpus.normalize_search_text("sukur"),),
                ).fetchall()
                tr_sabir = conn.execute(
                    """
                    SELECT t.surah_id, t.verse_number
                    FROM translations_fts
                    JOIN translations t ON t.id = translations_fts.rowid
                    WHERE translations_fts MATCH ?
                    """,
                    (corpus.normalize_search_text("sabir"),),
                ).fetchall()
                en_hits = conn.execute(
                    """
                    SELECT t.surah_id, t.verse_number
                    FROM translations_fts
                    JOIN translations t ON t.id = translations_fts.rowid
                    WHERE translations_fts MATCH ?
                    """,
                    (corpus.normalize_search_text("patience"),),
                ).fetchall()
                self.assertEqual(tr_sukur, [(1, 1)])
                self.assertEqual(tr_sabir, [(1, 2)])
                self.assertEqual(en_hits, [(1, 2)])
            finally:
                conn.close()

    def test_verify_rejects_mismatched_verse_count(self) -> None:
        author = corpus.AuthorRecord(id=105, name="Test", description="", language="tr", is_default=True)
        surahs = [
            corpus.SurahRecord(
                id=1,
                name_tr="Fatiha",
                name_en="Al-Fatiha",
                name_arabic="سورة الفاتحة",
                slug="fatiha",
                verse_count=1,
                start_page=1,
            )
        ]
        verses = [
            corpus.VerseRecord(
                surah_id=1,
                verse_number=1,
                arabic_text="الحمد لله",
                arabic_plain="الحمد لله",
                transcription_tr="Elhamdulillah",
                transcription_en="Alhamdulillah",
                page_number=1,
                juz_number=1,
            )
        ]
        translations = [
            corpus.TranslationRecord(
                surah_id=1,
                verse_number=1,
                author_id=105,
                language="tr",
                text="Hamd Allah'adır.",
                footnotes_json=None,
            )
        ]

        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "bad.sqlite"
            with self.assertRaises(corpus.CorpusError):
                corpus.build_sqlite_database(
                    output_path=db_path,
                    surahs=surahs,
                    authors=[author],
                    verses=verses,
                    translations=translations,
                    expected_surah_counts=(7,),
                )
            # Atomic write: broken temp file must not leave an invalid output behind.
            self.assertFalse(db_path.exists())


if __name__ == "__main__":
    unittest.main()
