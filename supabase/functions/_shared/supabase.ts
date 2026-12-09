import { formatPgVector } from "./gemini.ts";
import type {
  ReportRequest,
  RetrievedVerse,
  SemanticCacheHit,
  SupportedLanguage,
} from "./types.ts";

export interface SemanticCacheInsert {
  language: SupportedLanguage;
  questionText: string;
  queryEmbedding: readonly number[];
  answerMarkdown: string;
  citedReferences: readonly string[];
  modelName: string;
  promptVersion: string;
}

export interface SupabaseRagStore {
  matchSemanticCache(
    queryEmbedding: readonly number[],
    language: SupportedLanguage,
    promptVersion: string,
    threshold?: number,
  ): Promise<SemanticCacheHit | null>;

  incrementSemanticCacheHit(cacheId: string): Promise<void>;

  insertSemanticCacheEntry(entry: SemanticCacheInsert): Promise<void>;

  hybridSearchVerses(
    queryText: string,
    queryEmbedding: readonly number[],
    language: SupportedLanguage,
    matchCount?: number,
  ): Promise<RetrievedVerse[]>;
}

export interface SupabaseReportStore {
  insertResponseReport(report: ReportRequest): Promise<void>;
}

/**
 * Builds PostgREST authentication headers compatible with both modern opaque
 * `sb_secret_*` keys and legacy `service_role` JWT keys injected by Edge Runtime.
 */
export function buildSupabaseAuthHeaders(serviceKey: string): Record<string, string> {
  const headers: Record<string, string> = {
    apikey: serviceKey,
  };
  if (!serviceKey.startsWith("sb_")) {
    headers["Authorization"] = `Bearer ${serviceKey}`;
  }
  return headers;
}

export class HttpSupabaseStore implements SupabaseRagStore, SupabaseReportStore {
  private readonly baseUrl: string;
  private readonly authHeaders: Record<string, string>;
  private readonly fetchImpl: typeof fetch;

  constructor(
    supabaseUrl: string,
    serviceKey: string,
    fetchImpl: typeof fetch = fetch,
  ) {
    this.baseUrl = supabaseUrl.replace(/\/+$/, "");
    this.authHeaders = buildSupabaseAuthHeaders(serviceKey);
    this.fetchImpl = fetchImpl;
  }

  async matchSemanticCache(
    queryEmbedding: readonly number[],
    language: SupportedLanguage,
    promptVersion: string,
    threshold = 0.94,
  ): Promise<SemanticCacheHit | null> {
    const rows = await this.rpc<SemanticCacheHit[]>("match_semantic_cache", {
      query_embedding: formatPgVector(queryEmbedding),
      match_language: language,
      target_prompt_version: promptVersion,
      similarity_threshold: threshold,
    });
    return rows.length > 0 ? rows[0] : null;
  }

  async incrementSemanticCacheHit(cacheId: string): Promise<void> {
    await this.rpc<null>("increment_semantic_cache_hit", {
      cache_id: cacheId,
    });
  }

  async insertSemanticCacheEntry(entry: SemanticCacheInsert): Promise<void> {
    await this.insert("semantic_cache", {
      language: entry.language,
      question_text: entry.questionText,
      query_embedding: formatPgVector(entry.queryEmbedding),
      answer_markdown: entry.answerMarkdown,
      cited_references: [...entry.citedReferences],
      model_name: entry.modelName,
      prompt_version: entry.promptVersion,
    });
  }

  async hybridSearchVerses(
    queryText: string,
    queryEmbedding: readonly number[],
    language: SupportedLanguage,
    matchCount = 14,
  ): Promise<RetrievedVerse[]> {
    return await this.rpc<RetrievedVerse[]>("hybrid_search_verses", {
      query_text: queryText,
      query_embedding: formatPgVector(queryEmbedding),
      match_language: language,
      match_count: matchCount,
    });
  }

  async insertResponseReport(report: ReportRequest): Promise<void> {
    await this.insert("response_reports", {
      language: report.language,
      question_text: report.question,
      answer_markdown: report.answer,
      cited_references: [...report.citedReferences],
      reason: report.reason,
      details: report.details ?? null,
    });
  }

  private async rpc<T>(functionName: string, params: Record<string, unknown>): Promise<T> {
    const url = `${this.baseUrl}/rest/v1/rpc/${functionName}`;
    const response = await this.fetchImpl(url, {
      method: "POST",
      headers: {
        ...this.authHeaders,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(params),
    });

    if (!response.ok) {
      const errorBody = await response.text().catch(() => "");
      throw new Error(
        `Supabase RPC ${functionName} failed (${response.status}): ${errorBody.slice(0, 300)}`,
      );
    }

    const text = await response.text();
    if (!text.trim()) {
      return null as T;
    }
    return JSON.parse(text) as T;
  }

  private async insert(table: string, row: Record<string, unknown>): Promise<void> {
    const url = `${this.baseUrl}/rest/v1/${table}`;
    const response = await this.fetchImpl(url, {
      method: "POST",
      headers: {
        ...this.authHeaders,
        "Content-Type": "application/json",
        "Prefer": "return=minimal",
      },
      body: JSON.stringify(row),
    });

    if (!response.ok) {
      const errorBody = await response.text().catch(() => "");
      throw new Error(
        `Supabase insert into ${table} failed (${response.status}): ${errorBody.slice(0, 300)}`,
      );
    }
  }
}
