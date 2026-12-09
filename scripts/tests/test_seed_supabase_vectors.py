"""Unit tests for the Supabase pgvector embedding seeder."""

from __future__ import annotations

import math
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import seed_supabase_vectors as seeder  # noqa: E402


class TestVectorSeederUtilities(unittest.TestCase):
    def test_l2_normalize_produces_unit_vector(self) -> None:
        normalized = seeder.l2_normalize([3.0, 4.0, 0.0])
        self.assertAlmostEqual(normalized[0], 0.6, places=6)
        self.assertAlmostEqual(normalized[1], 0.8, places=6)
        norm = math.sqrt(sum(v * v for v in normalized))
        self.assertAlmostEqual(norm, 1.0, places=6)

    def test_l2_normalize_rejects_zero_vector(self) -> None:
        with self.assertRaises(seeder.SeederError):
            seeder.l2_normalize([0.0, 0.0, 0.0])

    def test_bilingual_document_format_and_hash_determinism(self) -> None:
        verse = seeder.CanonicalVerseRow(
            id=195,
            surah_id=2,
            verse_number=188,
            surah_name_tr="Bakara",
            surah_name_en="Al-Baqarah",
            arabic_text="وَلَا تَأْكُلُوا",
            text_tr="Birbirinizin mallarını haksız şekilde yemeyin.",
            text_en="Do not consume one another's wealth unjustly.",
        )

        doc = verse.embedding_document_text()
        self.assertIn("Al-Baqarah (Bakara) 2:188", doc)
        self.assertIn("TR: Birbirinizin mallarını", doc)
        self.assertIn("EN: Do not consume", doc)
        self.assertEqual(verse.content_hash(), verse.content_hash())
        self.assertEqual(len(verse.content_hash()), 64)

    def test_chunked_splits_6236_into_63_batches_of_100(self) -> None:
        batches = list(seeder.chunked(list(range(6236)), 100))
        self.assertEqual(len(batches), 63)
        self.assertEqual(len(batches[0]), 100)
        self.assertEqual(len(batches[-1]), 36)

    def test_format_pgvector_literal(self) -> None:
        self.assertEqual(seeder.format_pgvector([0.5, -0.25]), "[0.5000000,-0.2500000]")

    def test_supabase_auth_headers_support_modern_and_legacy_keys(self) -> None:
        modern = seeder._supabase_auth_headers("sb_secret_abc123")
        self.assertEqual(modern, {"apikey": "sb_secret_abc123"})

        legacy = seeder._supabase_auth_headers("eyJhbGciOiJIUzI1NiJ9.payload.sig")
        self.assertEqual(
            legacy,
            {
                "apikey": "eyJhbGciOiJIUzI1NiJ9.payload.sig",
                "Authorization": "Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig",
            },
        )

    def test_embedding_cache_roundtrip(self) -> None:
        unit_vec = [0.0] * seeder.EMBEDDING_DIMENSIONS
        unit_vec[0] = 1.0

        with tempfile.TemporaryDirectory() as tmp:
            cache_file = Path(tmp) / "cache.jsonl"
            seeder.append_embedding_cache(cache_file, [(1, "abc123", unit_vec)])
            loaded = seeder.load_embedding_cache(cache_file)
            self.assertIn(1, loaded)
            self.assertEqual(loaded[1][0], "abc123")
            self.assertEqual(len(loaded[1][1]), seeder.EMBEDDING_DIMENSIONS)
            self.assertAlmostEqual(loaded[1][1][0], 1.0, places=6)

    def test_loads_all_6236_canonical_verses_from_bundled_sqlite(self) -> None:
        sqlite_path = Path("AskQuranApp/Resources/quran.sqlite")
        if not sqlite_path.is_file():
            self.skipTest("Bundled quran.sqlite not present")

        verses = seeder.load_canonical_verses_from_sqlite(sqlite_path)
        self.assertEqual(len(verses), 6236)
        self.assertEqual(verses[0].reference, "1:1")
        self.assertEqual(verses[-1].reference, "114:6")
        self.assertTrue(all(v.text_tr and v.text_en and v.arabic_text for v in verses))


if __name__ == "__main__":
    unittest.main()
