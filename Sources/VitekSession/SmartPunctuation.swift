import VitekEngine

/// Pure-Swift, zero-Foundation Vietnamese smart punctuation, interrogative intent classifier,
/// and auto-capitalization engine.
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

    /// Classifies whether a Vietnamese clause reads like a question (`SmartPunctuation` v2).
    /// Handles vocative/polite tails, suppresses indefinite/concessive/indirect-speech/exclamation
    /// false positives, and detects polite indirect questions and `A hay B` choice questions.
    public static func isLikelyVietnameseQuestion(_ text: String) -> Bool {
        let clause = extractLastClause(from: text)
        let rawTokens = clause.split { !$0.isLetter && !$0.isNumber }.map {
            TextConverter.lowercaseVietnamese(String($0))
        }
        guard !rawTokens.isEmpty else { return false }
        let tokens = rawTokens.map { TextConverter.stripVietnameseAccents($0) }
        let hasAccentsInClause = rawTokens != tokens
        let joined = tokens.joined(separator: " ")

        // Peel trailing vocatives & polite particles (`ạ`, `ơi`, `nhé`, `nha`, `anh`, `chị`, `em`, `bạn`, `mọi người`, `cả nhà`).
        var coreEnd = tokens.count
        while coreEnd > 1 {
            if coreEnd >= 2 {
                let lastTwo = "\(tokens[coreEnd - 2]) \(tokens[coreEnd - 1])"
                if lastTwo == "moi nguoi" || lastTwo == "ca nha" || lastTwo == "may ban" {
                    coreEnd -= 2
                    continue
                }
            }
            if hasAccentsInClause && accentedQuestionEndingParticles.contains(rawTokens[coreEnd - 1]) {
                break
            }
            if vocativeAndPoliteTails.contains(tokens[coreEnd - 1]) {
                coreEnd -= 1
                continue
            }
            break
        }
        let coreRawLast = rawTokens[coreEnd - 1]
        let coreLast = tokens[coreEnd - 1]
        let corePrev = coreEnd >= 2 ? tokens[coreEnd - 2] : nil
        let coreJoined = tokens[..<coreEnd].joined(separator: " ")
        let rawLast = rawTokens[rawTokens.count - 1]
        let last = tokens[tokens.count - 1]

        // 1. Strong sentence-final interrogative particles (checked both at raw end and peeled core end).
        let explicitEndParticle: Bool
        if hasAccentsInClause {
            explicitEndParticle = accentedQuestionEndingParticles.contains(rawLast)
                || accentedQuestionEndingParticles.contains(coreRawLast)
        } else {
            explicitEndParticle = unaccentedQuestionEndingParticles.contains(last)
                || unaccentedQuestionEndingParticles.contains(coreLast)
        }
        if explicitEndParticle {
            return true
        }

        // 2. Non-question guards BEFORE broad interrogative triggers (eliminates false `?`).
        for phrase in nonQuestionPhrases where containsPhrase(joined, phrase) {
            return false
        }
        // Concessive & indefinite statements (`dù ... thế nào`, `bất kể`, `bất cứ`, `miễn sao`, `khi nào ... thì ...`)
        if isIndefiniteOrConcessiveStatement(rawTokens: rawTokens, tokens: tokens, joined: joined, accented: hasAccentsInClause) {
            return false
        }
        // Indirect/reported uncertainty (`tôi không biết ...`, `không rõ ...`, `chưa chắc ...`)
        // unless ending with an explicit question tag (`không`, `chưa`, `nhỉ`, `à`, `hả`, `chứ`, `sao`).
        if startsWithIndirectUncertainty(joined) {
            let hasQuestionTag = (coreLast == "khong" || coreLast == "chua" || coreLast == "sao")
                || explicitEndParticle
            if !hasQuestionTag {
                return false
            }
        }
        // Approximate `mấy` quantity statements (`mấy hôm nay trời đẹp`, `mấy bạn này làm tốt lắm`).
        if tokens.count >= 3, tokens[0] == "may", approxMayNouns.contains(tokens[1]) {
            let explicitAsk = (coreLast == "khong" || coreLast == "chua" || coreLast == "sao"
                || coreLast == "vay" || coreLast == "the" || coreLast == "dau" || coreLast == "gi")
                || containsPhrase(joined, "bao nhieu")
            if !explicitAsk {
                return false
            }
        }
        // Exclamations (`đẹp biết bao`, `sao mà vui quá`)
        if containsPhrase(joined, "biet bao") || containsPhrase(joined, "biet may") {
            return false
        }
        if tokens.count >= 3, tokens[0] == "sao", tokens[1] == "ma",
           (last == "qua" || last == "lam" || coreLast == "qua" || coreLast == "lam") {
            return false
        }

        // 3. Polite / direct question openers (`cho mình hỏi ...`, `xin hỏi ...`, `liệu có ...`, `chẳng lẽ ...`).
        for opener in questionOpeners where joined == opener || joined.hasPrefix(opener + " ") {
            return true
        }

        // 4. `không` / `chưa` at end of peeled core (`bạn ăn cơm chưa anh`, `tiện không ạ`).
        if (coreLast == "khong" || coreLast == "chua"), coreEnd >= 2 {
            if let corePrev, !nonQuestionPrev.contains(corePrev) {
                return true
            }
        }

        // 5. Confirmation/polite endings paired with an interrogative word (`sao vậy`, `gì cơ`, `mấy giờ rồi ạ`, `đúng chứ`).
        if coreEnd >= 2, questionPoliteEndings.contains(coreLast) || questionPoliteEndings.contains(last) {
            let hasInterrogative = zip(rawTokens, tokens).contains {
                isInterrogativeToken(raw: $0.0, folded: $0.1, accentedClause: hasAccentsInClause)
            }
            if hasInterrogative {
                return true
            }
        }
        if hasAccentsInClause && (coreJoined.hasSuffix("đúng chứ") || coreJoined.hasSuffix("phải chứ")
            || coreJoined.hasSuffix("thật à") || coreJoined.hasSuffix("thật hả")
            || coreJoined.hasSuffix("vậy à") || coreJoined.hasSuffix("thế à")) {
            return true
        }
        if coreJoined.hasSuffix("dung chu") || coreJoined.hasSuffix("phai chu")
            || coreJoined.hasSuffix("that a") || coreJoined.hasSuffix("that ha")
            || coreJoined.hasSuffix("vay a") || coreJoined.hasSuffix("the a")
            || coreJoined.hasSuffix("sao co") || coreJoined.hasSuffix("gi co")
            || coreJoined.hasSuffix("dau co") || coreJoined.hasSuffix("ai co") {
            // Avoid false positives for unaccented `"that a"` only when accented clause had `"thật à"` above
            if hasAccentsInClause {
                if rawTokens[coreEnd - 1] == "à" || rawTokens[coreEnd - 1] == "hả"
                    || rawTokens[coreEnd - 1] == "chứ" || rawTokens[coreEnd - 1] == "cơ" {
                    return true
                }
            } else {
                return true
            }
        }

        // 6. Multi-word Vietnamese question phrases anywhere in the clause.
        for phrase in questionPhrases where containsPhrase(joined, phrase) {
            return true
        }

        // 7. Alternative / choice questions (`A hay B` / `A hay là B`).
        if isChoiceQuestion(rawTokens: rawTokens, tokens: tokens, coreEnd: coreEnd, accented: hasAccentsInClause) {
            return true
        }

        // 8. Direct interrogative words inside short clauses (<= 12 words).
        if tokens.count <= 12 {
            if hasAccentsInClause {
                if rawTokens.contains("đâu") || rawTokens.contains("gì") || coreRawLast == "nào" {
                    return true
                }
            } else {
                if tokens.contains("gi") || coreLast == "nao" {
                    return true
                }
            }
            if coreLast == "ai" {
                return true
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

    private static let vocativeAndPoliteTails: Set<String> = [
        "a", "oi", "nhe", "nha", "ban", "anh", "chi", "em", "bac", "co", "chu", "thay", "cau",
    ]

    private static let accentedQuestionEndingParticles: Set<String> = [
        "nhỉ", "hả", "hử", "chăng", "chứ", "à",
    ]

    private static let unaccentedQuestionEndingParticles: Set<String> = [
        "nhi", "ha", "hu", "chang",
    ]

    private static let nonQuestionPrev: Set<String> = [
        "toi", "minh", "em", "anh", "chi", "no", "ho", "cung", "deu", "van", "tuyet",
    ]

    private static let approxMayNouns: Set<String> = [
        "hom", "ngay", "tuan", "thang", "nam", "lan", "ban", "anh", "chi", "dua", "nguoi", "cai",
    ]

    private static let nonQuestionPhrases: [String] = [
        "khong sao", "khong co gi", "khong dau", "khong gi", "khong lam sao",
        "khong can gi", "chang sao", "cha sao", "chua sao", "chang co gi", "cha co gi",
        "co gi dau", "ai cung", "ai nay", "gi cung duoc", "dau cung duoc",
        "sao cung duoc", "nao cung duoc", "di dau cung", "o dau cung", "lam gi cung",
        "bat ke", "bat cu", "mien sao", "dieu gi do", "cai gi do", "o dau do",
        "noi dau do", "can gi cu", "co gi cu", "muon gi cu", "lam gi cu",
        "khong he", "chua tung",
    ]

    private static let indirectUncertaintyOpeners: [String] = [
        "toi khong biet", "minh khong biet", "em khong biet", "anh khong biet", "chi khong biet",
        "khong biet", "chua biet", "khong ro", "chua ro", "khong hieu", "chua hieu",
        "khong nho", "khong chac", "toi khong ro", "minh khong ro", "minh chua ro",
    ]

    private static let questionOpeners: [String] = [
        "cho minh hoi", "cho em hoi", "cho toi hoi", "cho anh hoi", "cho chi hoi",
        "xin hoi", "ban cho hoi", "anh cho em hoi", "chi cho em hoi", "cho hoi",
        "hoi chut", "hoi ti", "lieu co", "chang le", "le nao", "co phai",
    ]

    private static let questionPoliteEndings: Set<String> = [
        "vay", "the", "day", "nhi", "nha", "nhe", "a", "oi", "roi", "ta", "co",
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

    private static func startsWithIndirectUncertainty(_ joined: String) -> Bool {
        indirectUncertaintyOpeners.contains { joined == $0 || joined.hasPrefix($0 + " ") }
    }

    private static func isIndefiniteOrConcessiveStatement(
        rawTokens: [String],
        tokens: [String],
        joined: String,
        accented: Bool
    ) -> Bool {
        // `gì cũng`, `đâu cũng`, `nào cũng`, `sao cũng`
        for i in 0..<(tokens.count - 1) {
            let cur = tokens[i]
            let next = tokens[i + 1]
            if next == "cung" && (cur == "gi" || cur == "dau" || cur == "nao" || cur == "sao" || cur == "ai") {
                if !accented || rawTokens[i] == "gì" || rawTokens[i] == "đâu"
                    || rawTokens[i] == "nào" || rawTokens[i] == "sao" || rawTokens[i] == "ai" {
                    return true
                }
            }
        }
        // `dù ... thế nào / ra sao / bao nhiêu / ở đâu`
        if tokens.contains("du"),
           containsPhrase(joined, "the nao") || containsPhrase(joined, "ra sao")
            || containsPhrase(joined, "bao nhieu") || containsPhrase(joined, "o dau") {
            if !accented || rawTokens.contains("dù") {
                return true
            }
        }
        // `khi nào / bao giờ / lúc nào ... thì ...`
        if (containsPhrase(joined, "khi nao") || containsPhrase(joined, "bao gio")
            || containsPhrase(joined, "luc nao") || containsPhrase(joined, "o dau")),
           tokens.contains("thi") {
            if !accented || rawTokens.contains("thì") {
                return true
            }
        }
        return false
    }

    private static let choicePrevReject: Set<String> = [
        "rat", "kha", "qua", "that", "cung", "van", "thuong", "khong", "chang", "cha",
        "moi", "cuc", "sieu", "bai", "phim", "sach", "truyen", "nhac", "cau", "y",
        "tuong", "noi", "viet", "hat", "ve", "choi", "hoac",
    ]

    private static let choiceNextReject: Set<String> = [
        "qua", "lam", "that", "tuyet", "ho", "di", "gap", "bi", "quen", "dung",
        "xem", "nghe", "noi", "an", "uong", "ngu", "ngoi", "den", "ve", "mac", "phai",
        "co", "duoc", "nhung", "ma", "va", "nen", "vi", "khi", "luc", "o", "trong", "tren",
        "ke", "doc", "viet", "giup", "hoi", "lo",
    ]

    private static func isChoiceQuestion(
        rawTokens: [String],
        tokens: [String],
        coreEnd: Int,
        accented: Bool
    ) -> Bool {
        guard (3...14).contains(coreEnd) else { return false }
        for i in 1..<(coreEnd - 1) {
            if accented {
                guard rawTokens[i] == "hay" else { continue }
            } else {
                guard tokens[i] == "hay" else { continue }
            }
            let prev = tokens[i - 1]
            let next = tokens[i + 1]
            // Explicit `"hay là"` is a strong choice-question marker (unless preceded by `"hoặc"`).
            if next == "la" && (!accented || rawTokens[i + 1] == "là") {
                if prev != "hoac" && i + 2 < coreEnd {
                    return true
                }
                continue
            }
            if choicePrevReject.contains(prev) || choiceNextReject.contains(next) {
                continue
            }
            return true
        }
        return false
    }

    private static let questionPhrases: [String] = [
        "bao nhieu", "gia bao nhieu", "bao nhieu tien", "bao lau", "mat bao lau",
        "bao gio", "may gio", "tai sao", "vi sao", "tai vi sao", "vi ly do gi",
        "nhu the nao", "the nao", "ra sao", "o dau", "o cho nao", "khi nao",
        "luc nao", "hom nao", "ngay nao", "chung nao", "lam sao", "cach nao", "kieu gi",
        "co phai", "phai khong", "duoc khong", "dung khong", "on khong", "tien khong",
        "ranh khong", "kip khong", "can khong", "thich khong", "biet khong", "nho khong",
        "chac khong", "hay khong", "hay chua", "xong chua", "duoc chua", "on chua",
        "ve chua", "den chua", "co gi", "lam gi", "cai gi", "chuyen gi",
        "viec gi", "van de gi", "ai vay", "ai the", "ai day", "ai do", "cua ai", "voi ai",
        "di dau", "tu dau", "den dau", "toi dau", "cai nao", "ben nao", "nguoi nao", "cho nao",
        "that sao", "the sao", "vay sao", "sao vay", "sao the", "sao lai", "sao khong",
        "sao chua", "sao roi", "sao co", "gi co", "dau co", "ai co",
    ]

    private static let commaConnectors: [String] = [
        "tuy nhien", "vi vay", "do do", "ngoai ra", "mat khac", "ben canh do",
        "dac biet la", "vi du nhu", "noi chung", "nhung ma", "nguoc lai", "hon nua",
        "dong thoi", "cho nen", "the nhung", "mac du",
        "boi vi", "truoc het", "sau do", "cuoi cung", "thuc te la",
        "noi cach khac", "tom lai", "nhin chung",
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
