/** Minimal zero-dependency assertion helpers so Deno tests run 100% offline in CI. */
export function assert(condition: unknown, message = "Assertion failed"): asserts condition {
  if (!condition) {
    throw new Error(message);
  }
}

export function assertEquals<T>(actual: T, expected: T, message?: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actualJson !== expectedJson) {
    throw new Error(
      message ?? `Expected ${expectedJson}, but received ${actualJson}`,
    );
  }
}

export function assertThrows(fn: () => unknown, messageIncludes?: string): void {
  let threw = false;
  try {
    fn();
  } catch (error) {
    threw = true;
    if (messageIncludes) {
      const msg = error instanceof Error ? error.message : String(error);
      if (!msg.includes(messageIncludes)) {
        throw new Error(
          `Expected error containing "${messageIncludes}", got "${msg}"`,
        );
      }
    }
  }
  if (!threw) {
    throw new Error("Expected function to throw, but it succeeded.");
  }
}
