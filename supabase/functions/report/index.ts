import {
  resolveClientKey,
  SlidingWindowRateLimiter,
  validateReportRequest,
  ValidationError,
} from "../_shared/guardrails.ts";
import { CORS_HEADERS, jsonResponse } from "../_shared/sse.ts";
import { HttpSupabaseStore, type SupabaseReportStore } from "../_shared/supabase.ts";

export interface ReportHandlerDependencies {
  store: SupabaseReportStore;
  rateLimiter: SlidingWindowRateLimiter;
}

const defaultRateLimiter = new SlidingWindowRateLimiter(10, 60_000);

/**
 * Handles `POST /functions/v1/report` for App Store AI content-flagging compliance.
 * Validates the report payload, strips invalid citations, and persists to `public.response_reports`.
 */
export async function handleReportRequest(
  request: Request,
  deps: ReportHandlerDependencies,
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
        message: "Too many report submissions. Please wait a moment.",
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

  let reportRequest;
  try {
    reportRequest = validateReportRequest(parsedBody);
  } catch (error) {
    if (error instanceof ValidationError) {
      return jsonResponse({ code: error.code, message: error.message }, 400);
    }
    throw error;
  }

  try {
    await deps.store.insertResponseReport(reportRequest);
    return jsonResponse({ status: "recorded" }, 201);
  } catch (error) {
    console.error("[report] failed to persist report:", error);
    return jsonResponse(
      {
        code: "PERSISTENCE_ERROR",
        message: "Could not record your report right now. Please try again.",
      },
      500,
    );
  }
}

function buildLiveDependencies(): ReportHandlerDependencies {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseSecret =
    Deno.env.get("SUPABASE_SECRET_KEY") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseUrl || !supabaseSecret) {
    throw new Error(
      "Missing required server secrets (SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY).",
    );
  }

  return {
    store: new HttpSupabaseStore(supabaseUrl, supabaseSecret),
    rateLimiter: defaultRateLimiter,
  };
}

if (import.meta.main) {
  Deno.serve(async (request: Request) => {
    try {
      const deps = buildLiveDependencies();
      return await handleReportRequest(request, deps);
    } catch (error) {
      console.error("[report] server configuration error:", error);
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
