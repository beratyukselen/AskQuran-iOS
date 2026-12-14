import {
  expandSurroundingReferences,
  extractLooseVerseReferences,
  extractValidCitations,
  isValidVerseReference,
  parseVerseReference,
  StreamingCitationSanitizer,
  SURAH_COUNT,
  TOTAL_VERSE_COUNT,
  VERSE_COUNTS_BY_SURAH,
} from "./canon.ts";
import { assert, assertEquals } from "./test_assert.ts";

Deno.test("Quran canon has exactly 114 surahs summing to 6,236 verses", () => {
  assertEquals(VERSE_COUNTS_BY_SURAH.length, SURAH_COUNT);
  const total = VERSE_COUNTS_BY_SURAH.reduce((sum, count) => sum + count, 0);
  assertEquals(total, TOTAL_VERSE_COUNT);
});

Deno.test("isValidVerseReference accepts canonical boundaries and rejects out-of-range", () => {
  assert(isValidVerseReference(1, 1));
  assert(isValidVerseReference(1, 7));
  assert(!isValidVerseReference(1, 8));
  assert(isValidVerseReference(2, 286));
  assert(!isValidVerseReference(2, 287));
  assert(isValidVerseReference(114, 6));
  assert(!isValidVerseReference(114, 7));
  assert(!isValidVerseReference(0, 1));
  assert(!isValidVerseReference(115, 1));
});

Deno.test("parseVerseReference normalizes valid references and rejects malformed strings", () => {
  assertEquals(parseVerseReference("17:32"), "17:32");
  assertEquals(parseVerseReference(" 02:188 "), "2:188");
  assertEquals(parseVerseReference("1:99"), null);
  assertEquals(parseVerseReference("17:32-33"), null);
  assertEquals(parseVerseReference("Bukhari 1:1"), null);
});

Deno.test("extractValidCitations deduplicates, preserves order, and enforces retrieved whitelist", () => {
  const sample = "See [[17:32]], hallucinated [[1:99]], unretrieved [[2:255]], and again [[17:32]] plus [[24:2]].";
  assertEquals(extractValidCitations(sample), ["17:32", "2:255", "24:2"]);

  const retrieved = new Set(["17:32", "24:2"]);
  assertEquals(extractValidCitations(sample, retrieved), ["17:32", "24:2"]);
});

Deno.test("StreamingCitationSanitizer handles split chunks, preserves markdown, and strips hallucinations", () => {
  const allowed = new Set(["17:32", "25:68"]);
  const sanitizer = new StreamingCitationSanitizer(allowed);

  const chunks = [
    "Kur'an metnine göre [not a citation] zina açıkça yasaklanmıştır [",
    "[17:",
    "32]]. Ayrıca uydurma [[1:99]] ve bağlam dışı [[2:255]] atıfları elenmelidir [[",
    "25:68",
    "]]",
    " ve tekrar [[17:32]].",
  ];

  let rendered = "";
  for (const chunk of chunks) {
    rendered += sanitizer.push(chunk);
  }
  rendered += sanitizer.flush();

  assertEquals(
    rendered,
    "Kur'an metnine göre [not a citation] zina açıkça yasaklanmıştır [[17:32]]. Ayrıca uydurma  ve bağlam dışı  atıfları elenmelidir [[25:68]] ve tekrar [[17:32]].",
  );
  assertEquals(sanitizer.citations, ["17:32", "25:68"]);
});

Deno.test("extractLooseVerseReferences and expandSurroundingReferences clamp to surah boundaries", () => {
  const refs = extractLooseVerseReferences("25:68 ayetini ve 1:1 ile geçersiz 1:99 ve 12:00 saatini incele.");
  assertEquals(refs, ["25:68", "1:1"]);

  assertEquals(expandSurroundingReferences(["25:68"], 1, 2), ["25:67", "25:68", "25:69", "25:70"]);
  assertEquals(expandSurroundingReferences(["1:1"], 1, 1), ["1:1", "1:2"]);
  assertEquals(expandSurroundingReferences(["114:6"], 1, 2), ["114:5", "114:6"]);
});
