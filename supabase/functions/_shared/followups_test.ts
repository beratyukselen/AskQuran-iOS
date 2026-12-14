import { parseFollowUpSuggestions, StreamingFollowUpSplitter } from "./followups.ts";
import { assertEquals } from "./test_assert.ts";

Deno.test("parseFollowUpSuggestions parses plain and fenced JSON, trims, deduplicates, and caps at 3", () => {
  const raw = '```json\n["  Zina sonrası tövbe nasıl geçer? ", "zina sonrası tövbe nasıl geçer?", "İffetle ilgili ayetler nelerdir?", "Üçüncü soru nedir?", "Dördüncü elenmeli?"]\n```';
  assertEquals(parseFollowUpSuggestions(raw), [
    "Zina sonrası tövbe nasıl geçer?",
    "İffetle ilgili ayetler nelerdir?",
    "Üçüncü soru nedir?",
  ]);

  assertEquals(parseFollowUpSuggestions("malformed output"), []);
  assertEquals(parseFollowUpSuggestions('["short"]'), []);
});

Deno.test("StreamingFollowUpSplitter strips split <<FOLLOWUPS>> tags without leaking to delta prose", () => {
  const splitter = new StreamingFollowUpSplitter();
  const chunks = [
    "Kur'an'da bu konu açıkça ele alınır [[25:68]]. ",
    "Örnek olarak 1 < 2 ifadesi korunur.\n",
    "\n<<FOL",
    "LOWUPS>>\n",
    '["Tövbe edenler için Kur\'an ne der?", ',
    '"25:68 ayetinin devamında ne anlatılır?"]',
    "<</FOLLOWUPS>>",
  ];

  let prose = "";
  for (const chunk of chunks) {
    prose += splitter.push(chunk);
  }
  prose += splitter.flush();

  assertEquals(
    prose,
    "Kur'an'da bu konu açıkça ele alınır [[25:68]]. Örnek olarak 1 < 2 ifadesi korunur.",
  );
  assertEquals(splitter.suggestions, [
    "Tövbe edenler için Kur'an ne der?",
    "25:68 ayetinin devamında ne anlatılır?",
  ]);
});

Deno.test("StreamingFollowUpSplitter handles prose with no follow-up block cleanly", () => {
  const splitter = new StreamingFollowUpSplitter();
  let prose = splitter.push("Normal bir cevap [[2:153]].\n");
  prose += splitter.flush();

  assertEquals(prose, "Normal bir cevap [[2:153]].\n");
  assertEquals(splitter.suggestions, []);
});
