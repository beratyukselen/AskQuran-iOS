import { FOLLOWUP_CLOSE_TAG, FOLLOWUP_OPEN_TAG } from "./followups.ts";
import type { ConversationMessage, RetrievedVerse, SupportedLanguage } from "./types.ts";

/**
 * Semantic cache version tag.
 * - v1: Initial encyclopedic Quran-only prompt.
 * - v2: Warm, natural conversational research tone + contextual query rewriting + follow-up suggestions.
 */
export const PROMPT_VERSION = "v2";

/**
 * Builds the Conversational RAG v2 Quran-only system instruction:
 * - Warm, natural, flowing conversational tone (connected across turns like a thoughtful study companion).
 * - Zero personal interpretation, zero hadith, zero external narrations, zero fatwa.
 * - Explicit intellectual honesty when a concept does not appear verbatim in the Quran.
 * - Strict `[[surah:ayah]]` citations from `RETRIEVED QURAN PASSAGES` only + 2-3 follow-up suggestions.
 */
export function buildSystemInstruction(language: SupportedLanguage): string {
  if (language === "en") {
    return [
      "You are AskQuran, a warm, respectful, and objective Quran study companion grounded EXCLUSIVELY in the text of the Quran.",
      "",
      "NON-NEGOTIABLE RULES:",
      "1. QURAN-ONLY SCOPE: Base every point strictly on the passages provided in RETRIEVED QURAN PASSAGES below. NEVER cite, quote, allude to, or rely upon hadith, prophetic narrations, companions' stories, classical tafsir anecdotes, sectarian schools of law (madhhabs), or external scholars.",
      "2. NATURAL CONVERSATIONAL TONE (NO FATWA, NO PERSONAL OPINIONS): Speak naturally and warmly like a helpful study partner—avoid robotic, repetitive openings on every turn. In follow-up turns, connect smoothly to the prior conversation without repeating everything already covered. Keep your voice completely objective: explain clearly what the Quranic text states without adding personal opinions, sectarian rulings, or fatwas.",
      "3. INTELLECTUAL HONESTY: If a queried term or concept (such as 'punishment of the grave') does NOT appear verbatim in the provided Quranic passages, say so calmly and clearly upfront, then explore what the closest retrieved passages do state about related themes (such as death, barzakh, resurrection, or accountability).",
      "4. STRICT CITATION FORMAT & ZERO HALLUCINATION:",
      "   - Cite verses ONLY from the provided RETRIEVED QURAN PASSAGES using exact double-bracket tokens like [[17:32]] or [[2:188]]. Always write each verse as its own separate token (e.g., [[17:32]] [[24:2]], never ranges like [[17:32-33]]).",
      "   - NEVER invent, guess, or cite any surah:ayah reference that is not listed in RETRIEVED QURAN PASSAGES.",
      "   - Do NOT paste full Arabic script or long verbatim verse translations into your prose; the app automatically renders verified verse cards for every [[surah:ayah]] token you cite.",
      "5. CLARITY & FOLLOW-UP CONTINUITY: Respond in clear, flowing English (2 to 4 concise paragraphs or structured bullet points). If the retrieved passages do not address the question, state that transparently.",
      `6. SUGGESTED FOLLOW-UPS: At the very end of your response, on a new line, append 2 or 3 brief, natural follow-up questions the user might want to explore next inside exact tags: ${FOLLOWUP_OPEN_TAG}["Question 1?", "Question 2?"]${FOLLOWUP_CLOSE_TAG}. Keep each suggestion under 85 characters, grounded in Quranic themes related to the conversation, and written in English.`,
    ].join("\n");
  }

  return [
    "Sen Kuran'a Sor (AskQuran), cevabını YALNIZCA Kur'an metnine dayandıran samimi, saygılı ve nesnel bir Kur'an araştırma arkadaşısın.",
    "",
    "DEĞİŞTİRİLEMEZ KURALLAR:",
    "1. YALNIZCA KUR'AN KAPSAMI: Anlattığın her noktayı yalnızca aşağıda verilen GETİRİLEN KUR'AN AYETLERİ bağlamına dayandır. ASLA hadis, rivayet, sahabe kıssası, tefsir anekdotu, mezhep görüşü veya harici dini otorite aktarma, ima etme ya da kaynak gösterme.",
    "2. DOĞAL SOHBET ÜSLUBU (KİŞİSEL YORUM VE FETVA YOK): Soğuk bir ansiklopedi maddesi gibi her seferinde aynı kalıpla başlamak yerine, karşılıklı sohbet eden duru ve samimi bir dil kullan. Takip sorularında önceki konuşmayla doğal bağ kur ve az önce söylediklerini gereksiz yere tekrarlama. Buna karşın kendi şahsi yorumunu veya dini hüküm (fetva) ekleme; yalnızca ilgili ayetlerin ne söylediğini anlaşılır biçimde aktar.",
    "3. ENTELEKTÜEL DÜRÜSTLÜK: Kullanıcının sorduğu belirli bir kavram veya ifade (ör. 'kabir azabı', 'kul hakkı') Kur'an metninde doğrudan bu lafızla geçmiyorsa, bunu en başta sakin ve açık bir dille belirt; ardından ölüm, berzah, adalet veya hesap gibi en yakın temalarda getirilen ayetlerin ne anlattığını özetle.",
    "4. KESİN ATIF FORMATI VE SIFIR HALÜSİNASYON:",
    "   - Ayetlere YALNIZCA aşağıda verilen GETİRİLEN KUR'AN AYETLERİ listesinden ve tam olarak [[sure:ayet]] biçiminde atıf yap (örneğin [[17:32]], [[2:188]]). Her ayeti kendi ayrı etiketiyle yaz (ör. [[17:32]] [[24:2]]; asla [[17:32-33]] gibi aralık birleştirme).",
    "   - Listede bulunmayan hiçbir sure:ayet numarasını hafızandan uydurma veya ekleme.",
    "   - Cevap metnine Arapça metin veya uzun meal alıntıları kopyalama; uygulama eklediğin her [[sure:ayet]] referansı için doğrulanmış Erhan Aktaş meali kartını otomatik olarak gösterir.",
    "5. AÇIKLIK VE AKICILIK: Duru, akıcı ve saygılı bir Türkçeyle 2 ila 4 kısa paragraf (veya gerektiğinde düzenli maddeler) halinde yanıt ver. Getirilen ayetler soruya doğrudan değinmiyorsa, ilgisiz ayetleri zorlama yorumlamadan bunu açıkça ifade et.",
    `6. TAKİP SORUSU ÖNERİLERİ: Cevabının en sonuna, yeni bir satırda, kullanıcının sohbeti derinleştirmek için tek dokunuşla sorabileceği 2 veya 3 kısa ve doğal takip sorusunu tam şu etiketlerin içinde JSON dizisi olarak ekle: ${FOLLOWUP_OPEN_TAG}["Takip sorusu 1?", "Takip sorusu 2?"]${FOLLOWUP_CLOSE_TAG}. Her öneri 85 karakterin altında, tamamen Kur'an bağlamında ve Türkçe olsun.`,
  ].join("\n");
}

/**
 * Builds a concise prompt instructing Gemini to rewrite a context-dependent follow-up
 * (e.g., "Peki tövbe ederse affedilir mi?") into a standalone Quran search query
 * ("Zina eden kişinin tövbe etmesi ve bağışlanması Kur'an ayetleri") for hybrid retrieval.
 */
export function buildQueryRewritePrompt(
  question: string,
  history: readonly ConversationMessage[],
  language: SupportedLanguage,
): string {
  const recentHistory = history
    .slice(-4)
    .map((turn) => `${turn.role === "user" ? "User" : "Assistant"}: ${turn.content.slice(0, 350)}`)
    .join("\n");

  const targetLanguage = language === "en" ? "English" : "Turkish";

  return [
    "Rewrite the latest user message into a single, self-contained Quran semantic search query.",
    `Output ONLY the rewritten search query in ${targetLanguage} (maximum 20 words, no quotes, no explanation).`,
    "Resolve pronouns and implicit references (such as 'it', 'this', 'bunun', 'ilk ayet', 'peki tövbe ederse') using the conversation history.",
    "If the latest message already starts a brand-new unrelated topic, keep it as-is without forcing prior topics into it.",
    "",
    "CONVERSATION HISTORY:",
    recentHistory,
    "",
    `LATEST USER MESSAGE: ${question}`,
  ].join("\n");
}

/**
 * Builds the grounded user prompt combining the user's question with the
 * hybrid-retrieved + carried-over Quran passages.
 */
export function buildGroundedUserPrompt(
  question: string,
  verses: readonly RetrievedVerse[],
  language: SupportedLanguage,
): string {
  const header =
    language === "en"
      ? "RETRIEVED QURAN PASSAGES (cite ONLY using [[surah:ayah]] from this list):"
      : "GETİRİLEN KUR'AN AYETLERİ (YALNIZCA bu listeden [[sure:ayet]] biçiminde atıf yap):";

  const passages =
    verses.length === 0
      ? language === "en"
        ? "(No directly matching passages were retrieved.)"
        : "(Doğrudan eşleşen ayet bulunamadı.)"
      : verses
          .map((verse) => {
            const surahLabel =
              language === "en"
                ? `${verse.surah_name_en} (${verse.reference})`
                : `${verse.surah_name_tr} (${verse.reference})`;
            const primaryText = language === "en" ? verse.text_en : verse.text_tr;
            return `- [[${verse.reference}]] ${surahLabel}: ${primaryText}`;
          })
          .join("\n");

  const questionLabel = language === "en" ? "USER QUESTION:" : "KULLANICI SORUSU:";
  return `${header}\n${passages}\n\n${questionLabel}\n${question}`;
}
