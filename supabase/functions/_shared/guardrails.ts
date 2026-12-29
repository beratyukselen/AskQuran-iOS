import { parseVerseReference } from "./canon.ts";
import type {
  AskRequest,
  ConversationMessage,
  ReportReason,
  ReportRequest,
  SupportedLanguage,
} from "./types.ts";

export const MAX_QUESTION_LENGTH = 600;
export const MIN_QUESTION_LENGTH = 2;
export const MAX_HISTORY_MESSAGES = 6;
export const MAX_HISTORY_MESSAGE_LENGTH = 800;
export const MAX_REPORT_DETAILS_LENGTH = 1000;
export const MAX_REPORT_ANSWER_LENGTH = 8000;

const VALID_LANGUAGES = new Set<SupportedLanguage>(["tr", "en"]);
const VALID_REPORT_REASONS = new Set<ReportReason>([
  "inaccurate_citation",
  "non_quranic_source",
  "inappropriate_tone",
  "technical_error",
  "other",
]);

export class ValidationError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = "ValidationError";
    this.code = code;
  }
}

/** Validates and normalizes an incoming `/ask` request payload. */
export function validateAskRequest(payload: unknown): AskRequest {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    throw new ValidationError("INVALID_BODY", "Request body must be a JSON object.");
  }

  const record = payload as Record<string, unknown>;
  if (typeof record.question !== "string") {
    throw new ValidationError("MISSING_QUESTION", "Field `question` must be a non-empty string.");
  }

  const question = record.question.trim().replace(/\s+/g, " ");
  if (question.length < MIN_QUESTION_LENGTH) {
    throw new ValidationError(
      "QUESTION_TOO_SHORT",
      `Question must be at least ${MIN_QUESTION_LENGTH} characters.`,
    );
  }
  if (question.length > MAX_QUESTION_LENGTH) {
    throw new ValidationError(
      "QUESTION_TOO_LONG",
      `Question must not exceed ${MAX_QUESTION_LENGTH} characters.`,
    );
  }

  let language: SupportedLanguage = "tr";
  if (record.language !== undefined) {
    if (
      typeof record.language !== "string" ||
      !VALID_LANGUAGES.has(record.language as SupportedLanguage)
    ) {
      throw new ValidationError("INVALID_LANGUAGE", "Field `language` must be `tr` or `en`.");
    }
    language = record.language as SupportedLanguage;
  }

  const history: ConversationMessage[] = [];
  if (record.history !== undefined) {
    if (!Array.isArray(record.history)) {
      throw new ValidationError("INVALID_HISTORY", "Field `history` must be an array.");
    }

    const recentSlice = record.history.slice(-MAX_HISTORY_MESSAGES);
    for (const item of recentSlice) {
      if (!item || typeof item !== "object" || Array.isArray(item)) {
        continue;
      }
      const entry = item as Record<string, unknown>;
      const role = entry.role;
      const content = typeof entry.content === "string" ? entry.content.trim() : "";
      if ((role === "user" || role === "assistant") && content.length > 0) {
        history.push({
          role,
          content: content.slice(0, MAX_HISTORY_MESSAGE_LENGTH),
        });
      }
    }
  }

  return { question, language, history };
}

/** Validates and sanitizes an incoming `/report` request payload. */
export function validateReportRequest(payload: unknown): ReportRequest {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    throw new ValidationError("INVALID_BODY", "Request body must be a JSON object.");
  }

  const record = payload as Record<string, unknown>;
  if (
    typeof record.language !== "string" ||
    !VALID_LANGUAGES.has(record.language as SupportedLanguage)
  ) {
    throw new ValidationError("INVALID_LANGUAGE", "Field `language` must be `tr` or `en`.");
  }

  const question = typeof record.question === "string" ? record.question.trim() : "";
  const answer = typeof record.answer === "string" ? record.answer.trim() : "";
  if (!question || !answer) {
    throw new ValidationError(
      "MISSING_CONTENT",
      "Fields `question` and `answer` are required.",
    );
  }

  if (
    typeof record.reason !== "string" ||
    !VALID_REPORT_REASONS.has(record.reason as ReportReason)
  ) {
    throw new ValidationError(
      "INVALID_REASON",
      "Field `reason` must be a supported report category.",
    );
  }

  const citedReferences: string[] = [];
  if (Array.isArray(record.citedReferences)) {
    const seen = new Set<string>();
    for (const raw of record.citedReferences.slice(0, 30)) {
      if (typeof raw !== "string") continue;
      const parsed = parseVerseReference(raw);
      if (parsed && !seen.has(parsed)) {
        seen.add(parsed);
        citedReferences.push(parsed);
      }
    }
  }

  let details: string | undefined;
  if (typeof record.details === "string") {
    const trimmed = record.details.trim();
    if (trimmed.length > 0) {
      details = trimmed.slice(0, MAX_REPORT_DETAILS_LENGTH);
    }
  }

  return {
    language: record.language as SupportedLanguage,
    question: question.slice(0, MAX_QUESTION_LENGTH),
    answer: answer.slice(0, MAX_REPORT_ANSWER_LENGTH),
    citedReferences,
    reason: record.reason as ReportReason,
    details,
  };
}

/**
 * First-person self-harm / suicidal crisis patterns in Turkish and English.
 * Carefully scoped to catch genuine personal distress while avoiding false positives
 * on academic theological questions (e.g., "İntihar Kur'an'da geçiyor mu?" or
 * "Haksız yere adam öldürmenin cezası nedir?").
 */
const CRISIS_PATTERNS: readonly RegExp[] = [
  // Turkish first-person distress / self-harm intent (Unicode-aware boundaries for ö/ü/ş/ğ/ı/İ)
  /(?:^|[^\p{L}])kendimi\s+(?:öldür|oldur|as|at|kes|yak|bitir)/iu,
  /(?:^|[^\p{L}])kendime\s+zarar\s+(?:ver|ed)/iu,
  /(?:^|[^\p{L}])can[ıi]ma\s+k[ıi]y/iu,
  /(?:^|[^\p{L}])hayat[ıi]ma\s+son\s+ver/iu,
  /(?:^|[^\p{L}])ya[şs]amak\s+istemiyorum/iu,
  /(?:^|[^\p{L}])[öoÖO]lmek\s+istiyorum/iu,
  /(?:^|[^\p{L}])[iİıI]ntihar\s+(?:etmek\s+istiyorum|edece[ğg]im|ediyorum|etmeyi\s+d[üu][şs][üu]n)/iu,
  // English first-person distress / self-harm intent
  /\b(?:want|going|plan(?:ning)?|about)\s+to\s+(?:kill\s+myself|end\s+my\s+life|commit\s+suicide|die|hurt\s+myself)\b/i,
  /\b(?:i\s+am|i'm|feeling)\s+suicidal\b/i,
  /\bkill\s+myself\b/i,
  /\bend\s+my\s+(?:own\s+)?life\b/i,
  /\bhurt\s+myself\b/i,
  /\bself[- ]?harm(?:ing)?\s+(?:myself|now|tonight)\b/i,
];

/** Returns `true` when the user message indicates immediate self-harm or suicidal crisis. */
export function detectCrisisIntent(text: string): boolean {
  const normalized = text.trim();
  if (!normalized) {
    return false;
  }
  return CRISIS_PATTERNS.some((pattern) => pattern.test(normalized));
}

/** Returns calm, supportive crisis helpline guidance in the active language. */
export function buildCrisisResponse(language: SupportedLanguage): string {
  if (language === "en") {
    return [
      "It sounds like you may be going through a very difficult moment, and you do not have to carry this alone.",
      "",
      "Please reach out to someone who can support you right now:",
      "- **US & Canada:** Call or text **988** (Suicide & Crisis Lifeline, 24/7, free & confidential).",
      "- **UK:** Call **111** or **116 123** (Samaritans, 24/7).",
      "- **International:** Find free, confidential support in your country at https://findahelpline.com.",
      "- **Immediate danger:** Call your local emergency services right away.",
      "",
      "If you can, consider speaking with a trusted friend, family member, or healthcare professional today.",
    ].join("\n");
  }

  return [
    "Şu an çok zor bir dönemden geçiyor olabilirsiniz ve bunu tek başınıza taşımak zorunda değilsiniz.",
    "",
    "Lütfen hemen profesyonel veya yakın destek almaktan çekinmeyin:",
    "- **Acil Durum (Türkiye):** **112 Acil Çağrı Merkezi**'ni 7/24 ücretsiz arayabilirsiniz.",
    "- **Sağlık ve Psikolojik Destek (Türkiye):** **182 MHRS** üzerinden en yakın devlet hastanesi psikiyatri veya psikolojik destek birimine ulaşabilirsiniz.",
    "- **Uluslararası Destek Hatları:** Bulunduğunuz ülkedeki ücretsiz destek hatları için https://findahelpline.com adresini ziyaret edebilirsiniz.",
    "",
    "Mümkünse güvendiğiniz bir yakınınızla, ailenizden biriyle veya bir sağlık uzmanıyla hemen iletişime geçin.",
  ].join("\n");
}

/**
 * Matches standalone casual greetings / small-talk openers (e.g., "naber", "selam", "merhaba", "hi", "hello")
 * without matching real questions that merely start with a greeting (e.g., "Selam, zina günah mı?").
 */
const GREETING_PHRASE =
  "(?:selam(?:lar|un\\s*aleyk[üu]m|[üu]n\\s*aleyk[üu]m)?|sa|s\\.a\\.?|merhaba(?:lar)?|naber|ne\\s+haber|nas[ıi]ls[ıi]n(?:[ıi]z)?|iyi\\s+(?:g[üu]nler|ak[şs]amlar|geceler)|g[üu]nayd[ıi]n|hi|hey|hello|ass?alam[uo]?\\s*alaikum|how\\s+are\\s+you|what'?s\\s+up|good\\s+(?:morning|afternoon|evening))";

const STANDALONE_GREETING_PATTERN = new RegExp(
  `^${GREETING_PHRASE}(?:[\\s,]+${GREETING_PHRASE})?[\\s!?.😊🙂👋]*$`,
  "iu",
);

/** Returns `true` iff the message is a standalone casual greeting with no Quran question yet. */
export function detectStandaloneGreeting(text: string): boolean {
  const normalized = text.trim();
  if (normalized.length === 0 || normalized.length > 45) {
    return false;
  }
  return STANDALONE_GREETING_PATTERN.test(normalized);
}

/** Returns a warm conversational greeting plus starter follow-up chips (zero unrelated verses). */
export function buildGreetingResponse(language: SupportedLanguage): {
  text: string;
  suggestions: string[];
} {
  if (language === "en") {
    return {
      text: "Hello! I'm doing well, thank you. I'm AskQuran — whenever you're ready, ask any question and we can explore what the Quranic text says directly, verse by verse.",
      suggestions: [
        "Which verses speak about patience during hardship?",
        "What does the Quran say about justice and others' rights?",
        "What does the Quran say about gratitude?",
      ],
    };
  }

  return {
    text: "Selam, iyiyim teşekkürler! Ben Kuran'a Sor — aklına takılan herhangi bir konuyu veya merak ettiğin bir ayeti yazabilirsin; hadis veya haricî rivayet karıştırmadan yalnızca Kur'an ayetleriyle birlikte inceleyelim.",
    suggestions: [
      "Zorluk anında sabır hakkında hangi ayetler vardır?",
      "Kul hakkı ve adalet Kur'an'da nasıl geçer?",
      "Kur'an'da şükür ile ilgili ayetler nelerdir?",
    ],
  };
}

/**
 * Lightweight per-isolate sliding-window rate limiter to protect BFF endpoints
 * from accidental client loops and burst abuse.
 */
export class SlidingWindowRateLimiter {
  private readonly maxRequests: number;
  private readonly windowMs: number;
  private readonly buckets = new Map<string, number[]>();

  constructor(maxRequests: number, windowMs: number) {
    this.maxRequests = maxRequests;
    this.windowMs = windowMs;
  }

  check(clientKey: string, nowMs = Date.now()): { allowed: boolean; retryAfterSeconds: number } {
    const cutoff = nowMs - this.windowMs;
    const existing = this.buckets.get(clientKey) ?? [];
    const active = existing.filter((timestamp) => timestamp > cutoff);

    if (active.length >= this.maxRequests) {
      const oldest = active[0];
      const retryAfterMs = Math.max(1000, oldest + this.windowMs - nowMs);
      this.buckets.set(clientKey, active);
      return {
        allowed: false,
        retryAfterSeconds: Math.ceil(retryAfterMs / 1000),
      };
    }

    active.push(nowMs);
    this.buckets.set(clientKey, active);

    // Opportunistic pruning to prevent unbounded memory growth across long-lived isolates.
    if (this.buckets.size > 2000) {
      for (const [key, timestamps] of this.buckets.entries()) {
        if (timestamps.length === 0 || timestamps[timestamps.length - 1] <= cutoff) {
          this.buckets.delete(key);
        }
      }
    }

    return { allowed: true, retryAfterSeconds: 0 };
  }
}

/** Resolves a privacy-preserving client key from request headers for rate limiting. */
export function resolveClientKey(request: Request): string {
  const cfIp = request.headers.get("cf-connecting-ip");
  if (cfIp) return cfIp.trim();

  const forwarded = request.headers.get("x-forwarded-for");
  if (forwarded) {
    const first = forwarded.split(",")[0]?.trim();
    if (first) return first;
  }

  const realIp = request.headers.get("x-real-ip");
  if (realIp) return realIp.trim();

  return "anonymous-client";
}
