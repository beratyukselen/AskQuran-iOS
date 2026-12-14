import { buildQueryRewritePrompt } from "./prompts.ts";
import type { ConversationMessage, SupportedLanguage } from "./types.ts";

export const GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta";
export const EMBEDDING_MODEL = "gemini-embedding-001";
export const EMBEDDING_DIMENSIONS = 768;
export const DEFAULT_GEMINI_MODEL = "gemini-3.5-flash-lite";

export interface GeminiStreamChunk {
  text?: string;
  finishReason?: string;
}

export interface StreamAnswerParams {
  model: string;
  systemInstruction: string;
  history: readonly ConversationMessage[];
  groundedUserPrompt: string;
  signal?: AbortSignal;
}

export interface GeminiRagClient {
  readonly model: string;
  embedQuery(query: string, signal?: AbortSignal): Promise<number[]>;
  rewriteSearchQuery(
    question: string,
    history: readonly ConversationMessage[],
    language: SupportedLanguage,
    signal?: AbortSignal,
  ): Promise<string>;
  streamAnswer(params: StreamAnswerParams): AsyncGenerator<GeminiStreamChunk>;
}

/** L2-normalizes a Matryoshka-truncated embedding vector to unit length. */
export function l2Normalize(vector: readonly number[]): number[] {
  let sumSquares = 0;
  for (const value of vector) {
    sumSquares += value * value;
  }
  const norm = Math.sqrt(sumSquares);
  if (!Number.isFinite(norm) || norm <= 0) {
    throw new Error("Encountered zero-norm embedding vector.");
  }
  return vector.map((value) => value / norm);
}

/** Formats a numeric vector into a PostgreSQL `pgvector` text literal `[0.1234567,...]`. */
export function formatPgVector(vector: readonly number[]): string {
  return "[" + vector.map((value) => value.toFixed(7)).join(",") + "]";
}

interface GeminiSsePayload {
  candidates?: Array<{
    content?: {
      parts?: Array<{
        text?: string;
        thought?: boolean;
      }>;
    };
    finishReason?: string;
  }>;
}

/**
 * Parses a Gemini `streamGenerateContent?alt=sse` HTTP response body into
 * typed text/finishReason chunks while safely handling split UTF-8 byte boundaries
 * and filtering out internal model `thought` parts.
 */
export async function* parseGeminiSseStream(
  body: ReadableStream<Uint8Array>,
): AsyncGenerator<GeminiStreamChunk> {
  const reader = body.getReader();
  const decoder = new TextDecoder("utf-8");
  let buffer = "";
  let dataLines: string[] = [];

  const flushEvent = (): GeminiStreamChunk[] => {
    if (dataLines.length === 0) {
      return [];
    }
    const rawData = dataLines.join("\n").trim();
    dataLines = [];

    if (!rawData || rawData === "[DONE]") {
      return [];
    }

    let parsed: GeminiSsePayload;
    try {
      parsed = JSON.parse(rawData) as GeminiSsePayload;
    } catch {
      return [];
    }

    const candidate = parsed.candidates?.[0];
    if (!candidate) {
      return [];
    }

    const results: GeminiStreamChunk[] = [];
    const parts = candidate.content?.parts ?? [];
    for (const part of parts) {
      if (part.thought === true) {
        continue;
      }
      if (typeof part.text === "string" && part.text.length > 0) {
        results.push({ text: part.text });
      }
    }

    if (typeof candidate.finishReason === "string" && candidate.finishReason.length > 0) {
      results.push({ finishReason: candidate.finishReason });
    }

    return results;
  };

  try {
    while (true) {
      const { value, done } = await reader.read();
      if (done) {
        buffer += decoder.decode();
      } else {
        buffer += decoder.decode(value, { stream: true });
      }

      let newlineIndex = buffer.indexOf("\n");
      while (newlineIndex !== -1) {
        const line = buffer.slice(0, newlineIndex).replace(/\r$/, "");
        buffer = buffer.slice(newlineIndex + 1);

        if (line === "") {
          for (const chunk of flushEvent()) {
            yield chunk;
          }
        } else if (line.startsWith("data:")) {
          dataLines.push(line.slice(5).trimStart());
        }

        newlineIndex = buffer.indexOf("\n");
      }

      if (done) {
        const trailing = buffer.replace(/\r$/, "");
        if (trailing.startsWith("data:")) {
          dataLines.push(trailing.slice(5).trimStart());
        }
        for (const chunk of flushEvent()) {
          yield chunk;
        }
        break;
      }
    }
  } finally {
    reader.releaseLock();
  }
}

export class HttpGeminiRagClient implements GeminiRagClient {
  readonly model: string;
  private readonly apiKey: string;
  private readonly fetchImpl: typeof fetch;

  constructor(
    apiKey: string,
    model = DEFAULT_GEMINI_MODEL,
    fetchImpl: typeof fetch = fetch,
  ) {
    this.apiKey = apiKey;
    this.model = model;
    this.fetchImpl = fetchImpl;
  }

  async embedQuery(query: string, signal?: AbortSignal): Promise<number[]> {
    const url = `${GEMINI_API_BASE}/models/${EMBEDDING_MODEL}:embedContent`;
    const response = await this.fetchImpl(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": this.apiKey,
      },
      body: JSON.stringify({
        model: `models/${EMBEDDING_MODEL}`,
        content: { parts: [{ text: query }] },
        taskType: "RETRIEVAL_QUERY",
        outputDimensionality: EMBEDDING_DIMENSIONS,
      }),
      signal,
    });

    if (!response.ok) {
      const errorText = await response.text().catch(() => "");
      throw new Error(`Gemini embedContent failed (${response.status}): ${errorText.slice(0, 300)}`);
    }

    const json = (await response.json()) as { embedding?: { values?: number[] } };
    const values = json.embedding?.values;
    if (!Array.isArray(values) || values.length !== EMBEDDING_DIMENSIONS) {
      throw new Error(`Unexpected Gemini embedding dimension: ${values?.length ?? 0}`);
    }

    return l2Normalize(values);
  }

  /**
   * Reformulates a follow-up question into a standalone search query using recent history.
   * Falls back cleanly to the original question on any transient error.
   */
  async rewriteSearchQuery(
    question: string,
    history: readonly ConversationMessage[],
    language: SupportedLanguage,
    signal?: AbortSignal,
  ): Promise<string> {
    if (history.length === 0) {
      return question;
    }

    const url = `${GEMINI_API_BASE}/models/${encodeURIComponent(this.model)}:generateContent`;
    const prompt = buildQueryRewritePrompt(question, history, language);

    try {
      const response = await this.fetchImpl(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": this.apiKey,
        },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: prompt }] }],
          generationConfig: {
            temperature: 0.0,
            maxOutputTokens: 96,
          },
        }),
        signal,
      });

      if (!response.ok) {
        return question;
      }

      const json = (await response.json()) as GeminiSsePayload;
      const parts = json.candidates?.[0]?.content?.parts ?? [];
      const rewritten = parts
        .filter((part) => part.thought !== true && typeof part.text === "string")
        .map((part) => part.text ?? "")
        .join(" ")
        .trim()
        .replace(/^["'`]+|["'`]+$/g, "")
        .replace(/\s+/g, " ");

      if (rewritten.length >= 3 && rewritten.length <= 300) {
        return rewritten;
      }
      return question;
    } catch {
      return question;
    }
  }

  async *streamAnswer(params: StreamAnswerParams): AsyncGenerator<GeminiStreamChunk> {
    const url = `${GEMINI_API_BASE}/models/${encodeURIComponent(params.model)}:streamGenerateContent?alt=sse`;

    const contents = [
      ...params.history.map((message) => ({
        role: message.role === "assistant" ? "model" : "user",
        parts: [{ text: message.content }],
      })),
      {
        role: "user",
        parts: [{ text: params.groundedUserPrompt }],
      },
    ];

    const response = await this.fetchImpl(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": this.apiKey,
      },
      body: JSON.stringify({
        systemInstruction: {
          parts: [{ text: params.systemInstruction }],
        },
        contents,
        generationConfig: {
          temperature: 0.25,
          topP: 0.85,
          maxOutputTokens: 1280,
        },
      }),
      signal: params.signal,
    });

    if (!response.ok || !response.body) {
      const errorText = await response.text().catch(() => "");
      throw new Error(
        `Gemini streamGenerateContent failed (${response.status}): ${errorText.slice(0, 300)}`,
      );
    }

    yield* parseGeminiSseStream(response.body);
  }
}
