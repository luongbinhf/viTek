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
        let remaining: [String]
        let text: String
        let domain: VocabularyDomain
        let priority: Int
    }
    struct Match {
        let text: String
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
                let word = Word(text: part, lowercased: lower, domain: entry.domain, priority: entry.priority)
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
                        remaining: remainingSlice,
                        text: joined,
                        domain: entry.domain,
                        priority: entry.priority
                    )
                    phraseEdges[Spelling.lookupKey(parts[split - 1]), default: []].append(edge)
                }
            }
        }
        // Dictionary iteration order must not affect ties or the visible bar.
        for word in unique.values.sorted(by: { $0.text < $1.text }) {
            let key = Spelling.lookupKey(word.text)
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
        wordCount = Set(unique.values.map { $0.text.lowercased() }).count
    }

    public func containsExactWord(_ word: String) -> Bool {
        exactWords.contains(word.lowercased())
    }

    func matches(before: [String], prefix: String, domain: VocabularyDomain?, completePhrases: Bool = false) -> [Match] {
        var matches: [Match] = []
        var inferredDomains = Set<VocabularyDomain>()
        var bestLength = 0
        if let last = before.last {
            let lastKey = Spelling.lookupKey(last)
            for edge in continuations[lastKey] ?? [] {
                guard before.count >= edge.before.count,
                      zip(before.suffix(edge.before.count), edge.before).allSatisfy({ typed, expected in
                          typed.count == expected.count && Spelling.word(expected, continues: typed)
                      }), Spelling.word(edge.next.text, continues: prefix) else { continue }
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
                matches.append(Match(text: edge.next.text,
                                     score: edge.before.count * 10_000 + edge.next.priority,
                                     source: .phrase))
            }

            if completePhrases {
                var bestPhraseLen = 0
                var phraseMatches: [Match] = []
                for pEdge in phraseContinuations[lastKey] ?? [] {
                    guard before.count >= pEdge.before.count,
                          zip(before.suffix(pEdge.before.count), pEdge.before).allSatisfy({ typed, expected in
                              typed.count == expected.count && Spelling.word(expected, continues: typed)
                          }) else { continue }
                    if prefix.isEmpty {
                        // With empty prefix after a 1-word context, only fire for strong multi-word anchors
                        // (>= 2 preceding words) or exact accented general/domain matches.
                        if pEdge.before.count == 1 {
                            guard last == pEdge.lastBeforeLower,
                                  before.count == 1 || pEdge.domain == .general || pEdge.domain == domain
                            else { continue }
                        }
                    } else {
                        guard Spelling.word(pEdge.remaining[0], continues: prefix) else { continue }
                    }
                    guard pEdge.before.count >= bestPhraseLen else { continue }
                    if pEdge.before.count > bestPhraseLen {
                        phraseMatches.removeAll(keepingCapacity: true)
                        bestPhraseLen = pEdge.before.count
                    }
                    inferredDomains.insert(pEdge.domain)
                    phraseMatches.append(Match(
                        text: pEdge.text,
                        score: pEdge.before.count * 10_000 + pEdge.priority + 300,
                        source: .phrase
                    ))
                }
                matches.append(contentsOf: phraseMatches)
            }
        }
        // One letter without a phrase anchor is too ambiguous; no random next-word fallback.
        if prefix.count >= 2 {
            let bucket = String(Spelling.lookupKey(prefix).prefix(3))
            for word in prefixes[bucket] ?? [] where Spelling.word(word.text, continues: prefix) {
                let domainBoost = domain == word.domain || inferredDomains.contains(word.domain) ? 500 : 0
                matches.append(Match(text: word.text, score: word.priority + domainBoost, source: .dictionary))
            }
        }
        return matches
    }
}
