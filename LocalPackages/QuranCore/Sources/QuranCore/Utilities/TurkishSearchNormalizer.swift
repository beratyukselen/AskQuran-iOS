import Foundation

/// Mirrors the Python corpus builder's Turkish-aware ASCII folding and sanitizes
/// user queries into safe SQLite FTS5 `MATCH` expressions.
public enum TurkishSearchNormalizer: Sendable {
    private static let foldingMap: [Character: Character] = [
        "İ": "i",
        "I": "i",
        "ı": "i",
        "Ş": "s",
        "ş": "s",
        "Ğ": "g",
        "ğ": "g",
        "Ü": "u",
        "ü": "u",
        "Ö": "o",
        "ö": "o",
        "Ç": "c",
        "ç": "c",
        "Â": "a",
        "â": "a",
        "Î": "i",
        "î": "i",
        "Û": "u",
        "û": "u",
    ]

    /// Folds Turkish dotless/dotted i (`ı`, `İ`, `I`) and diacritics to lowercase ASCII equivalents.
    public static func fold(_ text: String) -> String {
        var folded = String()
        folded.reserveCapacity(text.count)
        for character in text {
            if let mapped = foldingMap[character] {
                folded.append(mapped)
            } else {
                folded.append(character)
            }
        }
        return folded.lowercased()
    }

    /// Converts free-form user input into a safe FTS5 `MATCH` query.
    /// Splits on non-alphanumeric separators so punctuation (apostrophes, hyphens, `?`, `*`)
    /// or FTS5 boolean operators (`AND`, `OR`, `NOT`, `NEAR`) never cause SQLite syntax errors.
    public static func makeFTS5MatchQuery(from rawQuery: String) -> String? {
        let folded = fold(rawQuery)
        let tokens =
            folded
            .split { character in
                !(character.isLetter || character.isNumber)
            }
            .map(String.init)
            .filter { $0.count >= 2 }

        guard !tokens.isEmpty else {
            return nil
        }

        // Wrap each token in quotes for FTS5 safety and add prefix wildcard on the final token
        // so incremental typing (e.g., "sabr" / "patien") matches smoothly.
        return tokens.enumerated().map { index, token in
            let escaped = token.replacingOccurrences(of: "\"", with: "")
            if index == tokens.count - 1 && escaped.count >= 3 {
                return "\"\(escaped)\"*"
            }
            return "\"\(escaped)\""
        }.joined(separator: " ")
    }
}
