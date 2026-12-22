import type {
  AskCitationsEvent,
  AskDeltaEvent,
  AskDoneEvent,
  AskErrorEvent,
  AskFollowUpsEvent,
  AskMetaEvent,
} from "./types.ts";

export const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, accept, x-askquran-client-id",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

export const SSE_HEADERS: Record<string, string> = {
  ...CORS_HEADERS,
  "Content-Type": "text/event-stream; charset=utf-8",
  "Cache-Control": "no-cache, no-transform",
  "Connection": "keep-alive",
  "X-Accel-Buffering": "no",
};

const encoder = new TextEncoder();

export type SseEventName = "meta" | "delta" | "citations" | "followups" | "done" | "error";

export type SseEventPayloadMap = {
  meta: AskMetaEvent;
  delta: AskDeltaEvent;
  citations: AskCitationsEvent;
  followups: AskFollowUpsEvent;
  done: AskDoneEvent;
  error: AskErrorEvent;
};

/** Encodes a single typed Server-Sent Event frame as UTF-8 bytes. */
export function encodeSseEvent<K extends SseEventName>(
  event: K,
  payload: SseEventPayloadMap[K],
): Uint8Array {
  const frame = `event: ${event}\ndata: ${JSON.stringify(payload)}\n\n`;
  return encoder.encode(frame);
}

/** Creates a JSON HTTP response with standard CORS headers. */
export function jsonResponse(
  body: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "application/json; charset=utf-8",
      ...extraHeaders,
    },
  });
}

/** Splits cached text into small, natural chunks for consistent client streaming UX. */
export function chunkTextForStream(text: string, maxChunkSize = 96): string[] {
  if (!text) return [];
  const chunks: string[] = [];
  let cursor = 0;

  while (cursor < text.length) {
    let end = Math.min(cursor + maxChunkSize, text.length);
    if (end < text.length) {
      // Avoid splitting mid-citation or mid-word when a nearby space exists.
      const lastSpace = text.lastIndexOf(" ", end);
      if (lastSpace > cursor + Math.floor(maxChunkSize / 2)) {
        end = lastSpace + 1;
      }
    }
    chunks.push(text.slice(cursor, end));
    cursor = end;
  }

  return chunks;
}
