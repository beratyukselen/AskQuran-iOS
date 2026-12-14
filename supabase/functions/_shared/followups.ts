export const FOLLOWUP_OPEN_TAG = "<<FOLLOWUPS>>";
export const FOLLOWUP_CLOSE_TAG = "<</FOLLOWUPS>>";

const MAX_SUGGESTIONS = 3;
const MIN_SUGGESTION_LENGTH = 8;
const MAX_SUGGESTION_LENGTH = 120;

/**
 * Parses a raw `<<FOLLOWUPS>>...<</FOLLOWUPS>>` capture buffer into up to 3 clean,
 * deduplicated follow-up questions. Returns `[]` safely if malformed.
 */
export function parseFollowUpSuggestions(captured: string): string[] {
  const withoutClose = captured.replace(FOLLOWUP_CLOSE_TAG, "").trim();
  if (!withoutClose) {
    return [];
  }

  // Strip optional markdown code fences if the model wrapped the JSON array.
  const unfenced = withoutClose
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/, "")
    .trim();

  const arrayStart = unfenced.indexOf("[");
  const arrayEnd = unfenced.lastIndexOf("]");
  if (arrayStart === -1 || arrayEnd <= arrayStart) {
    return [];
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(unfenced.slice(arrayStart, arrayEnd + 1));
  } catch {
    return [];
  }

  if (!Array.isArray(parsed)) {
    return [];
  }

  const results: string[] = [];
  const seen = new Set<string>();
  for (const entry of parsed) {
    if (typeof entry !== "string") continue;
    const cleaned = entry.trim().replace(/\s+/g, " ");
    if (
      cleaned.length < MIN_SUGGESTION_LENGTH ||
      cleaned.length > MAX_SUGGESTION_LENGTH
    ) {
      continue;
    }
    const key = cleaned.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      results.push(cleaned);
      if (results.length >= MAX_SUGGESTIONS) {
        break;
      }
    }
  }

  return results;
}

/**
 * Stateful streaming splitter that strips the trailing `<<FOLLOWUPS>>...<</FOLLOWUPS>>`
 * machine-readable block before prose bytes are emitted on the SSE `delta` wire.
 *
 * Normal text without `<` streams immediately with zero buffering delay.
 */
export class StreamingFollowUpSplitter {
  private pending = "";
  private inFollowUpBlock = false;
  private followUpBuffer = "";
  private parsedSuggestions: string[] = [];

  get suggestions(): string[] {
    return [...this.parsedSuggestions];
  }

  push(chunk: string): string {
    if (!chunk) {
      return "";
    }

    if (this.inFollowUpBlock) {
      this.followUpBuffer += chunk;
      return "";
    }

    this.pending += chunk;
    return this.drain(false);
  }

  flush(): string {
    const trailingProse = this.drain(true);
    if (this.inFollowUpBlock) {
      this.parsedSuggestions = parseFollowUpSuggestions(this.followUpBuffer);
    }
    return trailingProse;
  }

  private drain(isFinal: boolean): string {
    let output = "";

    while (this.pending.length > 0 && !this.inFollowUpBlock) {
      const exactIndex = this.pending.indexOf(FOLLOWUP_OPEN_TAG);
      if (exactIndex !== -1) {
        output += this.pending.slice(0, exactIndex).replace(/\s+$/, "");
        this.followUpBuffer += this.pending.slice(exactIndex + FOLLOWUP_OPEN_TAG.length);
        this.pending = "";
        this.inFollowUpBlock = true;
        break;
      }

      if (isFinal) {
        output += this.pending;
        this.pending = "";
        break;
      }

      // Hold back only a trailing suffix that could be a prefix of `<<FOLLOWUPS>>`
      // (plus any preceding whitespace right before `<` so trailing newlines stay clean).
      const candidateStart = this.findPotentialTagPrefixIndex(this.pending);
      if (candidateStart === -1) {
        output += this.pending;
        this.pending = "";
        break;
      }

      if (candidateStart > 0) {
        output += this.pending.slice(0, candidateStart);
        this.pending = this.pending.slice(candidateStart);
      }
      break;
    }

    return output;
  }

  private findPotentialTagPrefixIndex(text: string): number {
    const maxPrefixLen = Math.min(text.length, FOLLOWUP_OPEN_TAG.length - 1);
    for (let len = maxPrefixLen; len >= 1; len--) {
      const suffix = text.slice(text.length - len);
      if (FOLLOWUP_OPEN_TAG.startsWith(suffix)) {
        // Also hold back immediately preceding whitespace so newlines before `<<FOLLOWUPS>>`
        // are trimmed cleanly instead of trailing at the end of the answer.
        let start = text.length - len;
        while (start > 0 && (text[start - 1] === "\n" || text[start - 1] === "\r" || text[start - 1] === " ")) {
          start--;
        }
        return start;
      }
    }

    // Hold back trailing newlines/spaces only at most 2 chars if chunk ends with newline,
    // so `\n\n` right before a split `<<FOLLOWUPS>>` doesn't leak as trailing blank lines.
    if (text.endsWith("\n")) {
      let start = text.length;
      while (start > 0 && (text[start - 1] === "\n" || text[start - 1] === "\r")) {
        start--;
      }
      if (text.length - start <= 3) {
        return start;
      }
    }

    return -1;
  }
}
