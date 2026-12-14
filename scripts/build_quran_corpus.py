#!/usr/bin/env python3
"""Offline Quran corpus builder for AskQuran (`Kuran'a Sor`).

Fetches verified Arabic scripture, transliterations, and curated Turkish/English
translations from the Açık Kuran API v1 (https://api.acikkuran.com/v1) and
packages them into a compact, read-only SQLite database with SQLite FTS5
full-text search (`AskQuranApp/Resources/quran.sqlite`).

Security & Licensing:
- `ACIKKURAN_API_KEY` is read ONLY from local `.env` or environment variables
  at build time. Never embed API keys in the iOS app bundle or commit `.env`.
- Data source: Açık Kuran (https://acikkuran.com), licensed under CC BY-NC-SA 4.0.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import sqlite3
import sys
import time
from typing import Any
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

API_BASE_URL = "https://api.acikkuran.com/v1"
DEFAULT_OUTPUT_PATH = Path("AskQuranApp/Resources/quran.sqlite")
DEFAULT_CACHE_DIR = Path("scripts/.cache/acikkuran_v1")
SCHEMA_VERSION = "1"
SOURCE_NAME = "Açık Kuran API v1"
SOURCE_URL = "https://acikkuran.com"
SOURCE_LICENSE = "CC BY-NC-SA 4.0"

# Canonical Hafs 'an 'Asim ayah counts for surahs 1..114 (sum == 6,236).
CANONICAL_SURAH_VERSE_COUNTS: tuple[int, ...] = (
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
    123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
    112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
    34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
    54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
    60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
    14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
    28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
    29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
    15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
    11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
    5, 4, 5, 6,
)
EXPECTED_SURAH_COUNT = 114
EXPECTED_VERSE_COUNT = 6236

_ARABIC_DIACRITICS_RE = re.compile(r"[\u0610-\u061A\u0640\u064B-\u065F\u0670\u06D6-\u06ED]")
_INLINE_FOOTNOTE_RE = re.compile(r"\s*\[\d+\]")
_MULTISPACE_RE = re.compile(r"[ \t]{2,}")
_SPACE_BEFORE_PUNCT_RE = re.compile(r"\s+([,.;:!?])")
_TURKISH_FOLD_TABLE = str.maketrans({
    "İ": "i",
    "I": "i",
    "ı": "i",
    "Ş": "s",
    "ş": "s",
    "Ğ": "g",
    "ğ": "g",
    "Ü": "u",
    "ü": "u",
    "Ö": "o",
    "ö": "o",
    "Ç": "c",
    "ç": "c",
    "Â": "a",
    "â": "a",
    "Î": "i",
    "î": "i",
    "Û": "u",
    "û": "u",
})


class CorpusError(RuntimeError):
    """Raised when ingestion or database verification fails."""


def load_dotenv(env_path: Path = Path(".env")) -> dict[str, str]:
    """Loads key=value pairs from a local .env file without external packages."""
    loaded: dict[str, str] = {}
    if not env_path.is_file():
        return loaded

    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in {"'", '"'}:
            value = value[1:-1]
        loaded[key] = value
    return loaded


def resolve_api_key(env_path: Path = Path(".env")) -> str:
    """Resolves ACIKKURAN_API_KEY from process env or local .env file."""
    key = os.environ.get("ACIKKURAN_API_KEY") or load_dotenv(env_path).get("ACIKKURAN_API_KEY")
    if not key or key == "ak_replace_with_your_key":
        raise CorpusError(
            "Missing ACIKKURAN_API_KEY. Create a free key at https://acikkuran.com/docs/api "
            "and place `ACIKKURAN_API_KEY=ak_...` in your local `.env` file."
        )
    return key.strip()


def strip_arabic_diacritics(text: str) -> str:
    """Removes Arabic diacritics and normalizes Alef forms for plain-text search."""
    without_marks = _ARABIC_DIACRITICS_RE.sub("", text)
    normalized = (
        without_marks.replace("\u0623", "\u0627")
        .replace("\u0625", "\u0627")
        .replace("\u0622", "\u0627")
        .replace("\u0671", "\u0627")
    )
    return _MULTISPACE_RE.sub(" ", normalized).strip()


def clean_translation_text(text: str) -> str:
    """Removes inline bracketed footnote markers like `[1]` while preserving punctuation."""
    cleaned = _INLINE_FOOTNOTE_RE.sub("", text)
    cleaned = _SPACE_BEFORE_PUNCT_RE.sub(r"\1", cleaned)
    return _MULTISPACE_RE.sub(" ", cleaned).strip()


def normalize_search_text(text: str) -> str:
    """Folds Turkish dotless/dotted i (`ı`, `İ`, `I`) and diacritics for ASCII-friendly FTS5."""
    return text.translate(_TURKISH_FOLD_TABLE).lower()


@dataclass(frozen=True)
class AuthorRecord:
    id: int
    name: str
    description: str
    language: str
    is_default: bool = False


@dataclass(frozen=True)
class SurahRecord:
    id: int
    name_tr: str
    name_en: str
    name_arabic: str
    slug: str
    verse_count: int
    start_page: int


@dataclass(frozen=True)
class VerseRecord:
    surah_id: int
    verse_number: int
    arabic_text: str
    arabic_plain: str
    transcription_tr: str
    transcription_en: str
    page_number: int
    juz_number: int


@dataclass(frozen=True)
class TranslationRecord:
    surah_id: int
    verse_number: int
    author_id: int
    language: str
    text: str
    footnotes_json: str | None


class AcikKuranClient:
    """Rate-limited, disk-cached HTTP client for Açık Kuran API v1."""

    def __init__(
        self,
        api_key: str,
        base_url: str = API_BASE_URL,
        cache_dir: Path | None = DEFAULT_CACHE_DIR,
        requests_per_minute: int = 50,
        max_retries: int = 4,
    ) -> None:
        self._api_key = api_key
        self._base_url = base_url.rstrip("/")
        self._cache_dir = cache_dir
        self._min_interval = 60.0 / max(1, requests_per_minute)
        self._max_retries = max_retries
        self._last_request_at = 0.0

    def get_json(
        self,
        path: str,
        params: dict[str, Any] | None = None,
        cache_name: str | None = None,
        refresh_cache: bool = False,
    ) -> dict[str, Any]:
        cache_path = self._resolve_cache_path(cache_name)
        if cache_path and cache_path.is_file() and not refresh_cache:
            return json.loads(cache_path.read_text(encoding="utf-8"))

        url = f"{self._base_url}/{path.lstrip('/')}"
        if params:
            url = f"{url}?{urlencode(params)}"

        headers = {
            "Authorization": f"Bearer {self._api_key}",
            "Accept": "application/json",
            "User-Agent": "AskQuran-iOS-CorpusBuilder/1.0",
        }

        for attempt in range(1, self._max_retries + 1):
            self._pace_request()
            request = Request(url, headers=headers, method="GET")
            try:
                with urlopen(request, timeout=30) as response:
                    payload = json.loads(response.read().decode("utf-8"))
                    if cache_path:
                        cache_path.parent.mkdir(parents=True, exist_ok=True)
                        cache_path.write_text(
                            json.dumps(payload, ensure_ascii=False),
                            encoding="utf-8",
                        )
                    return payload
            except HTTPError as error:
                if error.code == 429 and attempt < self._max_retries:
                    retry_after = float(error.headers.get("Retry-After", "10"))
                    wait_seconds = max(retry_after, 2.0)
                    print(
                        f"Rate limited (429) on {path}. Sleeping {wait_seconds:.1f}s "
                        f"(attempt {attempt}/{self._max_retries})...",
                        file=sys.stderr,
                    )
                    time.sleep(wait_seconds)
                    continue
                if 500 <= error.code < 600 and attempt < self._max_retries:
                    time.sleep(2.0 * attempt)
                    continue
                body = error.read().decode("utf-8", errors="replace")
                raise CorpusError(f"HTTP {error.code} from {url}: {body}") from error
            except URLError as error:
                if attempt < self._max_retries:
                    time.sleep(2.0 * attempt)
                    continue
                raise CorpusError(f"Network error calling {url}: {error}") from error

        raise CorpusError(f"Exhausted retries calling {url}")

    def list_authors(self, refresh_cache: bool = False) -> list[dict[str, Any]]:
        payload = self.get_json("authors", cache_name="authors.json", refresh_cache=refresh_cache)
        return _extract_data_list(payload, "authors")

    def list_surahs(self, refresh_cache: bool = False) -> list[dict[str, Any]]:
        payload = self.get_json("surahs", cache_name="surahs.json", refresh_cache=refresh_cache)
        return _extract_data_list(payload, "surahs")

    def get_surah(
        self,
        surah_id: int,
        author_id: int,
        refresh_cache: bool = False,
    ) -> dict[str, Any]:
        payload = self.get_json(
            f"surahs/{surah_id}",
            params={"author": author_id},
            cache_name=f"author_{author_id}/surah_{surah_id:03d}.json",
            refresh_cache=refresh_cache,
        )
        data = payload.get("data")
        if not isinstance(data, dict):
            raise CorpusError(f"Unexpected payload for surah {surah_id} (author {author_id}).")
        return data

    def _resolve_cache_path(self, cache_name: str | None) -> Path | None:
        if self._cache_dir is None or not cache_name:
            return None
        return self._cache_dir / cache_name

    def _pace_request(self) -> None:
        now = time.monotonic()
        elapsed = now - self._last_request_at
        if elapsed < self._min_interval:
            time.sleep(self._min_interval - elapsed)
        self._last_request_at = time.monotonic()


def _extract_data_list(payload: dict[str, Any], label: str) -> list[dict[str, Any]]:
    data = payload.get("data")
    if not isinstance(data, list):
        raise CorpusError(f"Expected list under 'data' for {label}.")
    return data


def parse_surahs(raw_surahs: list[dict[str, Any]]) -> list[SurahRecord]:
    """Parses `/v1/surahs` items into normalized SurahRecord values."""
    records: list[SurahRecord] = []
    for item in raw_surahs:
        records.append(
            SurahRecord(
                id=int(item["id"]),
                name_tr=str(item["name"]).strip(),
                name_en=str(item.get("name_en") or item["name"]).strip(),
                name_arabic=str(item.get("name_original") or item.get("name_arabic") or "").strip(),
                slug=str(item.get("slug") or "").strip(),
                verse_count=int(item["verse_count"]),
                start_page=int(item["page_number"]) if item.get("page_number") is not None else 0,
            )
        )
    return sorted(records, key=lambda surah: surah.id)


def parse_surah_verses_and_translations(
    surah_payload: dict[str, Any],
    author: AuthorRecord,
) -> tuple[list[VerseRecord], list[TranslationRecord]]:
    """Extracts canonical verses (verse_number >= 1) and translations from a surah payload."""
    surah_id = int(surah_payload["id"])
    raw_verses = surah_payload.get("verses")
    if not isinstance(raw_verses, list):
        raise CorpusError(f"Surah {surah_id} payload missing 'verses' list.")

    verses: list[VerseRecord] = []
    translations: list[TranslationRecord] = []

    for item in raw_verses:
        verse_number = int(item.get("verse_number", 0))
        # Ignore synthetic Basmala entry (`verse_number == 0`) on non-Fatiha/Tawbah surahs.
        if verse_number < 1:
            continue

        arabic_text = str(item.get("verse_simplified") or item.get("verse") or "").strip()
        arabic_plain_source = str(item.get("verse_without_vowel") or arabic_text)
        arabic_plain = strip_arabic_diacritics(arabic_plain_source)

        verses.append(
            VerseRecord(
                surah_id=surah_id,
                verse_number=verse_number,
                arabic_text=arabic_text,
                arabic_plain=arabic_plain,
                transcription_tr=str(item.get("transcription") or "").strip(),
                transcription_en=str(item.get("transcription_en") or "").strip(),
                page_number=int(item.get("page") or 0),
                juz_number=int(item.get("juz_number") or 0),
            )
        )

        translation_obj = item.get("translation")
        if not isinstance(translation_obj, dict):
            raise CorpusError(
                f"Missing translation object for {surah_id}:{verse_number} (author {author.id})."
            )

        cleaned_text = clean_translation_text(str(translation_obj.get("text") or ""))
        footnotes = translation_obj.get("footnotes")
        footnotes_json: str | None = None
        if isinstance(footnotes, list) and footnotes:
            normalized_footnotes = [
                {
                    "number": int(fn.get("number", 0)),
                    "text": str(fn.get("text") or "").strip(),
                }
                for fn in footnotes
                if isinstance(fn, dict) and str(fn.get("text") or "").strip()
            ]
            if normalized_footnotes:
                footnotes_json = json.dumps(normalized_footnotes, ensure_ascii=False)

        translations.append(
            TranslationRecord(
                surah_id=surah_id,
                verse_number=verse_number,
                author_id=author.id,
                language=author.language,
                text=cleaned_text,
                footnotes_json=footnotes_json,
            )
        )

    verses.sort(key=lambda verse: verse.verse_number)
    translations.sort(key=lambda tr: tr.verse_number)
    return verses, translations


SCHEMA_SQL = """
PRAGMA foreign_keys = ON;
PRAGMA page_size = 4096;
PRAGMA journal_mode = DELETE;

CREATE TABLE corpus_metadata (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);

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
    language TEXT NOT NULL CHECK (language IN ('tr', 'en')),
    is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1))
);

CREATE TABLE verses (
    id INTEGER PRIMARY KEY,
    surah_id INTEGER NOT NULL REFERENCES surahs(id),
    verse_number INTEGER NOT NULL,
    arabic_text TEXT NOT NULL,
    arabic_plain TEXT NOT NULL,
    transcription_tr TEXT NOT NULL DEFAULT '',
    transcription_en TEXT NOT NULL DEFAULT '',
    page_number INTEGER NOT NULL,
    juz_number INTEGER NOT NULL,
    UNIQUE (surah_id, verse_number)
);

CREATE INDEX idx_verses_surah_ayah ON verses (surah_id, verse_number);

CREATE TABLE translations (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    verse_id INTEGER NOT NULL REFERENCES verses(id),
    surah_id INTEGER NOT NULL,
    verse_number INTEGER NOT NULL,
    author_id INTEGER NOT NULL REFERENCES authors(id),
    language TEXT NOT NULL CHECK (language IN ('tr', 'en')),
    text TEXT NOT NULL,
    footnotes_json TEXT,
    UNIQUE (verse_id, author_id)
);

CREATE INDEX idx_translations_lookup ON translations (author_id, surah_id, verse_number);
CREATE INDEX idx_translations_verse ON translations (surah_id, verse_number, author_id);

CREATE VIRTUAL TABLE translations_fts USING fts5(
    text,
    content='',
    tokenize='unicode61 remove_diacritics 2'
);
"""


def build_sqlite_database(
    output_path: Path,
    surahs: list[SurahRecord],
    authors: list[AuthorRecord],
    verses: list[VerseRecord],
    translations: list[TranslationRecord],
    expected_surah_counts: tuple[int, ...] = CANONICAL_SURAH_VERSE_COUNTS,
) -> Path:
    """Atomically builds, optimizes, and verifies the bundled read-only SQLite corpus."""
    output_path.parent.mkdir(parents=True, exist_ok=True)
    temp_path = output_path.with_suffix(".sqlite.tmp")
    if temp_path.exists():
        temp_path.unlink()

    sorted_verses = sorted(verses, key=lambda v: (v.surah_id, v.verse_number))
    verse_id_by_ref: dict[tuple[int, int], int] = {
        (v.surah_id, v.verse_number): idx for idx, v in enumerate(sorted_verses, start=1)
    }

    try:
        conn = sqlite3.connect(temp_path)
        try:
            conn.executescript(SCHEMA_SQL)

            metadata_rows = [
                ("schema_version", SCHEMA_VERSION),
                ("source_name", SOURCE_NAME),
                ("source_url", SOURCE_URL),
                ("license", SOURCE_LICENSE),
                ("surah_count", str(len(surahs))),
                ("verse_count", str(len(sorted_verses))),
                ("author_count", str(len(authors))),
                ("built_at_utc", datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")),
            ]
            conn.executemany(
                "INSERT INTO corpus_metadata (key, value) VALUES (?, ?)",
                metadata_rows,
            )

            conn.executemany(
                """
                INSERT INTO surahs (id, name_tr, name_en, name_arabic, slug, verse_count, start_page)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                [
                    (s.id, s.name_tr, s.name_en, s.name_arabic, s.slug, s.verse_count, s.start_page)
                    for s in sorted(surahs, key=lambda s: s.id)
                ],
            )

            conn.executemany(
                """
                INSERT INTO authors (id, name, description, language, is_default)
                VALUES (?, ?, ?, ?, ?)
                """,
                [
                    (a.id, a.name, a.description, a.language, 1 if a.is_default else 0)
                    for a in authors
                ],
            )

            conn.executemany(
                """
                INSERT INTO verses (
                    id, surah_id, verse_number, arabic_text, arabic_plain,
                    transcription_tr, transcription_en, page_number, juz_number
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                [
                    (
                        verse_id_by_ref[(v.surah_id, v.verse_number)],
                        v.surah_id,
                        v.verse_number,
                        v.arabic_text,
                        v.arabic_plain,
                        v.transcription_tr,
                        v.transcription_en,
                        v.page_number,
                        v.juz_number,
                    )
                    for v in sorted_verses
                ],
            )

            conn.executemany(
                """
                INSERT INTO translations (
                    verse_id, surah_id, verse_number, author_id, language, text, footnotes_json
                )
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                [
                    (
                        verse_id_by_ref[(t.surah_id, t.verse_number)],
                        t.surah_id,
                        t.verse_number,
                        t.author_id,
                        t.language,
                        t.text,
                        t.footnotes_json,
                    )
                    for t in sorted(translations, key=lambda t: (t.author_id, t.surah_id, t.verse_number))
                ],
            )

            # Populate contentless FTS5 index with Turkish-folded search text (supports bm25 + small size).
            translation_rows = conn.execute(
                "SELECT id, text FROM translations ORDER BY id ASC"
            ).fetchall()
            conn.executemany(
                "INSERT INTO translations_fts (rowid, text) VALUES (?, ?)",
                [(row_id, normalize_search_text(text)) for row_id, text in translation_rows],
            )
            conn.execute("INSERT INTO translations_fts (translations_fts) VALUES ('optimize')")
            conn.commit()
            conn.execute("ANALYZE")
            conn.execute("VACUUM")
            conn.commit()
        finally:
            conn.close()

        verify_sqlite_database(temp_path, expected_surah_counts=expected_surah_counts)
        temp_path.replace(output_path)
        return output_path
    except Exception:
        if temp_path.exists():
            temp_path.unlink()
        raise


def verify_sqlite_database(
    database_path: Path,
    expected_surah_counts: tuple[int, ...] = CANONICAL_SURAH_VERSE_COUNTS,
) -> dict[str, Any]:
    """Runs strict schema, verse-count, empty-text, and FTS5 checks on `quran.sqlite`."""
    if not database_path.is_file():
        raise CorpusError(f"Database file does not exist: {database_path}")

    conn = sqlite3.connect(f"file:{database_path}?mode=ro", uri=True)
    try:
        integrity = conn.execute("PRAGMA integrity_check").fetchone()
        if not integrity or integrity[0] != "ok":
            raise CorpusError(f"SQLite integrity check failed: {integrity}")

        metadata = dict(conn.execute("SELECT key, value FROM corpus_metadata").fetchall())
        for required_key in ("schema_version", "source_name", "source_url", "license"):
            if not metadata.get(required_key):
                raise CorpusError(f"Missing required corpus_metadata key: {required_key}")

        surah_rows = conn.execute(
            "SELECT id, verse_count FROM surahs ORDER BY id ASC"
        ).fetchall()
        if len(surah_rows) != len(expected_surah_counts):
            raise CorpusError(
                f"Expected {len(expected_surah_counts)} surahs, found {len(surah_rows)}."
            )

        for idx, (surah_id, declared_count) in enumerate(surah_rows, start=1):
            expected_count = expected_surah_counts[idx - 1]
            if surah_id != idx or declared_count != expected_count:
                raise CorpusError(
                    f"Surah {idx} mismatch: got id={surah_id}, verse_count={declared_count}, "
                    f"expected {expected_count}."
                )
            actual_count = conn.execute(
                "SELECT COUNT(*) FROM verses WHERE surah_id = ?", (surah_id,)
            ).fetchone()[0]
            if actual_count != expected_count:
                raise CorpusError(
                    f"Surah {surah_id} has {actual_count} verses in table, expected {expected_count}."
                )

        total_verses = conn.execute("SELECT COUNT(*) FROM verses").fetchone()[0]
        expected_total = sum(expected_surah_counts)
        if total_verses != expected_total:
            raise CorpusError(f"Expected {expected_total} verses, found {total_verses}.")

        empty_arabic = conn.execute(
            "SELECT COUNT(*) FROM verses WHERE TRIM(arabic_text) = '' OR TRIM(arabic_plain) = ''"
        ).fetchone()[0]
        if empty_arabic > 0:
            raise CorpusError(f"Found {empty_arabic} verses with empty Arabic text.")

        authors = conn.execute(
            "SELECT id, name, language, is_default FROM authors ORDER BY language, id"
        ).fetchall()
        if not authors:
            raise CorpusError("No authors found in database.")

        for author_id, author_name, _, _ in authors:
            tr_count = conn.execute(
                "SELECT COUNT(*) FROM translations WHERE author_id = ?", (author_id,)
            ).fetchone()[0]
            if tr_count != expected_total:
                raise CorpusError(
                    f"Author {author_id} ({author_name}) has {tr_count} translations, "
                    f"expected {expected_total}."
                )

        empty_translations = conn.execute(
            "SELECT COUNT(*) FROM translations WHERE TRIM(text) = ''"
        ).fetchone()[0]
        if empty_translations > 0:
            raise CorpusError(f"Found {empty_translations} empty translation rows.")

        translation_total = conn.execute("SELECT COUNT(*) FROM translations").fetchone()[0]
        fts_total = conn.execute("SELECT COUNT(*) FROM translations_fts_docsize").fetchone()[0]
        if fts_total != translation_total:
            raise CorpusError(
                f"FTS5 docsize count ({fts_total}) does not match translations ({translation_total})."
            )

        # Verify FTS5 query + bm25 ranking + join against translations table works cleanly.
        sample_row = conn.execute("SELECT text FROM translations LIMIT 1").fetchone()
        sample_words = re.findall(r"[A-Za-zÇĞİÖŞÜçğıöşü]{4,}", sample_row[0]) if sample_row else []
        if sample_words:
            folded = normalize_search_text(sample_words[0])
            hits = conn.execute(
                """
                SELECT COUNT(*)
                FROM translations_fts
                JOIN translations t ON t.id = translations_fts.rowid
                WHERE translations_fts MATCH ?
                """,
                (folded,),
            ).fetchone()[0]
            if hits < 1:
                raise CorpusError(f"FTS5 sanity search for '{folded}' returned 0 hits.")

        size_bytes = database_path.stat().st_size
        return {
            "path": str(database_path),
            "size_mb": round(size_bytes / (1024 * 1024), 2),
            "surahs": len(surah_rows),
            "verses": total_verses,
            "authors": len(authors),
            "translations": translation_total,
            "license": metadata["license"],
        }
    finally:
        conn.close()


def cmd_list_authors(args: argparse.Namespace) -> int:
    api_key = resolve_api_key(Path(args.env_file))
    client = AcikKuranClient(api_key=api_key, cache_dir=Path(args.cache_dir))
    raw_authors = client.list_authors(refresh_cache=args.refresh_cache)

    filtered = [
        author
        for author in raw_authors
        if str(author.get("language", "")).lower() in {"tr", "en"}
    ]
    filtered.sort(key=lambda a: (str(a.get("language", "")), int(a["id"])))

    for language in ("tr", "en"):
        group = [a for a in filtered if str(a.get("language", "")).lower() == language]
        print(f"\n=== {language.upper()} Authors ({len(group)}) ===")
        for author in group:
            desc = f" — {author['description']}" if author.get("description") else ""
            print(f"  [{int(author['id']):>3}] {author['name']}{desc}")
    return 0


def cmd_build(args: argparse.Namespace) -> int:
    api_key = resolve_api_key(Path(args.env_file))
    author_ids = [int(part.strip()) for part in args.authors.split(",") if part.strip()]
    if not author_ids:
        raise CorpusError("Provide at least one author ID via --authors (e.g., --authors 105,34).")

    client = AcikKuranClient(
        api_key=api_key,
        cache_dir=Path(args.cache_dir),
        requests_per_minute=args.requests_per_minute,
    )

    print("Fetching authors and surah metadata...")
    raw_authors = client.list_authors(refresh_cache=args.refresh_cache)
    raw_by_id = {int(a["id"]): a for a in raw_authors}

    selected_authors: list[AuthorRecord] = []
    for author_id in author_ids:
        if author_id not in raw_by_id:
            raise CorpusError(
                f"Author ID {author_id} not found in /v1/authors. Run `list-authors` first."
            )
        raw = raw_by_id[author_id]
        lang = str(raw.get("language", "")).lower()
        if lang not in {"tr", "en"}:
            raise CorpusError(f"Unsupported language '{lang}' for author {author_id}.")
        selected_authors.append(
            AuthorRecord(
                id=author_id,
                name=str(raw["name"]).strip(),
                description=str(raw.get("description") or "").strip(),
                language=lang,
                is_default=(author_id in {args.default_tr, args.default_en}),
            )
        )

    # Ensure each present language has a default author marked.
    for lang in ("tr", "en"):
        lang_authors = [a for a in selected_authors if a.language == lang]
        if lang_authors and not any(a.is_default for a in lang_authors):
            first_id = lang_authors[0].id
            selected_authors = [
                AuthorRecord(
                    id=a.id,
                    name=a.name,
                    description=a.description,
                    language=a.language,
                    is_default=(True if a.id == first_id else a.is_default),
                )
                for a in selected_authors
            ]

    surahs = parse_surahs(client.list_surahs(refresh_cache=args.refresh_cache))
    if len(surahs) != EXPECTED_SURAH_COUNT:
        raise CorpusError(f"Expected {EXPECTED_SURAH_COUNT} surahs, got {len(surahs)}.")

    verses_by_ref: dict[tuple[int, int], VerseRecord] = {}
    all_translations: list[TranslationRecord] = []

    total_calls = len(selected_authors) * EXPECTED_SURAH_COUNT
    completed = 0

    for author in selected_authors:
        print(f"\nIngesting author [{author.id}] {author.name} ({author.language})...")
        for surah_id in range(1, EXPECTED_SURAH_COUNT + 1):
            surah_payload = client.get_surah(
                surah_id=surah_id,
                author_id=author.id,
                refresh_cache=args.refresh_cache,
            )
            verses, translations = parse_surah_verses_and_translations(surah_payload, author)
            for verse in verses:
                verses_by_ref.setdefault((verse.surah_id, verse.verse_number), verse)
            all_translations.extend(translations)
            completed += 1
            if surah_id % 20 == 0 or surah_id == EXPECTED_SURAH_COUNT:
                print(f"  Progress: {completed}/{total_calls} surah payloads")

    output_path = Path(args.output)
    print(f"\nBuilding and verifying SQLite corpus at {output_path}...")
    build_sqlite_database(
        output_path=output_path,
        surahs=surahs,
        authors=selected_authors,
        verses=list(verses_by_ref.values()),
        translations=all_translations,
    )
    summary = verify_sqlite_database(output_path)
    print("Corpus build succeeded:")
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    summary = verify_sqlite_database(Path(args.database))
    print("Corpus verification passed:")
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    return 0


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Build and verify the bundled AskQuran SQLite corpus from Açık Kuran API v1."
    )
    parser.add_argument(
        "--env-file",
        default=".env",
        help="Path to local .env file containing ACIKKURAN_API_KEY (default: .env).",
    )
    parser.add_argument(
        "--cache-dir",
        default=str(DEFAULT_CACHE_DIR),
        help=f"Directory for resumable API JSON cache (default: {DEFAULT_CACHE_DIR}).",
    )

    subparsers = parser.add_subparsers(dest="command", required=True)

    list_parser = subparsers.add_parser("list-authors", help="List available TR/EN translators.")
    list_parser.add_argument("--refresh-cache", action="store_true")
    list_parser.set_defaults(func=cmd_list_authors)

    build_parser = subparsers.add_parser("build", help="Fetch corpus and build quran.sqlite.")
    build_parser.add_argument(
        "--authors",
        required=True,
        help="Comma-separated Açık Kuran author IDs (e.g., 105,11,34).",
    )
    build_parser.add_argument("--default-tr", type=int, default=105)
    build_parser.add_argument("--default-en", type=int, default=112)
    build_parser.add_argument(
        "--output",
        default=str(DEFAULT_OUTPUT_PATH),
        help=f"Output SQLite database path (default: {DEFAULT_OUTPUT_PATH}).",
    )
    build_parser.add_argument(
        "--requests-per-minute",
        type=int,
        default=50,
        help="Client-side request pacing below the 60 req/min API limit (default: 50).",
    )
    build_parser.add_argument("--refresh-cache", action="store_true")
    build_parser.set_defaults(func=cmd_build)

    verify_parser = subparsers.add_parser("verify", help="Verify an existing quran.sqlite file.")
    verify_parser.add_argument(
        "--database",
        default=str(DEFAULT_OUTPUT_PATH),
        help=f"SQLite path to verify (default: {DEFAULT_OUTPUT_PATH}).",
    )
    verify_parser.set_defaults(func=cmd_verify)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except CorpusError as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
