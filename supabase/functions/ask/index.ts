import {
  expandSurroundingReferences,
  extractLooseVerseReferences,
  extractValidCitations,
  StreamingCitationSanitizer,
} from "../_shared/canon.ts";
import { StreamingFollowUpSplitter } from "../_shared/followups.ts";
import {
  DEFAULT_GEMINI_MODEL,
  type GeminiRagClient,
  HttpGeminiRagClient,
} from "../_shared/gemini.ts";
import {
  buildCrisisResponse,
  buildGreetingResponse,
  detectCrisisIntent,
  detectStandaloneGreeting,
  resolveClientKey,
  SlidingWindowRateLimiter,
  validateAskRequest,
  ValidationError,
} from "../_shared/guardrails.ts";
import {
  buildGroundedUserPrompt,
  buildSystemInstruction,
  PROMPT_VERSION,
} from "../_shared/prompts.ts";
import {
  chunkTextForStream,
  CORS_HEADERS,
  encodeSseEvent,
  jsonResponse,
  SSE_HEADERS,
} from "../_shared/sse.ts";
import { HttpSupabaseStore, type SupabaseRagStore } from "../_shared/supabase.ts";
import type { ConversationMessage, RetrievedVerse } from "../_shared/types.ts";

const DEFAULT_MATCH_COUNT = 14;
const MAX_TOTAL_CONTEXT_VERSES = 18;
const MAX_CARRIED_HISTORY_CITATIONS = 6;
const SEMANTIC_CACHE_THRESHOLD = 0.95;
const MIN_CACHEABLE_ANSWER_LENGTH = 40;

export interface AskHandlerDependencies {
  gemini: GeminiRagClient;
  store: SupabaseRagStore;
  rateLimiter: SlidingWindowRateLimiter;
  waitUntil?: (promise: Promise<unknown>) => void;
}

const defaultRateLimiter = new SlidingWindowRateLimiter(20, 60_000);

function scheduleBackground(
  promise: Promise<unknown>,
  waitUntil?: (promise: Promise<unknown>) => void,
): void {
  const safePromise = promise.catch((error) => {
    console.error("[ask] background task failed:", error);
  });

  if (waitUntil) {
    waitUntil(safePromise);
    return;
  }

  const runtime = (globalThis as { EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void } })
    .EdgeRuntime;
  if (runtime?.waitUntil) {
    runtime.waitUntil(safePromise);
  }
}

/**
 * Collects verse references that should be carried directly into context:
 * 1. Explicit verse references mentioned in the user's question (expanded `-1/+2` ayahs for continuation questions).
 * 2. Recent `[[surah:ayah]]` references from the latest assistant turns so follow-ups can discuss them directly.
 */
export function collectContextVerseReferences(
  question: string,
  history: readonly ConversationMessage[],
): string[] {
  const explicitInQuestion = extractLooseVerseReferences(question);
  const expandedExplicit = expandSurroundingReferences(explicitInQuestion, 1, 2);

  const recentAssistantCitations: string[] = [];
  const seenRecent = new Set<string>();
  const recentAssistants = history
    .filter((turn) => turn.role === "assistant")
    .slice(-2)
    .reverse();

  for (const turn of recentAssistants) {
    for (const ref of extractValidCitations(turn.content)) {
      if (!seenRecent.has(ref)) {
        seenRecent.add(ref);
        recentAssistantCitations.push(ref);
        if (recentAssistantCitations.length >= MAX_CARRIED_HISTORY_CITATIONS) {
          break;
        }
      }
    }
    if (recentAssistantCitations.length >= MAX_CARRIED_HISTORY_CITATIONS) {
      break;
    }
  }

  const merged: string[] = [];
  const seen = new Set<string>();
  for (const ref of [...expandedExplicit, ...recentAssistantCitations]) {
    if (!seen.has(ref)) {
      seen.add(ref);
      merged.push(ref);
    }
  }
  return merged;
}

/** Merges explicit/carried-over verses with hybrid search results while deduplicating & capping size. */
export function mergeRetrievedVerses(
  explicitAndCarryover: readonly RetrievedVerse[],
  hybridMatches: readonly RetrievedVerse[],
  explicitReferences: ReadonlySet<string>,
): RetrievedVerse[] {
  const result: RetrievedVerse[] = [];
  const seen = new Set<string>();

  // 1. Verses explicitly requested by the user always get top priority.
  for (const verse of explicitAndCarryover) {
    if (explicitReferences.has(verse.reference) && !seen.has(verse.reference)) {
      seen.add(verse.reference);
      result.push(verse);
    }
  }

  // 2. Fresh hybrid semantic + full-text RRF matches for the (rewritten) search query.
  for (const verse of hybridMatches) {
    if (result.length >= MAX_TOTAL_CONTEXT_VERSES) break;
    if (!seen.has(verse.reference)) {
      seen.add(verse.reference);
      result.push(verse);
    }
  }

  // 3. Remaining carried-over verses from recent assistant turns for seamless follow-up continuity.
  for (const verse of explicitAndCarryover) {
    if (result.length >= MAX_TOTAL_CONTEXT_VERSES) break;
    if (!seen.has(verse.reference)) {
      seen.add(verse.reference);
      result.push(verse);
    }
  }

  return result;
}

/**
 * Handles `POST /functions/v1/ask` (Conversational RAG v2):
 * 1. Sliding-window rate limiting & strict JSON validation
 * 2. Immediate self-harm/crisis guardrail (zero LLM calls)
 * 3. Conversational query rewriting when `history` is present
 * 4. `gemini-embedding-001` 768-dim L2-normalized query embedding
 * 5. Semantic cache fast-path for standalone high-frequency questions
 * 6. Parallel hybrid RRF search + explicit/history citation carryover
 * 7. Grounded conversational Gemini stream -> `StreamingFollowUpSplitter` -> `StreamingCitationSanitizer`
 */
export async function handleAskRequest(
  request: Request,
  deps: AskHandlerDependencies,
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  // Lightweight zero-LLM health & keep-alive probe (`GET /functions/v1/ask`) touching PostgreSQL.
  if (request.method === "GET") {
    try {
      const dbReady = await deps.store.pingDatabase();
      if (!dbReady) {
        return jsonResponse(
          { status: "degraded", service: "askquran-bff", database: "unavailable" },
          503,
        );
      }
      return jsonResponse(
        {
          status: "ok",
          service: "askquran-bff",
          promptVersion: PROMPT_VERSION,
          database: "ready",
        },
        200,
      );
    } catch {
      return jsonResponse(
        { status: "degraded", service: "askquran-bff", database: "error" },
        503,
      );
    }
  }

  if (request.method !== "POST") {
    return jsonResponse(
      { code: "METHOD_NOT_ALLOWED", message: "Only GET and POST requests are supported." },
      405,
    );
  }

  const clientKey = resolveClientKey(request);
  const rateCheck = deps.rateLimiter.check(clientKey);
  if (!rateCheck.allowed) {
    return jsonResponse(
      {
        code: "RATE_LIMITED",
        message: "Too many requests. Please wait a moment and try again.",
      },
      429,
      { "Retry-After": String(rateCheck.retryAfterSeconds) },
    );
  }

  let parsedBody: unknown;
  try {
    parsedBody = await request.json();
  } catch {
    return jsonResponse(
      { code: "INVALID_JSON", message: "Request body must be valid JSON." },
      400,
    );
  }

  let askRequest;
  try {
    askRequest = validateAskRequest(parsedBody);
  } catch (error) {
    if (error instanceof ValidationError) {
      return jsonResponse({ code: error.code, message: error.message }, 400);
    }
    throw error;
  }

  // Immediate safety guardrail before invoking any remote AI or retrieval service.
  if (detectCrisisIntent(askRequest.question)) {
    const crisisText = buildCrisisResponse(askRequest.language);
    const stream = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(
          encodeSseEvent("meta", {
            cached: false,
            model: "safety-guardrail",
            promptVersion: PROMPT_VERSION,
            retrievedCount: 0,
            crisisGuardrail: true,
          }),
        );
        controller.enqueue(encodeSseEvent("delta", { text: crisisText }));
        controller.enqueue(encodeSseEvent("citations", { references: [] }));
        controller.enqueue(encodeSseEvent("done", { finishReason: "CRISIS_GUARDRAIL" }));
        controller.close();
      },
    });

    return new Response(stream, { status: 200, headers: SSE_HEADERS });
  }

  // Warm fast-path for standalone casual greetings (e.g., "naber", "selam", "hi") without forcing unrelated verses.
  if (askRequest.history.length === 0 && detectStandaloneGreeting(askRequest.question)) {
    const greeting = buildGreetingResponse(askRequest.language);
    const stream = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(
          encodeSseEvent("meta", {
            cached: false,
            model: "conversational-greeting",
            promptVersion: PROMPT_VERSION,
            retrievedCount: 0,
          }),
        );
        controller.enqueue(encodeSseEvent("delta", { text: greeting.text }));
        controller.enqueue(encodeSseEvent("citations", { references: [] }));
        controller.enqueue(encodeSseEvent("followups", { suggestions: greeting.suggestions }));
        controller.enqueue(encodeSseEvent("done", { finishReason: "GREETING" }));
        controller.close();
      },
    });

    return new Response(stream, { status: 200, headers: SSE_HEADERS });
  }

  const stream = new ReadableStream<Uint8Array>({
    async start(controller) {
      try {
        // Reformulate context-dependent follow-up queries using recent conversation history.
        const searchQuery =
          askRequest.history.length > 0
            ? await deps.gemini.rewriteSearchQuery(
              askRequest.question,
              askRequest.history,
              askRequest.language,
              request.signal,
            )
            : askRequest.question;

        const queryEmbedding = await deps.gemini.embedQuery(
          searchQuery,
          request.signal,
        );

        // Fast-path semantic cache applies only to standalone (single-turn) questions.
        if (askRequest.history.length === 0) {
          const cacheHit = await deps.store
            .matchSemanticCache(
              queryEmbedding,
              askRequest.language,
              PROMPT_VERSION,
              SEMANTIC_CACHE_THRESHOLD,
            )
            .catch((error) => {
              console.error("[ask] semantic cache lookup failed:", error);
              return null;
            });

          if (cacheHit) {
            const validCachedCitations = extractValidCitations(cacheHit.answer_markdown);
            const cachedFollowUps = (cacheHit.follow_up_suggestions ?? []).filter(
              (item) => typeof item === "string" && item.trim().length > 0,
            );

            controller.enqueue(
              encodeSseEvent("meta", {
                cached: true,
                model: cacheHit.model_name,
                promptVersion: PROMPT_VERSION,
                retrievedCount: validCachedCitations.length,
              }),
            );

            for (const chunk of chunkTextForStream(cacheHit.answer_markdown)) {
              controller.enqueue(encodeSseEvent("delta", { text: chunk }));
            }

            controller.enqueue(
              encodeSseEvent("citations", { references: validCachedCitations }),
            );
            if (cachedFollowUps.length > 0) {
              controller.enqueue(
                encodeSseEvent("followups", { suggestions: cachedFollowUps }),
              );
            }
            controller.enqueue(encodeSseEvent("done", { finishReason: "CACHE_HIT" }));
            controller.close();

            scheduleBackground(
              deps.store.incrementSemanticCacheHit(cacheHit.id),
              deps.waitUntil,
            );
            return;
          }
        }

        const explicitInQuestion = expandSurroundingReferences(
          extractLooseVerseReferences(askRequest.question),
          1,
          2,
        );
        const carryoverReferences = collectContextVerseReferences(
          askRequest.question,
          askRequest.history,
        );

        // Run hybrid search and carried-over/explicit verse lookup in parallel for minimal latency.
        const [hybridMatches, carriedOverVerses] = await Promise.all([
          deps.store.hybridSearchVerses(
            searchQuery,
            queryEmbedding,
            askRequest.language,
            DEFAULT_MATCH_COUNT,
          ),
          carryoverReferences.length > 0
            ? deps.store.fetchVersesByReferences(carryoverReferences).catch((error) => {
              console.error("[ask] carryover verse lookup failed:", error);
              return [] as RetrievedVerse[];
            })
            : Promise.resolve([] as RetrievedVerse[]),
        ]);

        const retrievedVerses = mergeRetrievedVerses(
          carriedOverVerses,
          hybridMatches,
          new Set(explicitInQuestion),
        );

        const allowedReferences = new Set(retrievedVerses.map((v) => v.reference));
        const systemInstruction = buildSystemInstruction(askRequest.language);
        const groundedUserPrompt = buildGroundedUserPrompt(
          askRequest.question,
          retrievedVerses,
          askRequest.language,
        );

        controller.enqueue(
          encodeSseEvent("meta", {
            cached: false,
            model: deps.gemini.model,
            promptVersion: PROMPT_VERSION,
            retrievedCount: retrievedVerses.length,
          }),
        );

        const followUpSplitter = new StreamingFollowUpSplitter();
        const citationSanitizer = new StreamingCitationSanitizer(allowedReferences);
        let fullSanitizedAnswer = "";
        let finishReason = "STOP";

        for await (const chunk of deps.gemini.streamAnswer({
          model: deps.gemini.model,
          systemInstruction,
          history: askRequest.history,
          groundedUserPrompt,
          signal: request.signal,
        })) {
          if (chunk.text) {
            const proseChunk = followUpSplitter.push(chunk.text);
            if (proseChunk.length > 0) {
              const safeDelta = citationSanitizer.push(proseChunk);
              if (safeDelta.length > 0) {
                fullSanitizedAnswer += safeDelta;
                controller.enqueue(encodeSseEvent("delta", { text: safeDelta }));
              }
            }
          }
          if (chunk.finishReason) {
            finishReason = chunk.finishReason;
          }
        }

        const trailingProse = followUpSplitter.flush();
        if (trailingProse.length > 0) {
          const safeChunk = citationSanitizer.push(trailingProse);
          if (safeChunk.length > 0) {
            fullSanitizedAnswer += safeChunk;
            controller.enqueue(encodeSseEvent("delta", { text: safeChunk }));
          }
        }

        const trailingSanitized = citationSanitizer.flush();
        if (trailingSanitized.length > 0) {
          fullSanitizedAnswer += trailingSanitized;
          controller.enqueue(encodeSseEvent("delta", { text: trailingSanitized }));
        }

        const verifiedCitations = citationSanitizer.citations;
        const followUpSuggestions = followUpSplitter.suggestions;

        controller.enqueue(
          encodeSseEvent("citations", { references: verifiedCitations }),
        );
        if (followUpSuggestions.length > 0) {
          controller.enqueue(
            encodeSseEvent("followups", { suggestions: followUpSuggestions }),
          );
        }
        controller.enqueue(encodeSseEvent("done", { finishReason }));
        controller.close();

        // Populate semantic cache only for clean, cited, standalone answers.
        if (
          askRequest.history.length === 0 &&
          finishReason === "STOP" &&
          fullSanitizedAnswer.trim().length >= MIN_CACHEABLE_ANSWER_LENGTH &&
          verifiedCitations.length > 0
        ) {
          scheduleBackground(
            deps.store.insertSemanticCacheEntry({
              language: askRequest.language,
              questionText: askRequest.question,
              queryEmbedding,
              answerMarkdown: fullSanitizedAnswer.trim(),
              citedReferences: verifiedCitations,
              followUpSuggestions,
              modelName: deps.gemini.model,
              promptVersion: PROMPT_VERSION,
            }),
            deps.waitUntil,
          );
        }
      } catch (error) {
        console.error("[ask] pipeline error:", error);
        const message =
          askRequest.language === "en"
            ? "Unable to complete your request right now. Please try again shortly."
            : "İsteğiniz şu anda tamamlanamadı. Lütfen kısa bir süre sonra tekrar deneyin.";
        controller.enqueue(
          encodeSseEvent("error", {
            code: "UPSTREAM_ERROR",
            message,
          }),
        );
        controller.close();
      }
    },
  });

  return new Response(stream, { status: 200, headers: SSE_HEADERS });
}

function buildLiveDependencies(): AskHandlerDependencies {
  const geminiApiKey = Deno.env.get("GEMINI_API_KEY");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseSecret =
    Deno.env.get("SUPABASE_SECRET_KEY") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const geminiModel = Deno.env.get("GEMINI_MODEL")?.trim() || DEFAULT_GEMINI_MODEL;

  if (!geminiApiKey || !supabaseUrl || !supabaseSecret) {
    throw new Error(
      "Missing required server secrets (GEMINI_API_KEY, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY).",
    );
  }

  return {
    gemini: new HttpGeminiRagClient(geminiApiKey, geminiModel),
    store: new HttpSupabaseStore(supabaseUrl, supabaseSecret),
    rateLimiter: defaultRateLimiter,
  };
}

if (import.meta.main) {
  Deno.serve(async (request: Request) => {
    try {
      const deps = buildLiveDependencies();
      return await handleAskRequest(request, deps);
    } catch (error) {
      console.error("[ask] server configuration error:", error);
      return jsonResponse(
        {
          code: "SERVER_MISCONFIGURED",
          message: "Service is temporarily unavailable.",
        },
        503,
      );
    }
  });
}
