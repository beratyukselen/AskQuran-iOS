import {
  collectContextVerseReferences,
  handleAskRequest,
} from "../ask/index.ts";
import { handleReportRequest } from "../report/index.ts";
import type { GeminiRagClient, GeminiStreamChunk } from "./gemini.ts";
import { SlidingWindowRateLimiter } from "./guardrails.ts";
import type {
  SemanticCacheInsert,
  SupabaseRagStore,
  SupabaseReportStore,
} from "./supabase.ts";
import { assert, assertEquals } from "./test_assert.ts";
import type { ReportRequest, RetrievedVerse, SemanticCacheHit } from "./types.ts";

interface ParsedSseEvent {
  event: string;
  data: Record<string, unknown>;
}

async function readSseEvents(response: Response): Promise<ParsedSseEvent[]> {
  const raw = await response.text();
  const blocks = raw.split("\n\n").map((b) => b.trim()).filter(Boolean);
  return blocks.map((block) => {
    let event = "message";
    let dataStr = "{}";
    for (const line of block.split("\n")) {
      if (line.startsWith("event:")) event = line.slice(6).trim();
      if (line.startsWith("data:")) dataStr = line.slice(5).trim();
    }
    return { event, data: JSON.parse(dataStr) as Record<string, unknown> };
  });
}

function makeMockVerse(reference: string, textTr: string): RetrievedVerse {
  const [surahId, verseNumber] = reference.split(":").map(Number);
  return {
    verse_id: surahId * 100 + verseNumber,
    surah_id: surahId,
    verse_number: verseNumber,
    reference,
    surah_name_tr: "Furkan",
    surah_name_en: "Al-Furqan",
    arabic_text: "وَلَا تَقْرَبُوا الزِّنَا",
    text_tr: textTr,
    text_en: "Mock verse text.",
    semantic_similarity: 0.89,
    rrf_score: 0.03,
  };
}

Deno.test("handleAskRequest intercepts crisis messages without calling Gemini or Supabase", async () => {
  let embedCalled = false;
  const gemini: GeminiRagClient = {
    model: "gemini-3.5-flash-lite",
    embedQuery() {
      embedCalled = true;
      return Promise.resolve([1]);
    },
    rewriteSearchQuery: (q) => Promise.resolve(q),
    async *streamAnswer(): AsyncGenerator<GeminiStreamChunk> {
      yield { text: "should never run" };
    },
  };
  const store: SupabaseRagStore = {
    matchSemanticCache: () => Promise.resolve(null),
    incrementSemanticCacheHit: () => Promise.resolve(),
    insertSemanticCacheEntry: () => Promise.resolve(),
    hybridSearchVerses: () => Promise.resolve([]),
    fetchVersesByReferences: () => Promise.resolve([]),
    pingDatabase: () => Promise.resolve(true),
  };

  const request = new Request("https://example.supabase.co/functions/v1/ask", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ question: "Yaşamak istemiyorum", language: "tr" }),
  });

  const response = await handleAskRequest(request, {
    gemini,
    store,
    rateLimiter: new SlidingWindowRateLimiter(10, 60_000),
  });

  assertEquals(response.status, 200);
  assert(!embedCalled);

  const events = await readSseEvents(response);
  assertEquals(events[0].event, "meta");
  assertEquals(events[0].data.crisisGuardrail, true);
  assert(String(events[1].data.text).includes("112"));
  assertEquals(events[2].data.references, []);
  assertEquals(events[3].data.finishReason, "CRISIS_GUARDRAIL");
});

Deno.test("handleAskRequest streams cache-miss answer, strips hallucinations & <<FOLLOWUPS>>, and caches result", async () => {
  const insertedCache: SemanticCacheInsert[] = [];
  const backgroundTasks: Promise<unknown>[] = [];

  const gemini: GeminiRagClient = {
    model: "gemini-3.5-flash-lite",
    embedQuery: () => Promise.resolve([0.6, 0.8]),
    rewriteSearchQuery: (q) => Promise.resolve(q),
    async *streamAnswer(): AsyncGenerator<GeminiStreamChunk> {
      yield { text: "Zinaya yaklaşmak açıkça yasaklanmıştır [[" };
      yield { text: "17:32]]. Uydurma referans [[1:99]] filtrelenir.\n\n<<FOLLOW" };
      yield {
        text: 'UPS>>["Zina sonrası tövbe Kur\'an\'da nasıl geçer?", "İffetle ilgili diğer ayetler nelerdir?"]<</FOLLOWUPS>>',
      };
      yield { finishReason: "STOP" };
    },
  };

  const store: SupabaseRagStore = {
    matchSemanticCache: () => Promise.resolve(null),
    incrementSemanticCacheHit: () => Promise.resolve(),
    insertSemanticCacheEntry: (entry) => {
      insertedCache.push(entry);
      return Promise.resolve();
    },
    hybridSearchVerses: () =>
      Promise.resolve([makeMockVerse("17:32", "Zinaya yaklaşmayın.")]),
    fetchVersesByReferences: () => Promise.resolve([]),
    pingDatabase: () => Promise.resolve(true),
  };

  const request = new Request("https://example.supabase.co/functions/v1/ask", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ question: "Zina gerçekten günah mı?", language: "tr" }),
  });

  const response = await handleAskRequest(request, {
    gemini,
    store,
    rateLimiter: new SlidingWindowRateLimiter(10, 60_000),
    waitUntil: (promise) => backgroundTasks.push(promise),
  });

  const events = await readSseEvents(response);
  await Promise.all(backgroundTasks);

  const combinedText = events
    .filter((e) => e.event === "delta")
    .map((e) => String(e.data.text))
    .join("");

  assertEquals(events[0].data.cached, false);
  assert(!combinedText.includes("[[1:99]]"));
  assert(!combinedText.includes("<<FOLLOWUPS>>"));
  assert(combinedText.includes("[[17:32]]"));

  const citationsEvent = events.find((e) => e.event === "citations");
  assertEquals(citationsEvent?.data.references, ["17:32"]);

  const followUpsEvent = events.find((e) => e.event === "followups");
  assertEquals(followUpsEvent?.data.suggestions, [
    "Zina sonrası tövbe Kur'an'da nasıl geçer?",
    "İffetle ilgili diğer ayetler nelerdir?",
  ]);

  assertEquals(insertedCache.length, 1);
  assertEquals(insertedCache[0].citedReferences, ["17:32"]);
  assertEquals(insertedCache[0].followUpSuggestions.length, 2);
});

Deno.test("handleAskRequest rewrites follow-up query and carries over previous citations + explicit context", async () => {
  let embeddedQuery = "";
  let fetchedRefs: string[] = [];

  const gemini: GeminiRagClient = {
    model: "gemini-3.5-flash-lite",
    rewriteSearchQuery: () => Promise.resolve("Zina sonrası tövbe ve bağışlanma Kur'an ayetleri"),
    embedQuery: (q) => {
      embeddedQuery = q;
      return Promise.resolve([0.6, 0.8]);
    },
    async *streamAnswer(): AsyncGenerator<GeminiStreamChunk> {
      yield {
        text: "Önceki sorunuzla bağlantılı olarak Furkan 68'in hemen devamında tövbe edenlerin bağışlanacağı belirtilir [[25:68]] [[25:70]].",
      };
      yield { finishReason: "STOP" };
    },
  };

  const store: SupabaseRagStore = {
    matchSemanticCache: () => Promise.resolve(null),
    incrementSemanticCacheHit: () => Promise.resolve(),
    insertSemanticCacheEntry: () => Promise.resolve(),
    hybridSearchVerses: () =>
      Promise.resolve([makeMockVerse("25:70", "Ancak tövbe edip inananlar hariç...")]),
    fetchVersesByReferences: (refs) => {
      fetchedRefs = [...refs];
      return Promise.resolve([
        makeMockVerse("25:68", "Zina etmezler..."),
        makeMockVerse("25:70", "Ancak tövbe edip inananlar hariç..."),
      ]);
    },
    pingDatabase: () => Promise.resolve(true),
  };

  const request = new Request("https://example.supabase.co/functions/v1/ask", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      question: "Peki 25:68'in devamında tövbe ederse affedilir mi?",
      language: "tr",
      history: [
        { role: "user", content: "Zina gerçekten günah mı?" },
        { role: "assistant", content: "Kur'an'da zina yasaktır [[17:32]] [[25:68]]." },
      ],
    }),
  });

  const response = await handleAskRequest(request, {
    gemini,
    store,
    rateLimiter: new SlidingWindowRateLimiter(10, 60_000),
  });

  const events = await readSseEvents(response);
  assertEquals(embeddedQuery, "Zina sonrası tövbe ve bağışlanma Kur'an ayetleri");
  assert(fetchedRefs.includes("25:68"));
  assert(fetchedRefs.includes("25:70"));
  assert(fetchedRefs.includes("17:32"));

  const citationsEvent = events.find((e) => e.event === "citations");
  assertEquals(citationsEvent?.data.references, ["25:68", "25:70"]);
});

Deno.test("handleAskRequest serves semantic cache hit including cached follow-ups", async () => {
  let streamCalled = false;
  let incrementedId = "";
  const backgroundTasks: Promise<unknown>[] = [];

  const cachedHit: SemanticCacheHit = {
    id: "cache-uuid-1",
    question_text: "Zina günah mı?",
    answer_markdown: "Kur'an metninde zinaya yaklaşmama emri yer alır [[17:32]].",
    cited_references: ["17:32"],
    follow_up_suggestions: ["Zina sonrası tövbe nasıl anlatılır?"],
    model_name: "gemini-3.5-flash-lite",
    similarity: 0.97,
  };

  const gemini: GeminiRagClient = {
    model: "gemini-3.5-flash-lite",
    embedQuery: () => Promise.resolve([0.6, 0.8]),
    rewriteSearchQuery: (q) => Promise.resolve(q),
    async *streamAnswer(): AsyncGenerator<GeminiStreamChunk> {
      streamCalled = true;
      yield { text: "unused" };
    },
  };

  const store: SupabaseRagStore = {
    matchSemanticCache: () => Promise.resolve(cachedHit),
    incrementSemanticCacheHit: (id) => {
      incrementedId = id;
      return Promise.resolve();
    },
    insertSemanticCacheEntry: () => Promise.resolve(),
    hybridSearchVerses: () => Promise.resolve([]),
    fetchVersesByReferences: () => Promise.resolve([]),
    pingDatabase: () => Promise.resolve(true),
  };

  const request = new Request("https://example.supabase.co/functions/v1/ask", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ question: "Zina günah mıdır?", language: "tr" }),
  });

  const response = await handleAskRequest(request, {
    gemini,
    store,
    rateLimiter: new SlidingWindowRateLimiter(10, 60_000),
    waitUntil: (promise) => backgroundTasks.push(promise),
  });

  const events = await readSseEvents(response);
  await Promise.all(backgroundTasks);

  assert(!streamCalled);
  assertEquals(events[0].data.cached, true);
  assertEquals(events.find((e) => e.event === "citations")?.data.references, ["17:32"]);
  assertEquals(events.find((e) => e.event === "followups")?.data.suggestions, [
    "Zina sonrası tövbe nasıl anlatılır?",
  ]);
  assertEquals(events.find((e) => e.event === "done")?.data.finishReason, "CACHE_HIT");
  assertEquals(incrementedId, "cache-uuid-1");
});

Deno.test("collectContextVerseReferences prioritizes explicit references and carries recent history", () => {
  const refs = collectContextVerseReferences("25:68 ayetini açar mısın?", [
    { role: "user", content: "Zina günah mı?" },
    { role: "assistant", content: "İlgili ayetler [[17:32]] ve [[24:2]]." },
  ]);
  assertEquals(refs, ["25:67", "25:68", "25:69", "25:70", "17:32", "24:2"]);
});

Deno.test("handleReportRequest validates and persists user flags cleanly", async () => {
  const savedReports: ReportRequest[] = [];
  const store: SupabaseReportStore = {
    insertResponseReport: (report) => {
      savedReports.push(report);
      return Promise.resolve();
    },
  };

  const request = new Request("https://example.supabase.co/functions/v1/report", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      language: "en",
      question: "What does the Quran say about patience?",
      answer: "The Quran repeatedly emphasizes patience [[2:153]].",
      citedReferences: ["2:153", "999:99"],
      reason: "inaccurate_citation",
      details: "Test flag",
    }),
  });

  const response = await handleReportRequest(request, {
    store,
    rateLimiter: new SlidingWindowRateLimiter(10, 60_000),
  });

  assertEquals(response.status, 201);
  assertEquals(savedReports.length, 1);
  assertEquals(savedReports[0].citedReferences, ["2:153"]);
});

Deno.test("handleAskRequest serves GET health keep-alive check and casual greetings cleanly", async () => {
  const gemini: GeminiRagClient = {
    model: "gemini-3.5-flash-lite",
    embedQuery: () => Promise.reject(new Error("should not call Gemini")),
    rewriteSearchQuery: (q) => Promise.resolve(q),
    async *streamAnswer(): AsyncGenerator<GeminiStreamChunk> {
      yield { text: "unused" };
    },
  };

  let dbAlive = true;
  const store: SupabaseRagStore = {
    matchSemanticCache: () => Promise.resolve(null),
    incrementSemanticCacheHit: () => Promise.resolve(),
    insertSemanticCacheEntry: () => Promise.resolve(),
    hybridSearchVerses: () => Promise.resolve([]),
    fetchVersesByReferences: () => Promise.resolve([]),
    pingDatabase: () => Promise.resolve(dbAlive),
  };

  const deps = {
    gemini,
    store,
    rateLimiter: new SlidingWindowRateLimiter(10, 60_000),
  };

  const healthOk = await handleAskRequest(
    new Request("https://example.supabase.co/functions/v1/ask", { method: "GET" }),
    deps,
  );
  assertEquals(healthOk.status, 200);

  dbAlive = false;
  const healthDegraded = await handleAskRequest(
    new Request("https://example.supabase.co/functions/v1/ask", { method: "GET" }),
    deps,
  );
  assertEquals(healthDegraded.status, 503);

  const greetingRes = await handleAskRequest(
    new Request("https://example.supabase.co/functions/v1/ask", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ question: "naber", language: "tr" }),
    }),
    deps,
  );
  assertEquals(greetingRes.status, 200);
  const events = await readSseEvents(greetingRes);
  assertEquals(events[0].data.model, "conversational-greeting");
  assertEquals(events.find((e) => e.event === "citations")?.data.references, []);
  assertEquals((events.find((e) => e.event === "followups")?.data.suggestions as string[]).length, 3);
  assertEquals(events.find((e) => e.event === "done")?.data.finishReason, "GREETING");
});
