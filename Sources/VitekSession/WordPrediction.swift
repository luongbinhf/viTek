import VitekEngine

public struct WordCandidate: Sendable, Equatable {
    public enum Source: String, Sendable { case dictionary, phrase, identifier, keyword, system, emoji, calculation, correction }
    public let text: String
    public let source: Source
    public let score: Int
    public let appendsSpace: Bool
    /// When set, accepting this candidate replaces this many UTF-16 code units immediately before
    /// the caret (used for inline `=expr` calculator results, `:emoji` shortcodes, and homophone fixes).
    public let replacementUTF16Length: Int?
    /// Exact text expected immediately before the caret when `replacementUTF16Length` is used,
    /// allowing hosts to verify context before replacing.
    public let expectedReplacedSuffix: String?
    public var insertion: String { text + (appendsSpace ? " " : "") }

    public init(
        text: String,
        source: Source,
        score: Int,
        appendsSpace: Bool,
        replacementUTF16Length: Int? = nil,
        expectedReplacedSuffix: String? = nil
    ) {
        self.text = text
        self.source = source
        self.score = score
        self.appendsSpace = appendsSpace
        self.replacementUTF16Length = replacementUTF16Length
        self.expectedReplacedSuffix = expectedReplacedSuffix
    }
}

/// Non-intrusive Vietnamese homophone spelling suggestions for high-frequency confusions.
public enum HomophoneHints {
    public static let allPairs: [String: String] = pairs

    private static let pairs: [String: String] = [
        "sử lý": "xử lý",
        "xúc tích": "súc tích",
        "bổ xung": "bổ sung",
        "chính sác": "chính xác",
        "sác suất": "xác suất",
        "xác xuất": "xác suất",
        "chuẩn đoán": "chẩn đoán",
        "chau chuốt": "trau chuốt",
        "sát nhập": "sáp nhập",
        "suất sắc": "xuất sắc",
        "xơ suất": "sơ suất",
        "sơ xuất": "sơ suất",
        "tựu chung": "tựu trung",
        "chường hợp": "trường hợp",
        "kết suất": "kết xuất",
        "xắp xếp": "sắp xếp",
        "sắp sếp": "sắp xếp",
        "lãng mạng": "lãng mạn",
        "trí mạng": "chí mạng",
        "sáng lạng": "sáng lạn",
        "xán lạng": "sáng lạn",
        "khắc khe": "khắt khe",
        "suôn sẽ": "suôn sẻ",
        "xôn sao": "xôn xao",
        "đọc giả": "độc giả",
        "chuyền thuyết": "truyền thuyết",
        "phát triễn": "phát triển",
        "nghiêm ngặc": "nghiêm ngặt",
        "dành giật": "giành giật",
        "giành dụm": "dành dụm",
        "thăm quan": "tham quan",
        "chỉnh chu": "chỉn chu",
        "dư giả": "dư dả",
        "bàn hoàng": "bàng hoàng",
        "dành mạch": "rành mạch",
        "vô hình chung": "vô hình trung",
        "xung sướng": "sung sướng",
        "cọ sát": "cọ xát",
        "súc phạm": "xúc phạm",
        "dục dịch": "rục rịch",
        "chậm chễ": "chậm trễ",
        "đường xá": "đường sá",
        "chăn trở": "trăn trở",
        "dục dã": "giục giã",
        "sứng đáng": "xứng đáng",
        "chia sẽ": "chia sẻ",
        "sây dựng": "xây dựng",
        "kiểm xuát": "kiểm soát",
        "xác nhập": "sáp nhập",
        "sát xuất": "xác suất",
    ]

    /// Returns a replacement candidate when the trailing 2-word phrase in `text` (with or without
    /// a single trailing space) matches a common Vietnamese homophone misspelling.
    public static func match(in text: String) -> (correction: String, utf16Length: Int, trailingSpace: Bool, matchedSuffix: String)? {
        guard !text.isEmpty else { return nil }
        let trailingSpace = text.hasSuffix(" ")
        let core = trailingSpace ? text.dropLast() : text[...]
        guard let lastChar = core.last, lastChar.isLetter else { return nil }

        // Extract the last two letter-only words separated by a single space.
        var idx = core.endIndex
        while idx > core.startIndex {
            let prev = core.index(before: idx)
            if core[prev].isLetter { idx = prev } else { break }
        }
        let word2Start = idx
        guard word2Start > core.startIndex else { return nil }
        let spaceIdx = core.index(before: word2Start)
        guard core[spaceIdx] == " " else { return nil }
        var w1Start = spaceIdx
        while w1Start > core.startIndex {
            let prev = core.index(before: w1Start)
            if core[prev].isLetter { w1Start = prev } else { break }
        }
        guard w1Start < spaceIdx else { return nil }
        // Ensure word1 begins at a word boundary.
        if w1Start > core.startIndex {
            let beforeW1 = core[core.index(before: w1Start)]
            if beforeW1.isLetter || beforeW1.isNumber { return nil }
        }

        let slice = core[w1Start..<core.endIndex]
        let sliceStr = String(slice)
        let lower = TextConverter.lowercaseVietnamese(sliceStr)
        guard let fixed = pairs[lower], fixed != lower else { return nil }
        let formatted: String
        let isAllUpper = sliceStr.count > 1
            && sliceStr == TextConverter.uppercaseVietnamese(sliceStr)
            && sliceStr != lower
        if isAllUpper {
            formatted = TextConverter.uppercaseVietnamese(fixed)
        } else if let first = sliceStr.first, first.isUppercase {
            formatted = TextConverter.uppercaseVietnamese(String(fixed.prefix(1))) + fixed.dropFirst()
        } else {
            formatted = fixed
        }
        let matchedSuffix = trailingSpace ? sliceStr + " " : sliceStr
        return (formatted, matchedSuffix.utf16.count, trailingSpace, matchedSuffix)
    }
}

/// Local, deterministic completion. The host retains ownership of focus/caret validation.
public enum WordPrediction {
    public enum Mode: Sendable { case automatic, prose, code }
    public enum Policy: Sendable { case prose, code, suppressed }
    public static let contextLimit = 512

    public static func policy(context: String, prefix: String, mode: Mode = .automatic) -> Policy {
        guard prefix.count <= 80, Terminology.prefixLength(context: context, prefix: prefix) != nil else { return .suppressed }
        let bounded = String(context.suffix(contextLimit))
        let before = String(bounded.dropLast(prefix.count))
        return resolvePolicy(bounded: bounded[...], before: before, prefix: prefix, mode: mode)
    }

    private static func resolvePolicy(bounded: Substring, before: String, prefix: String, mode: Mode) -> Policy {
        // Do not offer a replacement for the tail of a different token or identifier.
        if let last = before.last, last.isLetter || last.isNumber || last == "_" || last == "$" { return .suppressed }
        let token = trailingNonWhitespaceToken(in: bounded) ?? ""
        if token.contains("://") || token.contains("@") || (token.hasPrefix("/") && !token.hasPrefix("//")) ||
            token.hasPrefix("./") || token.hasPrefix("../") || token.hasPrefix("~/") || token.contains("\\") {
            return .suppressed
        }
        let code = CodeCompletion.inspect(before)
        if mode == .code { return code.insideText ? .suppressed : .code }
        if mode == .automatic, code.hasCode, !code.insideText { return .code }
        // Member access is not a Vietnamese word boundary, even for an unknown receiver.
        guard before.isEmpty || before.last?.isWhitespace == true || "([{\"'“‘".contains(before.last!) else { return .suppressed }
        return .prose
    }

    public static func suggest(context: String, prefix: String, mode: Mode = .automatic,
                               domain: VocabularyDomain? = nil, lexicon: PredictionLexicon = .standard,
                               personal: PersonalFrequency? = nil,
                               systemCandidates: [String] = [],
                               shortcuts: Shortcuts? = nil,
                               rawPrefix: String? = nil,
                               limit: Int = 5) -> [WordCandidate] {
        guard limit > 0 else { return [] }
        guard prefix.count <= 80, Terminology.prefixLength(context: context, prefix: prefix) != nil else { return [] }
        let bounded = context.suffix(contextLimit)

        // 1. Utility tokens (inline calculator `=45k*12`, colon emoji shortcodes `:cuoi`).
        // Never activate in explicit `.code` mode or when `prefix` doesn't match the trailing token.
        if mode != .code,
           let trailingToken = trailingNonWhitespaceToken(in: bounded),
           prefix.isEmpty || trailingToken.hasSuffix(prefix) {
            let tokenStr = String(trailingToken)
            if tokenStr.hasPrefix("="),
               let result = InlineCalculator.evaluate(tokenStr) {
                var calcCandidates = [WordCandidate(
                    text: result,
                    source: .calculation,
                    score: 2_500,
                    appendsSpace: false,
                    replacementUTF16Length: tokenStr.utf16.count,
                    expectedReplacedSuffix: tokenStr
                )]
                if limit >= 2, let spelled = VietnameseNumbers.spellOut(result), spelled.count <= 80 {
                    calcCandidates.append(WordCandidate(
                        text: spelled,
                        source: .calculation,
                        score: 2_450,
                        appendsSpace: false,
                        replacementUTF16Length: tokenStr.utf16.count,
                        expectedReplacedSuffix: tokenStr
                    ))
                }
                return calcCandidates
            }
            if tokenStr.hasPrefix(":"), !tokenStr.contains("://") {
                let emojis = EmojiSuggestions.shortcodeMatches(for: tokenStr, limit: limit)
                if !emojis.isEmpty {
                    let replaceLen = tokenStr.utf16.count
                    return emojis.enumerated().map { idx, emoji in
                        WordCandidate(
                            text: emoji,
                            source: .emoji,
                            score: 2_300 - idx,
                            appendsSpace: true,
                            replacementUTF16Length: replaceLen,
                            expectedReplacedSuffix: tokenStr
                        )
                    }
                }
            }
        }

        let before = String(bounded.dropLast(prefix.count))
        let activePolicy = resolvePolicy(bounded: bounded, before: before, prefix: prefix, mode: mode)
        let candidates: [WordCandidate]
        var foldedSentenceTokens: [String] = []
        switch activePolicy {
        case .suppressed: return []
        case .code: candidates = CodeCompletion.candidates(before: before, prefix: prefix)
        case .prose:
            let previous = proseWords(before[...])
            foldedSentenceTokens = SemanticRanker.extractFoldedSentenceTokens(from: before, limit: 20)
            let effectiveDomain = domain ?? SemanticRanker.inferDomain(fromFoldedTokens: foldedSentenceTokens)
            let lowerPrefix = prefix.lowercased()
            let capitalise = prefix.first?.isUppercase == true
            let uppercase = prefix.count > 1 && prefix != lowerPrefix && prefix == prefix.uppercased()
            let personalMatches = personal?.matches(before: previous, prefix: prefix, limit: limit) ?? []
            let local = lexicon.matches(before: previous, prefix: prefix, domain: effectiveDomain).compactMap { match -> WordCandidate? in
                guard let text = Suggestions.formatMatch(match.text, prefix: prefix, lowerPrefix: lowerPrefix,
                                                         capitalise: capitalise, uppercase: uppercase) else { return nil }
                return WordCandidate(text: text, source: match.source, score: match.score, appendsSpace: true)
            }
            let emoji: [WordCandidate]
            if let matched = EmojiSuggestions.match(before: previous, prefix: prefix) {
                emoji = [WordCandidate(text: matched, source: .emoji, score: -100, appendsSpace: true)]
            } else {
                emoji = []
            }
            // Only emit homophone phrase replacements at word boundaries (`prefix.isEmpty`) so
            // mid-word composition (`lý` inside `cần sử lý`) still gets normal completions.
            let homophoneHint: [WordCandidate]
            if prefix.isEmpty, let fix = HomophoneHints.match(in: String(bounded)) {
                homophoneHint = [WordCandidate(
                    text: fix.correction,
                    source: .correction,
                    score: 2_100,
                    appendsSpace: fix.trailingSpace,
                    replacementUTF16Length: fix.utf16Length,
                    expectedReplacedSuffix: fix.matchedSuffix
                )]
            } else {
                homophoneHint = []
            }
            let shortcutMatches: [WordCandidate] = prefix.isEmpty ? [] :
                (shortcuts?.candidateExpansions(forPrefix: prefix, rawPrefix: rawPrefix, limit: 2) ?? []).enumerated().map {
                    WordCandidate(text: $0.element, source: .phrase, score: 2_400 - $0.offset, appendsSpace: true)
                }
            // Teencode options surface as ordinary non-suppressing suggestions; they never
            // auto-replace at Space and never displace higher-scored dictionary/personal matches.
            let teencodeMatches: [WordCandidate] = prefix.isEmpty ? [] :
                TeencodeNormalizer.suggestions(forPrefix: prefix, limit: 2).enumerated().map {
                    WordCandidate(text: $0.element, source: .correction, score: 850 - $0.offset, appendsSpace: true)
                }
            // Once a phrase or shortcut completes the typed prefix, unrelated dictionary entries
            // and system spellings should not fill the remaining slots in the bar.
            let phrases = shortcutMatches + homophoneHint + (personalMatches + local).filter { $0.source == .phrase }
            if !phrases.isEmpty {
                candidates = phrases + (prefix.isEmpty ? emoji : [])
            } else {
                let system = (prefix.count < 2 ? [] : Suggestions.prepare(systemCandidates, prefix: prefix, limit: 32)).enumerated().map {
                    WordCandidate(text: $0.element, source: .system, score: -$0.offset - 1, appendsSpace: true)
                }
                candidates = personalMatches + local + teencodeMatches + system + emoji
            }
        }
        var seen = Set<String>()
        let deduplicated = candidates.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.text < $1.text
        }.filter {
            // Prose is case-insensitive; identifiers differing only in case are distinct.
            seen.insert($0.appendsSpace ? $0.text.lowercased() : $0.text).inserted
        }
        let reranked = (activePolicy == .prose)
            ? SemanticRanker.rerank(deduplicated, foldedBeforeTokens: foldedSentenceTokens)
            : deduplicated
        return Array(reranked.prefix(min(limit, 32)))
    }

    public static func words(context: String, prefix: String, limit: Int = 5) -> [String] {
        suggest(context: context, prefix: prefix, limit: limit).map(\.text)
    }

    /// Only contiguous words in the current sentence. Punctuation is a hard phrase boundary.
    static func proseWords(_ before: Substring) -> [String] {
        var start = before.endIndex
        while start > before.startIndex {
            let prev = before.index(before: start)
            let ch = before[prev]
            guard !ch.isNewline && (ch.isLetter || ch.isWhitespace) else { break }
            start = prev
        }
        let slice = before[start...]
        guard !slice.isEmpty else { return [] }
        return slice.split(whereSeparator: \.isWhitespace).suffix(5).map { $0.lowercased() }
    }

    private static func trailingNonWhitespaceToken(in text: Substring) -> Substring? {
        guard let last = text.last, !last.isWhitespace, !last.isNewline else { return nil }
        var start = text.endIndex
        while start > text.startIndex {
            let prev = text.index(before: start)
            if text[prev].isWhitespace || text[prev].isNewline { break }
            start = prev
        }
        let token = text[start...]
        return token.isEmpty ? nil : token
    }
}
