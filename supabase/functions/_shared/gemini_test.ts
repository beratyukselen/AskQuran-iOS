import { formatPgVector, l2Normalize, parseGeminiSseStream } from "./gemini.ts";
import { chunkTextForStream, encodeSseEvent } from "./sse.ts";
import { buildSupabaseAuthHeaders } from "./supabase.ts";
import { assert, assertEquals } from "./test_assert.ts";

Deno.test("l2Normalize produces unit vector and formatPgVector formats cleanly", () => {
  const normalized = l2Normalize([3, 4]);
  assert(Math.abs(normalized[0] - 0.6) < 1e-6);
  assert(Math.abs(normalized[1] - 0.8) < 1e-6);
  assertEquals(formatPgVector(normalized), "[0.6000000,0.8000000]");
});

Deno.test("buildSupabaseAuthHeaders handles modern sb_secret_* and legacy JWT keys", () => {
  assertEquals(buildSupabaseAuthHeaders("sb_secret_abc123"), {
    apikey: "sb_secret_abc123",
  });
  assertEquals(buildSupabaseAuthHeaders("eyJhbGciOiJIUzI1NiJ9.payload.sig"), {
    apikey: "eyJhbGciOiJIUzI1NiJ9.payload.sig",
    Authorization: "Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig",
  });
});

Deno.test("parseGeminiSseStream decodes split multi-byte Turkish UTF-8 chunks and drops thought parts", async () => {
  const fullPayload = [
    `data: ${JSON.stringify({
      candidates: [
        {
          content: {
            parts: [
              { text: "internal reasoning should not leak", thought: true },
              { text: "Kur'an'da şükür ve sabır " },
            ],
          },
        },
      ],
    })}\n\n`,
    `data: ${JSON.stringify({
      candidates: [
        {
          content: {
            parts: [{ text: "vurgulanır [[2:153]]." }],
          },
          finishReason: "STOP",
        },
      ],
    })}\n\n`,
  ].join("");

  // Split intentionally inside multi-byte UTF-8 Turkish bytes (every 11 bytes).
  const rawBytes = new TextEncoder().encode(fullPayload);
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (let i = 0; i < rawBytes.length; i += 11) {
        controller.enqueue(rawBytes.slice(i, i + 11));
      }
      controller.close();
    },
  });

  const texts: string[] = [];
  let finishReason: string | undefined;
  for await (const chunk of parseGeminiSseStream(stream)) {
    if (chunk.text) texts.push(chunk.text);
    if (chunk.finishReason) finishReason = chunk.finishReason;
  }

  assertEquals(texts.join(""), "Kur'an'da şükür ve sabır vurgulanır [[2:153]].");
  assertEquals(finishReason, "STOP");
});

Deno.test("encodeSseEvent and chunkTextForStream preserve full message content", () => {
  const bytes = encodeSseEvent("citations", { references: ["17:32", "24:2"] });
  const text = new TextDecoder().decode(bytes);
  assertEquals(text, 'event: citations\ndata: {"references":["17:32","24:2"]}\n\n');

  const source = "Kur'an metnine göre sabır ve adalet birçok ayette vurgulanmaktadır [[2:153]] [[16:90]].";
  const chunks = chunkTextForStream(source, 30);
  assert(chunks.length >= 2);
  assertEquals(chunks.join(""), source);
});
