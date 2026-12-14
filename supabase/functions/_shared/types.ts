export type SupportedLanguage = "tr" | "en";

export type ConversationRole = "user" | "assistant";

export interface ConversationMessage {
  role: ConversationRole;
  content: string;
}

export interface AskRequest {
  question: string;
  language: SupportedLanguage;
  history: ConversationMessage[];
}

export type ReportReason =
  | "inaccurate_citation"
  | "non_quranic_source"
  | "inappropriate_tone"
  | "technical_error"
  | "other";

export interface ReportRequest {
  language: SupportedLanguage;
  question: string;
  answer: string;
  citedReferences: string[];
  reason: ReportReason;
  details?: string;
}

export interface RetrievedVerse {
  verse_id: number;
  surah_id: number;
  verse_number: number;
  reference: string;
  surah_name_tr: string;
  surah_name_en: string;
  arabic_text: string;
  text_tr: string;
  text_en: string;
  semantic_similarity: number;
  rrf_score: number;
}

export interface SemanticCacheHit {
  id: string;
  question_text: string;
  answer_markdown: string;
  cited_references: string[];
  follow_up_suggestions?: string[];
  model_name: string;
  similarity: number;
}

export interface AskMetaEvent {
  cached: boolean;
  model: string;
  promptVersion: string;
  retrievedCount: number;
  crisisGuardrail?: boolean;
}

export interface AskDeltaEvent {
  text: string;
}

export interface AskCitationsEvent {
  references: string[];
}

export interface AskFollowUpsEvent {
  suggestions: string[];
}

export interface AskDoneEvent {
  finishReason: string;
}

export interface AskErrorEvent {
  code: string;
  message: string;
}
