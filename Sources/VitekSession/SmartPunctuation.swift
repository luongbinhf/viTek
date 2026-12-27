import VitekEngine

/// Pure-Swift, zero-Foundation Vietnamese smart punctuation and auto-capitalization engine.
///
/// Designed for both sub-microsecond real-time keystroke assistance (macOS & iOS) and
/// deterministic offline passage punctuation cleanup (Quick Actions & Shortcuts).
public enum SmartPunctuation {
    // MARK: - Real-Time Typing Helpers

    /// True when the next letter typed after `context` should be automatically capitalized
    /// (start of field, new line, or after terminal `.`, `!`, `?`, `…` followed by whitespace).
    /// Skips common Vietnamese/English abbreviations (`TP.`, `TS.`, `PGS.`, `Mr.`, `Dr.`, `v.v.`).
    public static func shouldCapitalizeNext(before context: String) -> Bool {
        if context.isEmpty { return true }
        guard let last = context.last else { return true }
        if last == "\n" || last == "\r" { return true }
        guard last == " " || last == "\t" else { return false }

        // Trim trailing horizontal whitespace to inspect the character before the space(s).
        var idx = context.endIndex
        while idx > context.startIndex {
            let prev = context.index(before: idx)
            if context[prev] == " " || context[prev] == "\t" {
                idx = prev
            } else {
                break
            }
        }
        guard idx > context.startIndex else { return true }
        let beforeSpace = context[..<idx]
        guard let terminal = beforeSpace.last else { return true }
        if terminal == "\n" || terminal == "\r" { return true }

        // Handle closing quote immediately after terminal punctuation (`"Xin chào." `)
        let effectiveEnd: Substring
        if terminal == "\"" || terminal == "”" || terminal == "’" || terminal == ")" {
            let inner = beforeSpace.dropLast()
            guard let innerLast = inner.last,
                  innerLast == "." || innerLast == "!" || innerLast == "?" || innerLast == "…" else {
                return false
            }
            effectiveEnd = inner
        } else if terminal == "." || terminal == "!" || terminal == "?" || terminal == "…" {
            effectiveEnd = beforeSpace
        } else {
            return false
        }

        // For `.`, ensure it is not a known abbreviation (`TP.`, `TS.`, `Mr.`, `Dr.`, `v.v.`, `e.g.`, `i.e.`).
        if effectiveEnd.last == "." {
            let withoutDot = effectiveEnd.dropLast()
            // Ellipsis `...` ends a sentence, so keep true; single `.` checks trailing token.
            if withoutDot.last != "." {
                let rawToken = trailingWordToken(in: withoutDot).lowercased()
                let normalizedToken = rawToken.replacing(".", with: "")
                if nonTerminalAbbreviations.contains(rawToken) || nonTerminalAbbreviations.contains(normalizedToken) {
                    return false
                }
            }
        }
        return true
    }

    /// Chooses the best terminal punctuation (`"? "` vs `". "`) when the user double-taps Space
    /// at the end of `clauseBeforeSpace`, using Vietnamese interrogative grammar cues.
    public static func doubleSpacePunctuation(for clauseBeforeSpace: String) -> String {
        isLikelyVietnameseQuestion(clauseBeforeSpace) ? "? " : ". "
    }

    /// Punctuation marks eligible for snapping left onto the preceding word when preceded by a stray space.
    public static let snappablePunctuation: Set<Character> = [",", ".", "!", "?", ";", ":"]

    /// True when typing `key` (`, . ! ? ; :`) right after a stray space should snap left onto the
    /// preceding word (`"chào bạn "` + `","` → `"chào bạn, "`).
    public static func shouldSnapPunctuationLeft(_ key: Character, contextBeforeCaret: String) -> Bool {
        guard snappablePunctuation.contains(key) else {
            return false
        }
        guard contextBeforeCaret.hasSuffix(" ") else { return false }
        let withoutSpace = contextBeforeCaret.dropLast()
        // Never snap if there are two spaces or if preceded by another punctuation/operator/newline.
        guard let prev = withoutSpace.last,
              prev.isLetter || prev.isNumber || prev == ")" || prev == "]" || prev == "”" else {
            return false
        }
        return true
    }

    /// True when a Vietnamese clause reads like a question based on interrogative particles and
    /// question phrases (`không`, `chưa`, `à`, `nhỉ`, `sao`, `đâu`, `gì`, `bao nhiêu`, `mấy giờ`...).
    public static func isLikelyVietnameseQuestion(_ text: String) -> Bool {
        let clause = extractLastClause(from: text)
        let rawTokens = clause.split { !$0.isLetter && !$0.isNumber }.map {
            TextConverter.lowercaseVietnamese(String($0))
        }
        guard !rawTokens.isEmpty else { return false }
        let tokens = rawTokens.map { TextConverter.stripVietnameseAccents($0) }
        let hasAccentsInClause = rawTokens != tokens
        let rawLast = rawTokens[rawTokens.count - 1]
        let last = tokens[tokens.count - 1]
        let prev = tokens.count >= 2 ? tokens[tokens.count - 2] : nil
        let joined = tokens.joined(separator: " ")

        // 1. Strong sentence-final interrogative particles (preserve accents when clause is accented)
        if hasAccentsInClause {
            if accentedQuestionEndingParticles.contains(rawLast) {
                return true
            }
        } else if unaccentedQuestionEndingParticles.contains(last) {
            return true
        }

        // Guard common Vietnamese affirmative/negation statements containing interrogative-looking words
        // (`không sao`, `không có gì`, `không đâu`, `chẳng có gì`).
        for phrase in nonQuestionPhrases where containsPhrase(joined, phrase) {
            return false
        }

        // `không` / `chưa` at the end of a clause (`bạn khoẻ không`, `ăn cơm chưa`, `đi được không`)
        if (last == "khong" || last == "chua"), tokens.count >= 2 {
            // Avoid false positive on pure negation statements like `tôi không`, `cũng không`.
            let nonQuestionPrev: Set<String> = ["toi", "minh", "em", "anh", "chi", "no", "ho", "cung", "deu", "van"]
            if let prev, !nonQuestionPrev.contains(prev) {
                return true
            }
        }
        // `vậy` / `thế` / `nhé` / `nha` / `đấy` / `ạ` after a question word (`sao vậy`, `gì thế`, `đâu đấy`, `mấy giờ rồi ạ`)
        if let prev, questionPoliteEndings.contains(last),
           (isInterrogativeToken(raw: rawTokens[rawTokens.count - 2], folded: prev, accentedClause: hasAccentsInClause)
            || zip(rawTokens, tokens).contains { isInterrogativeToken(raw: $0.0, folded: $0.1, accentedClause: hasAccentsInClause) }) {
            return true
        }
        // 2. Multi-word Vietnamese question phrases anywhere in the clause
        for phrase in questionPhrases where containsPhrase(joined, phrase) {
            return true
        }
        // 3. Direct interrogative words inside short clauses (<= 12 words)
        if tokens.count <= 12 {
            if hasAccentsInClause {
                // Only unambiguous accented interrogatives (`đâu`, `gì`), never `dầu` or noun `sao`.
                if rawTokens.contains("đâu") || rawTokens.contains("gì") {
                    return true
                }
            } else {
                if tokens.contains("gi") {
                    return true
                }
            }
            if let first = tokens.first, first == "ai" || first == "sao" || first == "may" {
                return true
            }
        }
        return false
    }

    // MARK: - Deterministic Offline Passage Auto-Punctuation

    /// Applies deterministic punctuation and capitalization improvements to an unpunctuated or
    /// lightly punctuated Vietnamese passage (such as quick notes or voice dictation output):
    /// - Fixes spacing around existing punctuation.
    /// - Inserts commas before major Vietnamese clause connectors (`nhưng mà`, `tuy nhiên`, `vì vậy`, `do đó`...).
    /// - Capitalizes sentence beginnings.
    /// - Adds missing terminal `.` or `?` to complete sentences.
    public static func autoPunctuatePassage(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let normalized = TextConverter.normalizeNFC(text)
            .replacing("\r\n", with: "\n")
            .replacing("\r", with: "\n")

        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var resultLines: [String] = []
        resultLines.reserveCapacity(lines.count)

        for line in lines {
            let trimmed = trimHorizontal(line)
            if trimmed.isEmpty {
                resultLines.append("")
                continue
            }
            var processed = insertConnectorCommas(in: trimmed)
            processed = capitalizeSentences(in: processed)
            processed = ensureTerminalPunctuation(in: processed)
            resultLines.append(processed)
        }
        return resultLines.joined(separator: "\n")
    }

    // MARK: - Internal Helpers

    private static let nonTerminalAbbreviations: Set<String> = [
        "tp", "ts", "pgs", "ths", "ks", "bs", "gs", "cn", "vd", "stt", "tr", "đc", "dc",
        "mr", "mrs", "ms", "dr", "prof", "vs", "etc", "eg", "ie", "vv", "v",
    ]

    private static let accentedQuestionEndingParticles: Set<String> = [
        "nhỉ", "hả", "hử", "chăng", "chứ", "à",
    ]

    private static let unaccentedQuestionEndingParticles: Set<String> = [
        "nhi", "ha", "hu", "chang",
    ]

    private static let nonQuestionPhrases: [String] = [
        "khong sao", "khong co gi", "khong dau", "khong gi", "khong lam sao",
        "khong can gi", "chang sao", "cha sao", "chua sao", "chang co gi", "cha co gi",
    ]

    private static let questionPoliteEndings: Set<String> = [
        "vay", "the", "day", "nhi", "nha", "nhe", "a", "oi", "roi", "ta",
    ]

    private static let accentedInterrogatives: Set<String> = [
        "sao", "đâu", "gì", "ai", "nào", "mấy", "bao", "không", "chưa",
    ]

    private static let unaccentedInterrogatives: Set<String> = [
        "sao", "dau", "gi", "ai", "nao", "may", "bao", "khong", "chua",
    ]

    private static func isInterrogativeToken(raw: String, folded: String, accentedClause: Bool) -> Bool {
        accentedClause ? accentedInterrogatives.contains(raw) : unaccentedInterrogatives.contains(folded)
    }

    private static let questionPhrases: [String] = [
        "bao nhieu", "bao lau", "bao gio", "may gio", "tai sao", "vi sao",
        "nhu the nao", "the nao", "o dau", "khi nao", "lam sao", "co phai",
        "phai khong", "duoc khong", "dung khong", "hay khong", "hay chua",
        "co gi", "lam gi", "cai gi", "luc nao", "hom nao", "ngay nao",
        "that sao", "the sao", "vay sao", "ra sao", "sao vay", "sao the",
        "sao lai", "sao khong", "sao chua", "sao roi",
    ]

    private static let commaConnectors: [String] = [
        "tuy nhien", "vi vay", "do do", "ngoai ra", "mat khac", "ben canh do",
        "dac biet la", "vi du nhu", "noi chung", "nhung ma", "nguoc lai", "hon nua",
        "dong thoi", "cho nen", "the nhung", "mac du",
    ]

    private static func extractLastClause(from text: String) -> Substring {
        var idx = text.endIndex
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            let ch = text[prev]
            if ch == "." || ch == "!" || ch == "?" || ch == "\n" || ch == "\r" || ch == ";" {
                break
            }
            idx = prev
        }
        return text[idx...]
    }

    private static func trailingWordToken(in text: Substring) -> String {
        var idx = text.endIndex
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            let ch = text[prev]
            if ch.isLetter || ch == "." {
                idx = prev
            } else {
                break
            }
        }
        return String(text[idx...])
    }

    private static func containsPhrase(_ haystack: String, _ phrase: String) -> Bool {
        if haystack == phrase { return true }
        if haystack.hasPrefix(phrase + " ") { return true }
        if haystack.hasSuffix(" " + phrase) { return true }
        return haystack.contains(" " + phrase + " ")
    }

    private static func trimHorizontal(_ line: String) -> String {
        var start = line.startIndex
        var end = line.endIndex
        while start < end && (line[start] == " " || line[start] == "\t") {
            start = line.index(after: start)
        }
        while end > start {
            let prev = line.index(before: end)
            if line[prev] == " " || line[prev] == "\t" {
                end = prev
            } else {
                break
            }
        }
        return String(line[start..<end])
    }

    private static func insertConnectorCommas(in line: String) -> String {
        let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard words.count >= 4 else { return words.joined(separator: " ") }
        let lowered = words.map { TextConverter.lowercaseVietnamese($0) }
        let folded = lowered.map { TextConverter.stripVietnameseAccents($0) }

        var output = words
        var i = 2
        while i < words.count {
            // Skip if the previous word already ends with punctuation or looks like a URL/email.
            let prevLast = output[i - 1].last
            let hasPunctBefore = prevLast.map { ",.;:!?-–—(".contains($0) } ?? false
            if !hasPunctBefore, !isProtectedToken(output[i - 1]), !isProtectedToken(output[i]) {
                var matched = false
                if i + 2 < folded.count {
                    let three = "\(folded[i]) \(folded[i + 1]) \(folded[i + 2])"
                    if commaConnectors.contains(three) {
                        output[i - 1] += ","
                        matched = true
                    }
                }
                if !matched, i + 1 < folded.count {
                    let two = "\(folded[i]) \(folded[i + 1])"
                    if commaConnectors.contains(two) {
                        output[i - 1] += ","
                        matched = true
                    }
                }
                // Match conjunction `nhưng` preserving accents so `những` never gets a stray comma.
                if !matched, lowered[i] == "nhưng", i >= 3 {
                    output[i - 1] += ","
                }
            }
            i += 1
        }
        return output.joined(separator: " ")
    }

    private static func capitalizeSentences(in line: String) -> String {
        // Operate token-by-token so URLs, emails, domains (`github.com`), and abbreviations (`v.v.`)
        // never have internal letters capitalized.
        let tokens = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        out.reserveCapacity(tokens.count)
        var shouldCap = true

        for token in tokens {
            if token.isEmpty {
                out.append("")
                continue
            }
            if isProtectedToken(token) {
                out.append(token)
                shouldCap = endsWithTerminalPunctuation(token)
                continue
            }
            if shouldCap {
                var updated = ""
                updated.reserveCapacity(token.utf8.count)
                var capitalized = false
                for ch in token {
                    if !capitalized, ch.isLetter {
                        updated += TextConverter.uppercaseVietnamese(String(ch))
                        capitalized = true
                    } else {
                        updated.append(ch)
                    }
                }
                out.append(updated)
                shouldCap = false
            } else {
                out.append(token)
            }
            if endsWithTerminalPunctuation(token) {
                shouldCap = true
            }
        }
        return out.joined(separator: " ")
    }

    private static func isProtectedToken(_ token: String) -> Bool {
        if token.contains("://") || token.contains("@") || token.lowercased().hasPrefix("www.") {
            return true
        }
        // Domain-like token (`github.com`, `example.vn`) with letters on both sides of `.`
        if let dotIdx = token.firstIndex(of: "."), dotIdx > token.startIndex {
            let afterDot = token.index(after: dotIdx)
            if afterDot < token.endIndex, token[afterDot].isLetter {
                let normalized = token.lowercased().replacing(".", with: "")
                if !nonTerminalAbbreviations.contains(normalized) {
                    return true
                }
            }
        }
        return false
    }

    private static func endsWithTerminalPunctuation(_ token: String) -> Bool {
        var core = token[...]
        while let last = core.last, last == "\"" || last == "”" || last == "’" || last == ")" || last == "]" {
            core = core.dropLast()
        }
        guard let last = core.last else { return false }
        if last == "!" || last == "?" || last == "…" {
            return true
        }
        guard last == "." else { return false }
        let withoutDot = core.dropLast()
        if withoutDot.last == "." { return true }
        let rawToken = trailingWordToken(in: withoutDot).lowercased()
        let normalized = rawToken.replacing(".", with: "")
        if nonTerminalAbbreviations.contains(rawToken) || nonTerminalAbbreviations.contains(normalized) {
            return false
        }
        return !rawToken.isEmpty
    }

    private static func ensureTerminalPunctuation(in line: String) -> String {
        guard let last = line.last else { return line }
        if last == "." || last == "!" || last == "?" || last == "…" || last == ":" || last == ";" {
            return line
        }
        // Only add terminal punctuation to multi-word prose lines (avoid mutating short labels/URLs/codes).
        let words = line.split(whereSeparator: \.isWhitespace)
        guard words.count >= 3,
              let lastWord = words.last, !isProtectedToken(String(lastWord)),
              last.isLetter || last.isNumber || last == ")" || last == "\"" || last == "”" else {
            return line
        }
        return line + (isLikelyVietnameseQuestion(line) ? "?" : ".")
    }
}
