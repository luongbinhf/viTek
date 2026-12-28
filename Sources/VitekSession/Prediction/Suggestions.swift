import VitekEngine

/// Cleans up word suggestions from a language model for showing to the user.
public enum Suggestions {
    /// Keeps candidates that are single words continuing `prefix` in the Vietnamese sense
    /// (`Spelling.word(_:continues:)`; all of them when `prefix` is empty), without repeats or the
    /// prefix itself, at most `limit`. A capitalised prefix capitalises the suggestions;
    /// an uppercase prefix of two or more letters keeps uppercase typing. A lowercase prefix
    /// keeps the model's spelling (`Nguyen`). Technical tokens such as UTF-8 are allowed.
    public static func prepare(_ candidates: [String], prefix: String, limit: Int = 5) -> [String] {
        guard limit > 0 else { return [] }
        let lowerPrefix = prefix.lowercased()
        let capitalise = prefix.first?.isUppercase == true
        let uppercase = prefix.count > 1 && prefix != lowerPrefix && prefix == prefix.uppercased()
        var seen = Set<String>()
        var result: [String] = []
        for raw in candidates {
            let word = raw.trimmingWhitespace()
            guard isToken(word),
                  let shown = formatMatch(word, prefix: prefix, lowerPrefix: lowerPrefix,
                                          capitalise: capitalise, uppercase: uppercase),
                  seen.insert(shown.lowercased()).inserted
            else { continue }
            result.append(shown)
            if result.count == limit { break }
        }
        return result
    }

    /// Zero-allocation formatter for a single already-validated lexicon or personal vocabulary word.
    static func formatMatch(_ word: String, prefix: String, lowerPrefix: String,
                            capitalise: Bool, uppercase: Bool) -> String? {
        guard Spelling.word(word, continues: prefix), word.lowercased() != lowerPrefix else { return nil }
        if uppercase { return word.uppercased() }
        if capitalise { return word.prefix(1).uppercased() + word.dropFirst() }
        return word
    }

    /// Formatter for a candidate already verified against `prefix` by `PredictionLexicon`.
    @inline(__always)
    static func formatVerifiedMatch(_ word: String, lowerWord: String, lowerPrefix: String,
                                    capitalise: Bool, uppercase: Bool) -> String? {
        if !lowerPrefix.isEmpty && lowerWord == lowerPrefix { return nil }
        if uppercase { return word.uppercased() }
        if capitalise { return word.prefix(1).uppercased() + word.dropFirst() }
        return word
    }

    /// Letters (including decomposed accents), digits and common technical-token separators.
    /// Scalar validation also rejects invisible format/control characters inside a grapheme.
    static func isToken(_ word: String) -> Bool {
        guard word.first?.isLetter == true, word.count <= 80 else { return false }
        return word.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter,
                 .otherLetter, .nonspacingMark, .spacingMark, .decimalNumber:
                return true
            default:
                return "-/'’+#".unicodeScalars.contains(scalar)
            }
        }
    }
}

private extension String {
    func trimmingWhitespace() -> String {
        var start = startIndex
        var end = endIndex
        while start < end, self[start].isWhitespace { start = index(after: start) }
        while end > start {
            let prev = index(before: end)
            if self[prev].isWhitespace { end = prev } else { break }
        }
        return start == startIndex && end == endIndex ? self : String(self[start..<end])
    }
}
