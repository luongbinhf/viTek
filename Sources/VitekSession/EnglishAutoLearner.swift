import VitekEngine

/// Pure-Swift, zero-Foundation tracker that learns English / technical words automatically
/// when the user repeatedly presses `Esc` to restore raw ASCII keys from Vietnamese composition
/// (e.g. `loom` → `lôm` + `Esc` → `loom`).
public struct EnglishAutoLearner: Sendable, Equatable {
    public static let defaultThreshold = 2
    public static let maxTrackedWords = 120

    public private(set) var undoCounts: [String: Int]
    public let threshold: Int

    public init(undoCounts: [String: Int] = [:], threshold: Int = Self.defaultThreshold) {
        self.undoCounts = undoCounts
        self.threshold = max(1, threshold)
        prune()
    }

    /// Records an `Esc` raw-key restore event. Returns the lowercased word once its undo count
    /// reaches `threshold` so the host can promote it into `customEnglishWords` automatically.
    @discardableResult
    public mutating func recordEscapeUndo(
        rawKeys: String,
        composed: String,
        existingCustomWords: Set<String> = []
    ) -> String? {
        guard Self.isLearnable(rawKeys: rawKeys, composed: composed) else { return nil }
        let lower = rawKeys.lowercased()
        guard !EnglishWords.contains(lower), !existingCustomWords.contains(lower) else {
            undoCounts.removeValue(forKey: lower)
            return nil
        }
        let nextCount = (undoCounts[lower] ?? 0) + 1
        if nextCount >= threshold {
            undoCounts.removeValue(forKey: lower)
            return lower
        }
        undoCounts[lower] = nextCount
        if undoCounts.count > Self.maxTrackedWords {
            prune()
        }
        return nil
    }

    public mutating func reset() {
        undoCounts.removeAll()
    }

    private mutating func prune() {
        guard undoCounts.count > Self.maxTrackedWords else { return }
        let kept = undoCounts.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }.prefix(Self.maxTrackedWords)
        undoCounts = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    private static func isLearnable(rawKeys: String, composed: String) -> Bool {
        guard rawKeys.count >= 3, rawKeys.count <= 24 else { return false }
        // Never promote sequences that collapse to a single Vietnamese glyph (`dd`→`đ`, `uw`→`ư`, `uws`→`ứ`).
        guard composed.count >= 2 else { return false }
        let lower = rawKeys.lowercased()
        guard lower != composed.lowercased() else { return false }
        var hasVowel = false
        var distinct = Set<UInt32>()
        for scalar in lower.unicodeScalars {
            let v = scalar.value
            guard (0x61...0x7A).contains(v) else { return false }
            distinct.insert(v)
            if v == 0x61 || v == 0x65 || v == 0x69 || v == 0x6F || v == 0x75 || v == 0x79 {
                hasVowel = true
            }
        }
        guard hasVowel, distinct.count >= 2 else { return false }
        return true
    }
}
