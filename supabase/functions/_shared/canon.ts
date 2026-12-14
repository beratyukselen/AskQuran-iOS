/**
 * Canonical Hafs 'an 'Asim structure of the Quran (114 surahs, 6,236 verses).
 * Mirrors `LocalPackages/QuranCore/Sources/QuranCore/Models/QuranCanon.swift` so
 * backend and iOS client enforce the exact same zero-hallucination whitelist.
 */
export const SURAH_COUNT = 114;
export const TOTAL_VERSE_COUNT = 6_236;

export const VERSE_COUNTS_BY_SURAH: readonly number[] = [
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
];

const REFERENCE_PATTERN = /^(\d{1,3}):(\d{1,3})$/;
const MAX_CITATION_TOKEN_LENGTH = 16; // Longest canonical token `[[114:286]]` is 11 chars.

/** Returns the canonical ayah count for a 1-based surah number, or `null` if invalid. */
export function verseCountForSurah(surah: number): number | null {
  if (!Number.isInteger(surah) || surah < 1 || surah > SURAH_COUNT) {
    return null;
  }
  return VERSE_COUNTS_BY_SURAH[surah - 1];
}

/** Returns `true` iff `(surah, ayah)` exists in the canonical 6,236-verse corpus. */
export function isValidVerseReference(surah: number, ayah: number): boolean {
  const maxAyah = verseCountForSurah(surah);
  if (maxAyah === null) {
    return false;
  }
  return Number.isInteger(ayah) && ayah >= 1 && ayah <= maxAyah;
}

/**
 * Parses and normalizes a `surah:ayah` string against the 6,236-verse canon.
 * Returns normalized `"surah:ayah"` (e.g. `"2:188"`) or `null` if invalid.
 */
export function parseVerseReference(raw: string): string | null {
  const trimmed = raw.trim();
  const match = REFERENCE_PATTERN.exec(trimmed);
  if (!match) {
    return null;
  }

  const surah = Number.parseInt(match[1], 10);
  const ayah = Number.parseInt(match[2], 10);
  if (!isValidVerseReference(surah, ayah)) {
    return null;
  }

  return `${surah}:${ayah}`;
}

/**
 * Extracts unique canonically valid `[[surah:ayah]]` references in order of first appearance.
 * When `allowedReferences` is supplied, only references present in that retrieved set are kept.
 */
export function extractValidCitations(
  text: string,
  allowedReferences?: ReadonlySet<string>,
): string[] {
  const results: string[] = [];
  const seen = new Set<string>();

  let searchStart = 0;
  while (searchStart < text.length) {
    const openIndex = text.indexOf("[[", searchStart);
    if (openIndex === -1) {
      break;
    }

    const closeIndex = text.indexOf("]]", openIndex + 2);
    if (closeIndex === -1) {
      break;
    }

    const rawToken = text.slice(openIndex + 2, closeIndex);
    const parsed = parseVerseReference(rawToken);
    if (
      parsed !== null &&
      (!allowedReferences || allowedReferences.has(parsed)) &&
      !seen.has(parsed)
    ) {
      seen.add(parsed);
      results.push(parsed);
    }

    searchStart = closeIndex + 2;
  }

  return results;
}

const LOOSE_REFERENCE_PATTERN = /\b(\d{1,3}):(\d{1,3})\b/g;

/**
 * Extracts canonically valid `surah:ayah` references from free-form text (with or
 * without `[[...]]` brackets), e.g., `"25:68 ayetini biraz açar mısın?"`.
 */
export function extractLooseVerseReferences(text: string): string[] {
  const results: string[] = [];
  const seen = new Set<string>();
  for (const match of text.matchAll(LOOSE_REFERENCE_PATTERN)) {
    const surah = Number.parseInt(match[1], 10);
    const ayah = Number.parseInt(match[2], 10);
    if (isValidVerseReference(surah, ayah)) {
      const normalized = `${surah}:${ayah}`;
      if (!seen.has(normalized)) {
        seen.add(normalized);
        results.push(normalized);
      }
    }
  }
  return results;
}

/**
 * Expands explicitly requested verse references with nearby surrounding ayahs
 * (`-before` to `+after`, clamped to canonical surah bounds) so follow-ups like
 * "what comes after 25:68?" naturally include 25:69 and 25:70.
 */
export function expandSurroundingReferences(
  references: readonly string[],
  before = 1,
  after = 2,
): string[] {
  const expanded: string[] = [];
  const seen = new Set<string>();

  for (const raw of references) {
    const parsed = parseVerseReference(raw);
    if (!parsed) continue;
    const [surah, ayah] = parsed.split(":").map(Number);
    const maxAyah = verseCountForSurah(surah);
    if (maxAyah === null) continue;

    const start = Math.max(1, ayah - before);
    const end = Math.min(maxAyah, ayah + after);
    for (let current = start; current <= end; current++) {
      const id = `${surah}:${current}`;
      if (!seen.has(id)) {
        seen.add(id);
        expanded.push(id);
      }
    }
  }

  return expanded;
}

/**
 * Stateful streaming sanitizer that validates `[[surah:ayah]]` tokens across arbitrary
 * chunk boundaries before text is written to the SSE wire.
 *
 * - Valid (and optionally retrieved-context grounded) tokens pass through normalized.
 * - Hallucinated or out-of-range tokens (e.g., `[[1:99]]`) are stripped before delivery.
 * - Normal prose without `[` streams immediately with zero buffering delay.
 */
export class StreamingCitationSanitizer {
  private pending = "";
  private readonly seen = new Set<string>();
  private readonly orderedCitations: string[] = [];
  private readonly allowedReferences?: ReadonlySet<string>;

  constructor(allowedReferences?: ReadonlySet<string>) {
    this.allowedReferences = allowedReferences;
  }

  get citations(): string[] {
    return [...this.orderedCitations];
  }

  push(chunk: string): string {
    if (!chunk) {
      return "";
    }
    this.pending += chunk;
    return this.drain(false);
  }

  flush(): string {
    return this.drain(true);
  }

  private drain(isFinal: boolean): string {
    let output = "";

    while (this.pending.length > 0) {
      const bracketIndex = this.pending.indexOf("[");
      if (bracketIndex === -1) {
        output += this.pending;
        this.pending = "";
        break;
      }

      if (bracketIndex > 0) {
        output += this.pending.slice(0, bracketIndex);
        this.pending = this.pending.slice(bracketIndex);
      }

      // Now `this.pending` starts with `[`.
      if (this.pending.length === 1) {
        if (isFinal) {
          output += this.pending;
          this.pending = "";
        }
        break;
      }

      if (this.pending[1] !== "[") {
        // Single `[` (e.g. markdown link), not a citation token.
        output += "[";
        this.pending = this.pending.slice(1);
        continue;
      }

      // Starts with `[[`. Look for closing `]]`.
      const closeIndex = this.pending.indexOf("]]", 2);
      if (closeIndex === -1) {
        // If buffer grew too long or hit a newline, it cannot be a valid `[[surah:ayah]]` token.
        if (
          isFinal ||
          this.pending.length > MAX_CITATION_TOKEN_LENGTH ||
          this.pending.includes("\n")
        ) {
          output += this.pending.slice(0, 2);
          this.pending = this.pending.slice(2);
          continue;
        }
        // Wait for more bytes to complete the citation token.
        break;
      }

      const rawInner = this.pending.slice(2, closeIndex);
      this.pending = this.pending.slice(closeIndex + 2);

      const canonical = parseVerseReference(rawInner);
      const isAllowed =
        canonical !== null &&
        (!this.allowedReferences || this.allowedReferences.has(canonical));

      if (isAllowed) {
        if (!this.seen.has(canonical)) {
          this.seen.add(canonical);
          this.orderedCitations.push(canonical);
        }
        output += `[[${canonical}]]`;
      }
      // Invalid or ungrounded `[[...]]` tokens are intentionally stripped.
    }

    return output;
  }
}
