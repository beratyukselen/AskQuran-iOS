import Foundation

/// Extracts canonically validated `[[surah:ayah]]` citation tokens from assistant text.
/// Out-of-range or hallucinated references are discarded automatically.
public enum VerseCitationParser: Sendable {
    /// Extracts unique canonical verse references in order of first appearance.
    /// Supports single tokens like `[[2:188]]` and ignores invalid numbers such as `[[1:99]]`.
    public static func extractReferences(from text: String) -> [VerseReference] {
        var results: [VerseReference] = []
        var seen: Set<VerseReference> = []

        var searchStart = text.startIndex
        while let openRange = text.range(of: "[[", range: searchStart..<text.endIndex) {
            guard
                let closeRange = text.range(of: "]]", range: openRange.upperBound..<text.endIndex)
            else {
                break
            }

            let rawToken = String(text[openRange.upperBound..<closeRange.lowerBound])
            if let reference = VerseReference(identifier: rawToken), seen.insert(reference).inserted {
                results.append(reference)
            }

            searchStart = closeRange.upperBound
        }

        return results
    }
}
