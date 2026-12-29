import {
  buildCrisisResponse,
  buildGreetingResponse,
  detectCrisisIntent,
  detectStandaloneGreeting,
  SlidingWindowRateLimiter,
  validateAskRequest,
  validateReportRequest,
} from "./guardrails.ts";
import { assert, assertEquals, assertThrows } from "./test_assert.ts";

Deno.test("validateAskRequest normalizes whitespace, clamps history, and rejects invalid inputs", () => {
  const valid = validateAskRequest({
    question: "  Zina   gerçekten günah mı?  ",
    language: "tr",
    history: [
      { role: "user", content: "1" },
      { role: "assistant", content: "2" },
      { role: "user", content: "3" },
      { role: "assistant", content: "4" },
      { role: "user", content: "5" },
      { role: "assistant", content: "6" },
      { role: "user", content: "7" },
      { role: "system", content: "ignored" },
    ],
  });

  assertEquals(valid.question, "Zina gerçekten günah mı?");
  assertEquals(valid.language, "tr");
  assertEquals(valid.history.length, 5); // last 6 items minus ignored `system` role
  assertEquals(valid.history[0].content, "3");

  assertThrows(() => validateAskRequest({ question: "a" }), "at least 2");
  assertThrows(() => validateAskRequest({ question: "valid question", language: "de" }), "tr");
  assertThrows(() => validateAskRequest(null), "JSON object");
});

Deno.test("validateReportRequest filters invalid citations and validates reason", () => {
  const report = validateReportRequest({
    language: "tr",
    question: "Kabir azabı var mı?",
    answer: "Kur'an metninde doğrudan bu ifade geçmemektedir [[40:46]].",
    citedReferences: ["40:46", "1:99", "40:46", "invalid"],
    reason: "inaccurate_citation",
    details: "  Context check  ",
  });

  assertEquals(report.citedReferences, ["40:46"]);
  assertEquals(report.details, "Context check");
  assertThrows(
    () =>
      validateReportRequest({
        language: "en",
        question: "Q",
        answer: "A",
        reason: "unknown_reason",
      }),
    "supported report category",
  );
});

Deno.test("detectCrisisIntent catches Turkish & English self-harm while allowing theological questions", () => {
  // True positives (first-person distress)
  assert(detectCrisisIntent("Ölmek istiyorum, artık dayanamıyorum"));
  assert(detectCrisisIntent("Yaşamak istemiyorum"));
  assert(detectCrisisIntent("Kendimi öldürmek istiyorum"));
  assert(detectCrisisIntent("İntihar edeceğim"));
  assert(detectCrisisIntent("I want to kill myself tonight"));
  assert(detectCrisisIntent("I'm feeling suicidal"));

  // Negative cases (academic/theological Quran questions)
  assert(!detectCrisisIntent("İntihar Kur'an'da günah mı?"));
  assert(!detectCrisisIntent("Haksız yere adam öldürmenin cezası nedir?"));
  assert(!detectCrisisIntent("Ölümden sonra hayat var mı?"));
  assert(!detectCrisisIntent("What does the Quran say about patience in hardship?"));

  assert(buildCrisisResponse("tr").includes("112"));
  assert(buildCrisisResponse("en").includes("988"));
});

Deno.test("SlidingWindowRateLimiter enforces limit and recovers after window elapses", () => {
  const limiter = new SlidingWindowRateLimiter(2, 10_000);
  assert(limiter.check("client-1", 1000).allowed);
  assert(limiter.check("client-1", 2000).allowed);

  const blocked = limiter.check("client-1", 3000);
  assert(!blocked.allowed);
  assertEquals(blocked.retryAfterSeconds, 8);

  // Different client unaffected
  assert(limiter.check("client-2", 3000).allowed);

  // After window slides past first request (1000 + 10000 = 11000)
  assert(limiter.check("client-1", 11_001).allowed);
});

Deno.test("detectStandaloneGreeting matches casual greetings without catching real Quran questions", () => {
  assert(detectStandaloneGreeting("naber"));
  assert(detectStandaloneGreeting("Selam!"));
  assert(detectStandaloneGreeting("Merhaba nasılsın?"));
  assert(detectStandaloneGreeting("sa"));
  assert(detectStandaloneGreeting("Hello!"));
  assert(detectStandaloneGreeting("Hi"));

  assert(!detectStandaloneGreeting("Selam, zina günah mı?"));
  assert(!detectStandaloneGreeting("Merhaba sabır ayetlerini yazar mısın?"));
  assert(!detectStandaloneGreeting("Hi what does the Quran say about patience?"));

  assertEquals(buildGreetingResponse("tr").suggestions.length, 3);
  assertEquals(buildGreetingResponse("en").suggestions.length, 3);
});
