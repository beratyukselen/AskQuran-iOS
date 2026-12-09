import {
  extractValidCitations,
  StreamingCitationSanitizer,
} from "../_shared/canon.ts";
import {
  DEFAULT_GEMINI_MODEL,
  type GeminiRagClient,
  HttpGeminiRagClient,
} from "../_shared/gemini.ts";
import {
  buildCrisisResponse,
  detectCrisisIntent,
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

const DEFAULT_MATCH_COUNT = 14;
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
 * Handles `POST /functions/v1/ask` with:
 * 1. Sliding-window rate limiting & strict JSON validation
 * 2. Immediate self-harm/crisis guardrail (zero LLM calls)
 * 3. `gemini-embedding-001` 768-dim L2-normalized query embedding
 * 4. Semantic cache fast-path for standalone high-frequency questions
 * 5. Hybrid semantic + full-text RRF search across 6,236 verified verses
 * 6. Grounded streaming Gemini synthesis passed through `StreamingCitationSanitizer`
 */
export async function handleAskRequest(
  request: Request,
  deps: AskHandlerDependencies,
): Promise<Response> {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }

  if (request.method !== "POST") {
    return jsonResponse(
      { code: "METHOD_NOT_ALLOWED", message: "Only POST requests are supported." },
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

  const stream = new ReadableStream<Uint8Array>({
    async start(controller) {
      try {
        const queryEmbedding = await deps.gemini.embedQuery(
          askRequest.question,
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
            controller.enqueue(encodeSseEvent("done", { finishReason: "CACHE_HIT" }));
            controller.close();

            scheduleBackground(
              deps.store.incrementSemanticCacheHit(cacheHit.id),
              deps.waitUntil,
            );
            return;
          }
        }

        const retrievedVerses = await deps.store.hybridSearchVerses(
          askRequest.question,
          queryEmbedding,
          askRequest.language,
          DEFAULT_MATCH_COUNT,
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

        const sanitizer = new StreamingCitationSanitizer(allowedReferences);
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
            const safeDelta = sanitizer.push(chunk.text);
            if (safeDelta.length > 0) {
              fullSanitizedAnswer += safeDelta;
              controller.enqueue(encodeSseEvent("delta", { text: safeDelta }));
            }
          }
          if (chunk.finishReason) {
            finishReason = chunk.finishReason;
          }
        }

        const trailingDelta = sanitizer.flush();
        if (trailingDelta.length > 0) {
          fullSanitizedAnswer += trailingDelta;
          controller.enqueue(encodeSseEvent("delta", { text: trailingDelta }));
        }

        const verifiedCitations = sanitizer.citations;
        controller.enqueue(
          encodeSseEvent("citations", { references: verifiedCitations }),
        );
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
