#!/usr/bin/env python3
"""Seeds Supabase PostgreSQL + pgvector with the 6,236 verified Quran verses
and 768-dim L2-normalized `gemini-embedding-001` vectors.

Reads canonical scripture directly from `AskQuranApp/Resources/quran.sqlite` so
the remote RAG index and local offline iOS corpus stay 100% synchronized.

Security:
- Uses `GEMINI_API_KEY`, `SUPABASE_URL`, and `SUPABASE_SERVICE_ROLE_KEY` from
  local `.env` or process environment variables. Never commit `.env`.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import json
import math
import os
from pathlib import Path
import sqlite3
import sys
import time
from typing import Any, Iterable, TypeVar
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

DEFAULT_SQLITE_PATH = Path("AskQuranApp/Resources/quran.sqlite")
DEFAULT_EMBEDDING_CACHE = Path("scripts/.cache/gemini_embedding_001_768.jsonl")
EMBEDDING_MODEL = "gemini-embedding-001"
EMBEDDING_DIMENSIONS = 768
GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta"
EMBED_BATCH_SIZE = 100
UPSERT_BATCH_SIZE = 200

T = TypeVar("T")


class SeederError(RuntimeError):
    """Raised when embedding generation or Supabase upsert fails."""


@dataclass(frozen=True)
class CanonicalVerseRow:
    id: int
    surah_id: int
    verse_number: int
    surah_name_tr: str
    surah_name_en: str
    arabic_text: str
    text_tr: str
    text_en: str

    @property
    def reference(self) -> str:
        return f"{self.surah_id}:{self.verse_number}"

    def embedding_document_text(self) -> str:
        """Builds a bilingual semantic document for `gemini-embedding-001`."""
        return (
            f"Surah {self.surah_name_en} ({self.surah_name_tr}) {self.reference}\n"
            f"TR: {self.text_tr}\n"
            f"EN: {self.text_en}"
        )

    def content_hash(self) -> str:
        return hashlib.sha256(self.embedding_document_text().encode("utf-8")).hexdigest()


def load_dotenv(env_path: Path = Path(".env")) -> dict[str, str]:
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


def resolve_env(name: str, env_path: Path = Path(".env")) -> str:
    value = os.environ.get(name) or load_dotenv(env_path).get(name)
    if not value or value.startswith("replace_with_"):
        raise SeederError(f"Missing required environment variable `{name}` in `.env` or environment.")
    return value.strip()


def _resolve_supabase_secret_key(env_path: Path = Path(".env")) -> str:
    """Accepts either `SUPABASE_SECRET_KEY` (sb_secret_*) or legacy `SUPABASE_SERVICE_ROLE_KEY`."""
    dotenv = load_dotenv(env_path)
    for name in ("SUPABASE_SECRET_KEY", "SUPABASE_SERVICE_ROLE_KEY"):
        value = os.environ.get(name) or dotenv.get(name)
        if value and not value.startswith("replace_with_"):
            return value.strip()
    raise SeederError(
        "Missing `SUPABASE_SECRET_KEY` (or `SUPABASE_SERVICE_ROLE_KEY`) in `.env` or environment."
    )


def l2_normalize(vector: list[float]) -> list[float]:
    """L2-normalizes a truncated Matryoshka (MRL) embedding vector to unit length."""
    norm = math.sqrt(sum(v * v for v in vector))
    if norm <= 0.0:
        raise SeederError("Encountered zero-norm embedding vector.")
    return [v / norm for v in vector]


def chunked(items: list[T], size: int) -> Iterable[list[T]]:
    if size < 1:
        raise ValueError("Batch size must be >= 1")
    for idx in range(0, len(items), size):
        yield items[idx : idx + size]


def format_pgvector(vector: list[float]) -> str:
    """Formats a float list into pgvector text literal `[0.123456,...]`."""
    return "[" + ",".join(f"{v:.7f}" for v in vector) + "]"


def load_canonical_verses_from_sqlite(
    sqlite_path: Path,
    tr_author_id: int | None = None,
    en_author_id: int | None = None,
) -> list[CanonicalVerseRow]:
    """Reads all canonical verses with default TR & EN translations from `quran.sqlite`."""
    if not sqlite_path.is_file():
        raise SeederError(f"SQLite corpus not found: {sqlite_path}")

    conn = sqlite3.connect(f"file:{sqlite_path}?mode=ro", uri=True)
    try:
        resolved_tr = tr_author_id or _resolve_default_author_id(conn, "tr")
        resolved_en = en_author_id or _resolve_default_author_id(conn, "en")

        rows = conn.execute(
            """
            SELECT
                v.id,
                v.surah_id,
                v.verse_number,
                s.name_tr,
                s.name_en,
                v.arabic_text,
                t_tr.text AS text_tr,
                t_en.text AS text_en
            FROM verses v
            JOIN surahs s ON s.id = v.surah_id
            JOIN translations t_tr ON t_tr.verse_id = v.id AND t_tr.author_id = ?
            JOIN translations t_en ON t_en.verse_id = v.id AND t_en.author_id = ?
            ORDER BY v.id ASC
            """,
            (resolved_tr, resolved_en),
        ).fetchall()

        if not rows:
            raise SeederError("No verses returned from SQLite corpus.")

        return [
            CanonicalVerseRow(
                id=int(r[0]),
                surah_id=int(r[1]),
                verse_number=int(r[2]),
                surah_name_tr=str(r[3]),
                surah_name_en=str(r[4]),
                arabic_text=str(r[5]),
                text_tr=str(r[6]),
                text_en=str(r[7]),
            )
            for r in rows
        ]
    finally:
        conn.close()


def _resolve_default_author_id(conn: sqlite3.Connection, language: str) -> int:
    row = conn.execute(
        "SELECT id FROM authors WHERE language = ? ORDER BY is_default DESC, id ASC LIMIT 1",
        (language,),
    ).fetchone()
    if not row:
        raise SeederError(f"No author found for language '{language}' in SQLite corpus.")
    return int(row[0])


def load_embedding_cache(cache_path: Path) -> dict[int, tuple[str, list[float]]]:
    """Loads previously computed `(content_hash, normalized_vector)` entries by verse_id."""
    cache: dict[int, tuple[str, list[float]]] = {}
    if not cache_path.is_file():
        return cache

    for line in cache_path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        item = json.loads(line)
        verse_id = int(item["verse_id"])
        vec = [float(x) for x in item["embedding"]]
        if len(vec) == EMBEDDING_DIMENSIONS:
            cache[verse_id] = (str(item["hash"]), vec)
    return cache


def append_embedding_cache(
    cache_path: Path,
    entries: list[tuple[int, str, list[float]]],
) -> None:
    cache_path.parent.mkdir(parents=True, exist_ok=True)
    with cache_path.open("a", encoding="utf-8") as handle:
        for verse_id, content_hash, vector in entries:
            handle.write(
                json.dumps(
                    {"verse_id": verse_id, "hash": content_hash, "embedding": vector},
                    separators=(",", ":"),
                )
                + "\n"
            )


def _http_post_json(
    url: str,
    payload: Any,
    headers: dict[str, str],
    max_retries: int = 4,
) -> Any:
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    merged_headers = {"Content-Type": "application/json", **headers}

    for attempt in range(1, max_retries + 1):
        request = Request(url, data=data, headers=merged_headers, method="POST")
        try:
            with urlopen(request, timeout=60) as response:
                raw = response.read().decode("utf-8")
                return json.loads(raw) if raw.strip() else None
        except HTTPError as error:
            body = error.read().decode("utf-8", errors="replace")
            if error.code in {429, 500, 502, 503, 504} and attempt < max_retries:
                wait = float(error.headers.get("Retry-After", str(2 * attempt)))
                print(
                    f"HTTP {error.code} from {url.split('?')[0]}; retrying in {wait:.1f}s "
                    f"(attempt {attempt}/{max_retries})...",
                    file=sys.stderr,
                )
                time.sleep(max(wait, 1.5))
                continue
            raise SeederError(f"HTTP {error.code} from {url.split('?')[0]}: {body[:600]}") from error
        except URLError as error:
            if attempt < max_retries:
                time.sleep(2.0 * attempt)
                continue
            raise SeederError(f"Network error calling {url.split('?')[0]}: {error}") from error

    raise SeederError(f"Exhausted retries calling {url.split('?')[0]}")


def embed_batch_gemini(
    api_key: str,
    verses: list[CanonicalVerseRow],
    model: str = EMBEDDING_MODEL,
    dimensions: int = EMBEDDING_DIMENSIONS,
) -> list[list[float]]:
    """Calls Gemini `batchEmbedContents` (`RETRIEVAL_DOCUMENT`) and L2-normalizes vectors."""
    url = f"{GEMINI_API_BASE}/models/{model}:batchEmbedContents"
    requests_body = [
        {
            "model": f"models/{model}",
            "content": {"parts": [{"text": verse.embedding_document_text()}]},
            "taskType": "RETRIEVAL_DOCUMENT",
            "title": f"{verse.surah_name_en} ({verse.surah_name_tr}) {verse.reference}",
            "outputDimensionality": dimensions,
        }
        for verse in verses
    ]

    response = _http_post_json(
        url=url,
        payload={"requests": requests_body},
        headers={"x-goog-api-key": api_key},
    )
    embeddings = response.get("embeddings") if isinstance(response, dict) else None
    if not isinstance(embeddings, list) or len(embeddings) != len(verses):
        raise SeederError("Gemini batchEmbedContents returned unexpected embedding count.")

    normalized: list[list[float]] = []
    for entry in embeddings:
        values = entry.get("values")
        if not isinstance(values, list) or len(values) != dimensions:
            raise SeederError(f"Expected {dimensions}-dim vector, got {len(values or [])}.")
        normalized.append(l2_normalize([float(x) for x in values]))
    return normalized


def embed_query_gemini(
    api_key: str,
    query_text: str,
    model: str = EMBEDDING_MODEL,
    dimensions: int = EMBEDDING_DIMENSIONS,
) -> list[float]:
    """Embeds a single user search query with `RETRIEVAL_QUERY` and L2 normalization."""
    url = f"{GEMINI_API_BASE}/models/{model}:embedContent"
    payload = {
        "model": f"models/{model}",
        "content": {"parts": [{"text": query_text}]},
        "taskType": "RETRIEVAL_QUERY",
        "outputDimensionality": dimensions,
    }
    response = _http_post_json(
        url=url,
        payload=payload,
        headers={"x-goog-api-key": api_key},
    )
    values = (response or {}).get("embedding", {}).get("values")
    if not isinstance(values, list) or len(values) != dimensions:
        raise SeederError("Gemini embedContent returned unexpected vector dimensions.")
    return l2_normalize([float(x) for x in values])


def _supabase_auth_headers(service_key: str) -> dict[str, str]:
    """Builds PostgREST auth headers for both modern `sb_secret_*` and legacy JWT keys."""
    headers = {"apikey": service_key}
    # Legacy service_role JWTs (`eyJ...`) require `Authorization: Bearer`, whereas
    # modern opaque `sb_secret_*` keys are authenticated via `apikey` only.
    if not service_key.startswith("sb_"):
        headers["Authorization"] = f"Bearer {service_key}"
    return headers


def supabase_upsert(
    supabase_url: str,
    service_role_key: str,
    table: str,
    on_conflict: str,
    rows: list[dict[str, Any]],
) -> None:
    url = f"{supabase_url.rstrip('/')}/rest/v1/{table}?on_conflict={on_conflict}"
    headers = {
        **_supabase_auth_headers(service_role_key),
        "Prefer": "resolution=merge-duplicates,return=minimal",
    }
    _http_post_json(url=url, payload=rows, headers=headers)


def supabase_rpc(
    supabase_url: str,
    service_role_key: str,
    function_name: str,
    params: dict[str, Any],
) -> Any:
    url = f"{supabase_url.rstrip('/')}/rest/v1/rpc/{function_name}"
    headers = _supabase_auth_headers(service_role_key)
    return _http_post_json(url=url, payload=params, headers=headers)


def cmd_seed(args: argparse.Namespace) -> int:
    env_path = Path(args.env_file)
    gemini_key = resolve_env("GEMINI_API_KEY", env_path)
    supabase_url = resolve_env("SUPABASE_URL", env_path)
    service_key = _resolve_supabase_secret_key(env_path)

    verses = load_canonical_verses_from_sqlite(Path(args.sqlite))
    print(f"Loaded {len(verses)} canonical verses from {args.sqlite}.")

    cache_path = Path(args.cache_file)
    cache = load_embedding_cache(cache_path)
    pending = [
        verse
        for verse in verses
        if verse.id not in cache or cache[verse.id][0] != verse.content_hash()
    ]
    print(f"Embedding cache hits: {len(verses) - len(pending)} | Pending Gemini calls: {len(pending)}")

    if pending:
        batches = list(chunked(pending, EMBED_BATCH_SIZE))
        for idx, batch in enumerate(batches, start=1):
            vectors = embed_batch_gemini(api_key=gemini_key, verses=batch)
            new_entries: list[tuple[int, str, list[float]]] = []
            for verse, vector in zip(batch, vectors):
                content_hash = verse.content_hash()
                cache[verse.id] = (content_hash, vector)
                new_entries.append((verse.id, content_hash, vector))
            append_embedding_cache(cache_path, new_entries)
            if idx % 10 == 0 or idx == len(batches):
                print(f"  Embedded batch {idx}/{len(batches)} ({min(idx * EMBED_BATCH_SIZE, len(pending))}/{len(pending)})")

    print("Upserting public.quran_verses to Supabase...")
    verse_batches = list(chunked(verses, UPSERT_BATCH_SIZE))
    for idx, batch in enumerate(verse_batches, start=1):
        payload = [
            {
                "id": v.id,
                "surah_id": v.surah_id,
                "verse_number": v.verse_number,
                "surah_name_tr": v.surah_name_tr,
                "surah_name_en": v.surah_name_en,
                "arabic_text": v.arabic_text,
                "text_tr": v.text_tr,
                "text_en": v.text_en,
            }
            for v in batch
        ]
        supabase_upsert(supabase_url, service_key, "quran_verses", "id", payload)
        if idx % 10 == 0 or idx == len(verse_batches):
            print(f"  Upserted quran_verses batch {idx}/{len(verse_batches)}")

    print("Upserting public.verse_embeddings (768-dim pgvector) to Supabase...")
    for idx, batch in enumerate(verse_batches, start=1):
        payload = [
            {
                "verse_id": v.id,
                "model_name": EMBEDDING_MODEL,
                "embedding": format_pgvector(cache[v.id][1]),
                "embedded_text_hash": cache[v.id][0],
            }
            for v in batch
        ]
        supabase_upsert(supabase_url, service_key, "verse_embeddings", "verse_id", payload)
        if idx % 10 == 0 or idx == len(verse_batches):
            print(f"  Upserted verse_embeddings batch {idx}/{len(verse_batches)}")

    print("Supabase pgvector seeding completed successfully!")
    return 0


def cmd_test_search(args: argparse.Namespace) -> int:
    env_path = Path(args.env_file)
    gemini_key = resolve_env("GEMINI_API_KEY", env_path)
    supabase_url = resolve_env("SUPABASE_URL", env_path)
    service_key = _resolve_supabase_secret_key(env_path)

    vector = embed_query_gemini(api_key=gemini_key, query_text=args.query)
    hits = supabase_rpc(
        supabase_url,
        service_key,
        "hybrid_search_verses",
        {
            "query_text": args.query,
            "query_embedding": format_pgvector(vector),
            "match_language": args.language,
            "match_count": args.limit,
        },
    )

    print(f"\nHybrid RRF Search ({args.language}) for: {args.query!r}")
    for rank, row in enumerate(hits or [], start=1):
        snippet = row["text_tr"] if args.language == "tr" else row["text_en"]
        print(
            f"  {rank:>2}. [{row['reference']}] "
            f"(sim={row['semantic_similarity']:.3f}, rrf={row['rrf_score']:.4f}) "
            f"{snippet[:110]}"
        )
    return 0


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Seed Supabase pgvector with 6,236 Quran verse embeddings via Gemini API."
    )
    parser.add_argument("--env-file", default=".env")
    subparsers = parser.add_subparsers(dest="command", required=True)

    seed_parser = subparsers.add_parser("seed", help="Embed and upsert all 6,236 verses to Supabase.")
    seed_parser.add_argument("--sqlite", default=str(DEFAULT_SQLITE_PATH))
    seed_parser.add_argument("--cache-file", default=str(DEFAULT_EMBEDDING_CACHE))
    seed_parser.set_defaults(func=cmd_seed)

    search_parser = subparsers.add_parser(
        "test-search",
        help="Run a live hybrid_search_verses RPC test query against Supabase.",
    )
    search_parser.add_argument("query", help="Natural-language query to test.")
    search_parser.add_argument("--language", choices=("tr", "en"), default="tr")
    search_parser.add_argument("--limit", type=int, default=8)
    search_parser.set_defaults(func=cmd_test_search)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except SeederError as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
