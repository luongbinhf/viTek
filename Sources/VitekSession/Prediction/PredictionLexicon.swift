import VitekEngine

public enum VocabularyDomain: String, Sendable, CaseIterable {
    case general, technology, business, education, health, science
}

/// Project-authored or caller-supplied vocabulary. Priority is editorial, not corpus frequency.
public struct VocabularyEntry: Sendable {
    public let text: String
    public let domain: VocabularyDomain
    public let priority: Int

    public init(_ text: String, domain: VocabularyDomain = .general, priority: Int = 100) {
        self.text = text
        self.domain = domain
        self.priority = min(1_000, max(0, priority))
    }
}

/// Immutable indices, built once and shared across fields. No user typing is retained.
/// A word bucket uses at most three folded letters; a context edge uses its last word.
public struct PredictionLexicon: Sendable {
    public static let standard = PredictionLexicon(entries: BuiltinVocabulary.entries)

    public static func forPacks(_ packs: Set<DomainVocabularyPack>) -> PredictionLexicon {
        let mask = DomainVocabularyPack.bitmask(for: packs)
        guard mask != 0 else { return standard }
        return PackLexiconCache.lexicon(for: mask)
    }

    private enum PackLexiconCache {
        private static func build(_ mask: UInt8) -> PredictionLexicon {
            let extra = DomainVocabularyPack.entries(for: DomainVocabularyPack.fromBitmask(mask))
            return PredictionLexicon(entries: BuiltinVocabulary.entries + extra)
        }

        private static let m1 = build(1)
        private static let m2 = build(2)
        private static let m3 = build(3)
        private static let m4 = build(4)
        private static let m5 = build(5)
        private static let m6 = build(6)
        private static let m7 = build(7)
        private static let m8 = build(8)
        private static let m9 = build(9)
        private static let m10 = build(10)
        private static let m11 = build(11)
        private static let m12 = build(12)
        private static let m13 = build(13)
        private static let m14 = build(14)
        private static let m15 = build(15)

        static func lexicon(for mask: UInt8) -> PredictionLexicon {
            switch mask & 0x0F {
            case 1: m1
            case 2: m2
            case 3: m3
            case 4: m4
            case 5: m5
            case 6: m6
            case 7: m7
            case 8: m8
            case 9: m9
            case 10: m10
            case 11: m11
            case 12: m12
            case 13: m13
            case 14: m14
            case 15: m15
            default: PredictionLexicon.standard
            }
        }
    }

    public let entryCount: Int
    public let rejectedEntryCount: Int
    public let wordCount: Int
    private let prefixes: [String: [Word]]
    private let continuations: [String: [Edge]]
    private let phraseContinuations: [String: [PhraseEdge]]
    private let exactWords: Set<String>

    private struct Word: Sendable {
        let text: String
        let lowercased: String
        let foldedKey: String
        let domain: VocabularyDomain
        let priority: Int
    }
    private struct Edge: Sendable {
        let before: [String]
        let lastBeforeLower: String
        let next: Word
    }
    private struct PhraseEdge: Sendable {
        let before: [String]
        let lastBeforeLower: String
        let firstRemaining: String
        let firstRemainingFoldedKey: String
        let text: String
        let lowercased: String
        let domain: VocabularyDomain
        let priority: Int
    }
    struct Match {
        let text: String
        let lowercased: String
        let score: Int
        let source: WordCandidate.Source
    }

    public init(entries: [VocabularyEntry]) {
        var prefixes: [String: [Word]] = [:]
        var edges: [String: [Edge]] = [:]
        var phraseEdges: [String: [PhraseEdge]] = [:]
        var unique: [String: Word] = [:]
        var exact: Set<String> = []
        var accepted = 0
        for entry in entries {
            // No control characters, multiline entries, hidden marks or unbounded phrases.
            let parts = entry.text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard entry.text.utf8.count <= 1_024, (1...8).contains(parts.count),
                  parts.allSatisfy(Suggestions.isToken) else { continue }
            accepted += 1
            for (index, part) in parts.enumerated() {
                let lower = part.lowercased()
                exact.insert(lower)
                let word = Word(
                    text: part,
                    lowercased: lower,
                    foldedKey: Spelling.lookupKey(part),
                    domain: entry.domain,
                    priority: entry.priority
                )
                let identity = entry.domain.rawValue + ":" + lower
                if unique[identity].map({ $0.priority < word.priority }) ?? true { unique[identity] = word }
                if index > 0 {
                    let prevSlice = parts[..<index].suffix(5).map { $0.lowercased() }
                    let edge = Edge(before: prevSlice, lastBeforeLower: prevSlice[prevSlice.count - 1], next: word)
                    edges[Spelling.lookupKey(parts[index - 1]), default: []].append(edge)
                }
            }
            // Index complete multi-word phrase continuations (remaining 2–3 words) for calm,
            // whole-phrase suggestions when `completePhrases: true`.
            if (3...6).contains(parts.count) {
                for split in 1..<(parts.count - 1) {
                    let remCount = parts.count - split
                    guard (2...3).contains(remCount) else { continue }
                    let prevSlice = parts[..<split].suffix(3).map { $0.lowercased() }
                    let remainingSlice = Array(parts[split...])
                    let joined = remainingSlice.joined(separator: " ")
                    let edge = PhraseEdge(
                        before: prevSlice,
                        lastBeforeLower: prevSlice[prevSlice.count - 1],
                        firstRemaining: remainingSlice[0],
                        firstRemainingFoldedKey: Spelling.lookupKey(remainingSlice[0]),
                        text: joined,
                        lowercased: joined.lowercased(),
                        domain: entry.domain,
                        priority: entry.priority
                    )
                    phraseEdges[Spelling.lookupKey(parts[split - 1]), default: []].append(edge)
                }
            }
        }
        // Dictionary iteration order must not affect ties or the visible bar.
        for word in unique.values.sorted(by: { $0.text < $1.text }) {
            let key = word.foldedKey
            for length in 1...min(3, key.count) {
                prefixes[String(key.prefix(length)), default: []].append(word)
            }
        }
        self.prefixes = prefixes
        continuations = edges
        phraseContinuations = phraseEdges
        exactWords = exact
        entryCount = accepted
        rejectedEntryCount = entries.count - accepted
        wordCount = Set(unique.values.map { $0.lowercased }).count
    }

    public func containsExactWord(_ word: String) -> Bool {
        exactWords.contains(word.lowercased())
    }

    @inline(__always)
    func containsExactLowercasedWord(_ lower: String) -> Bool {
        exactWords.contains(lower)
    }

    @inline(__always)
    private static func contextMatches(before: [String], expected: [String]) -> Bool {
        let count = expected.count
        let offset = before.count - count
        if offset < 0 { return false }
        var i = 0
        while i < count {
            let typed = before[offset + i]
            let exp = expected[i]
            if typed != exp {
                guard typed.count == exp.count && Spelling.word(exp, continues: typed) else {
                    return false
                }
            }
            i += 1
        }
        return true
    }

    @inline(__always)
    private static func wordMatches(
        _ text: String,
        foldedKey: String,
        prefix: String,
        prefixFolded: String,
        prefixIsPlainASCII: Bool
    ) -> Bool {
        if prefix.isEmpty { return true }
        guard foldedKey.hasPrefix(prefixFolded) else { return false }
        if prefixIsPlainASCII { return true }
        return Spelling.word(text, continues: prefix)
    }

    func matches(before: [String], prefix: String, domain: VocabularyDomain?, completePhrases: Bool = false) -> [Match] {
        var matches: [Match] = []
        var inferredDomains = Set<VocabularyDomain>()
        var bestLength = 0
        let prefixFolded = prefix.isEmpty ? "" : Spelling.lookupKey(prefix)
        let prefixIsPlainASCII = prefix.isEmpty || prefix.utf8.allSatisfy { $0 < 128 }
        if let last = before.last {
            let lastKey = Spelling.lookupKey(last)
            if let edgeList = continuations[lastKey] {
                for edge in edgeList {
                    guard Self.contextMatches(before: before, expected: edge.before),
                          Self.wordMatches(
                              edge.next.text,
                              foldedKey: edge.next.foldedKey,
                              prefix: prefix,
                              prefixFolded: prefixFolded,
                              prefixIsPlainASCII: prefixIsPlainASCII
                          ) else { continue }
                    if prefix.isEmpty, edge.before.count == 1 {
                        // A complete preceding word has stronger evidence than an unaccented
                        // prefix. In running prose a lone specialist syllable is ambiguous.
                        guard last == edge.lastBeforeLower,
                              before.count == 1 || edge.next.domain == .general || edge.next.domain == domain
                        else { continue }
                    }
                    guard edge.before.count >= bestLength else { continue }
                    if edge.before.count > bestLength {
                        matches.removeAll(keepingCapacity: true)
                        inferredDomains.removeAll(keepingCapacity: true)
                        bestLength = edge.before.count
                    }
                    inferredDomains.insert(edge.next.domain)
                    matches.append(Match(
                        text: edge.next.text,
                        lowercased: edge.next.lowercased,
                        score: edge.before.count * 10_000 + edge.next.priority,
                        source: .phrase
                    ))
                }
            }

            if completePhrases, let phraseList = phraseContinuations[lastKey] {
                var bestPhraseLen = 0
                var phraseMatches: [Match] = []
                for pEdge in phraseList {
                    guard Self.contextMatches(before: before, expected: pEdge.before) else { continue }
                    if prefix.isEmpty {
                        // With empty prefix after a 1-word context, only fire for strong multi-word anchors
                        // (>= 2 preceding words) or exact accented general/domain matches.
                        if pEdge.before.count == 1 {
                            guard last == pEdge.lastBeforeLower,
                                  before.count == 1 || pEdge.domain == .general || pEdge.domain == domain
                            else { continue }
                        }
                    } else {
                        guard Self.wordMatches(
                            pEdge.firstRemaining,
                            foldedKey: pEdge.firstRemainingFoldedKey,
                            prefix: prefix,
                            prefixFolded: prefixFolded,
                            prefixIsPlainASCII: prefixIsPlainASCII
                        ) else { continue }
                    }
                    guard pEdge.before.count >= bestPhraseLen else { continue }
                    if pEdge.before.count > bestPhraseLen {
                        phraseMatches.removeAll(keepingCapacity: true)
                        bestPhraseLen = pEdge.before.count
                    }
                    inferredDomains.insert(pEdge.domain)
                    let phraseBonus = pEdge.before.count <= 2 ? 300 : -50
                    phraseMatches.append(Match(
                        text: pEdge.text,
                        lowercased: pEdge.lowercased,
                        score: pEdge.before.count * 10_000 + pEdge.priority + phraseBonus,
                        source: .phrase
                    ))
                }
                matches.append(contentsOf: phraseMatches)
            }
        }
        // One letter without a phrase anchor is too ambiguous; no random next-word fallback.
        if prefix.count >= 2 {
            let bucket = String(prefixFolded.prefix(3))
            if let bucketWords = prefixes[bucket] {
                for word in bucketWords where Self.wordMatches(
                    word.text,
                    foldedKey: word.foldedKey,
                    prefix: prefix,
                    prefixFolded: prefixFolded,
                    prefixIsPlainASCII: prefixIsPlainASCII
                ) {
                    let domainBoost = domain == word.domain || inferredDomains.contains(word.domain) ? 500 : 0
                    matches.append(Match(
                        text: word.text,
                        lowercased: word.lowercased,
                        score: word.priority + domainBoost,
                        source: .dictionary
                    ))
                }
            }
        }
        return matches
    }
}
