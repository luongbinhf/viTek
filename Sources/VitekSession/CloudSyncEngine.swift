import VitekEngine

/// Pure-Swift, platform-agnostic synchronization engine for iCloud Key-Value Store (`NSUbiquitousKeyValueStore`).
/// Solves deletion resurrection (authoritative lists on pull), clock skew (monotonic revisions + device ID),
/// opt-out cleanup (explicit key removals when sub-toggles turn off), and KVS 1 MB quota safety.
public struct CloudSyncEngine: Sendable {
    public static let maxShortcuts = 300
    public static let maxCustomWords = 500
    public static let maxEstimatedBytes = 512 * 1024

    public enum Key: String, Sendable, CaseIterable {
        case revision = "viTek.sync.revision"
        case originDevice = "viTek.sync.originDevice"
        case updatedAt = "viTek.sync.updatedAt"
        case toneStyle = "viTek.sync.toneStyle"
        case spellCheck = "viTek.sync.spellCheck"
        case restoreInvalidWords = "viTek.sync.restoreInvalidWords"
        case quickStartConsonants = "viTek.sync.quickStartConsonants"
        case quickEndConsonants = "viTek.sync.quickEndConsonants"
        case keepEnglishWords = "viTek.sync.keepEnglishWords"
        case smartTypoRecovery = "viTek.sync.smartTypoRecovery"
        case autoCapitalization = "viTek.sync.autoCapitalization"
        case doubleSpacePeriod = "viTek.sync.doubleSpacePeriod"
        case smartPunctuationSpacing = "viTek.sync.smartPunctuationSpacing"
        case autoNormalizeTeencode = "viTek.sync.autoNormalizeTeencode"
        case shortcutsEnabled = "viTek.sync.shortcutsEnabled"
        case shortcutsInEnglishMode = "viTek.sync.shortcutsInEnglishMode"
        case shortcuts = "viTek.sync.shortcuts"
        case customEnglishWords = "viTek.sync.customEnglishWords"
        case pinnedClipboard = "viTek.sync.pinnedClipboard"
        case recentClipboard = "viTek.sync.recentClipboard"
        case personalUnigrams = "viTek.sync.personalUnigrams"
        case personalBigrams = "viTek.sync.personalBigrams"
        case personalTrigrams = "viTek.sync.personalTrigrams"
    }

    public struct Snapshot: Sendable, Equatable {
        public var toneStyle: ToneStyle
        public var spellCheck: Bool
        public var restoreInvalidWords: Bool
        public var quickStartConsonants: Bool
        public var quickEndConsonants: Bool
        public var keepEnglishWords: Bool
        public var smartTypoRecovery: Bool
        public var autoCapitalization: Bool
        public var doubleSpacePeriod: Bool
        public var smartPunctuationSpacing: Bool
        public var autoNormalizeTeencode: Bool
        public var shortcutsEnabled: Bool
        public var shortcutsInEnglishMode: Bool
        public var shortcuts: [ShortcutEntry]
        public var customEnglishWords: [String]
        public var pinnedClipboard: [[String: String]]?
        public var recentClipboard: [[String: String]]?
        public var personalVocabulary: (unigrams: [String: Int], bigrams: [String: Int], trigrams: [String: Int])?

        public init(
            toneStyle: ToneStyle = .modern,
            spellCheck: Bool = true,
            restoreInvalidWords: Bool = true,
            quickStartConsonants: Bool = false,
            quickEndConsonants: Bool = false,
            keepEnglishWords: Bool = true,
            smartTypoRecovery: Bool = true,
            autoCapitalization: Bool = false,
            doubleSpacePeriod: Bool = false,
            smartPunctuationSpacing: Bool = false,
            autoNormalizeTeencode: Bool = false,
            shortcutsEnabled: Bool = true,
            shortcutsInEnglishMode: Bool = false,
            shortcuts: [ShortcutEntry] = [],
            customEnglishWords: [String] = [],
            pinnedClipboard: [[String: String]]? = nil,
            recentClipboard: [[String: String]]? = nil,
            personalVocabulary: (unigrams: [String: Int], bigrams: [String: Int], trigrams: [String: Int])? = nil
        ) {
            self.toneStyle = toneStyle
            self.spellCheck = spellCheck
            self.restoreInvalidWords = restoreInvalidWords
            self.quickStartConsonants = quickStartConsonants
            self.quickEndConsonants = quickEndConsonants
            self.keepEnglishWords = keepEnglishWords
            self.smartTypoRecovery = smartTypoRecovery
            self.autoCapitalization = autoCapitalization
            self.doubleSpacePeriod = doubleSpacePeriod
            self.smartPunctuationSpacing = smartPunctuationSpacing
            self.autoNormalizeTeencode = autoNormalizeTeencode
            self.shortcutsEnabled = shortcutsEnabled
            self.shortcutsInEnglishMode = shortcutsInEnglishMode
            self.shortcuts = shortcuts
            self.customEnglishWords = customEnglishWords
            self.pinnedClipboard = pinnedClipboard
            self.recentClipboard = recentClipboard
            self.personalVocabulary = personalVocabulary
        }

        public static func == (lhs: Snapshot, rhs: Snapshot) -> Bool {
            lhs.toneStyle == rhs.toneStyle
                && lhs.spellCheck == rhs.spellCheck
                && lhs.restoreInvalidWords == rhs.restoreInvalidWords
                && lhs.quickStartConsonants == rhs.quickStartConsonants
                && lhs.quickEndConsonants == rhs.quickEndConsonants
                && lhs.keepEnglishWords == rhs.keepEnglishWords
                && lhs.smartTypoRecovery == rhs.smartTypoRecovery
                && lhs.autoCapitalization == rhs.autoCapitalization
                && lhs.doubleSpacePeriod == rhs.doubleSpacePeriod
                && lhs.smartPunctuationSpacing == rhs.smartPunctuationSpacing
                && lhs.autoNormalizeTeencode == rhs.autoNormalizeTeencode
                && lhs.shortcutsEnabled == rhs.shortcutsEnabled
                && lhs.shortcutsInEnglishMode == rhs.shortcutsInEnglishMode
                && lhs.shortcuts == rhs.shortcuts
                && lhs.customEnglishWords == rhs.customEnglishWords
                && lhs.pinnedClipboard == rhs.pinnedClipboard
                && lhs.recentClipboard == rhs.recentClipboard
                && lhs.personalVocabulary?.unigrams == rhs.personalVocabulary?.unigrams
                && lhs.personalVocabulary?.bigrams == rhs.personalVocabulary?.bigrams
                && lhs.personalVocabulary?.trigrams == rhs.personalVocabulary?.trigrams
        }
    }

    public struct PushPlan: Sendable {
        public let nextRevision: Int
        public let shortcuts: [[String: String]]
        public let customEnglishWords: [String]
        public let removedKeys: [Key]
        public let estimatedBytes: Int
    }

    public let deviceID: String
    public private(set) var lastKnownRevision: Int = 0
    public private(set) var lastAppliedOrigin: String?

    public init(deviceID: String) {
        self.deviceID = deviceID
    }

    /// Resets sync cursor (e.g. on `NSUbiquitousKeyValueStoreAccountChange`) so the new account's
    /// snapshot is accepted even if its revision counter is lower than the previous account's.
    public mutating func resetForAccountChange() {
        lastKnownRevision = 0
        lastAppliedOrigin = nil
    }

    /// Prepares a quota-bounded push plan. Returns `nil` if estimated bytes exceed `maxEstimatedBytes`.
    public mutating func preparePush(
        snapshot: Snapshot,
        currentRemoteRevision: Int
    ) -> PushPlan? {
        let boundedShortcuts = snapshot.shortcuts.prefix(Self.maxShortcuts).map {
            ["abbreviation": String($0.abbreviation.prefix(64)), "expansion": String($0.expansion.prefix(1024))]
        }
        var seenWords = Set<String>()
        var boundedWords: [String] = []
        boundedWords.reserveCapacity(min(snapshot.customEnglishWords.count, Self.maxCustomWords))
        for raw in snapshot.customEnglishWords {
            let clean = String(raw.prefix(64))
            guard !clean.isEmpty, seenWords.insert(clean.lowercased()).inserted else { continue }
            boundedWords.append(clean)
            if boundedWords.count == Self.maxCustomWords { break }
        }

        var removed: [Key] = []
        if snapshot.pinnedClipboard == nil { removed.append(.pinnedClipboard) }
        if snapshot.recentClipboard == nil { removed.append(.recentClipboard) }
        if snapshot.personalVocabulary == nil {
            removed.append(contentsOf: [.personalUnigrams, .personalBigrams, .personalTrigrams])
        }

        let estimated = Self.estimateBytes(
            shortcuts: boundedShortcuts,
            words: boundedWords,
            pinned: snapshot.pinnedClipboard,
            recent: snapshot.recentClipboard,
            vocab: snapshot.personalVocabulary
        )
        guard estimated <= Self.maxEstimatedBytes else { return nil }

        let nextRev = max(lastKnownRevision, currentRemoteRevision) + 1
        lastKnownRevision = nextRev
        lastAppliedOrigin = deviceID
        return PushPlan(
            nextRevision: nextRev,
            shortcuts: boundedShortcuts,
            customEnglishWords: boundedWords,
            removedKeys: removed,
            estimatedBytes: estimated
        )
    }

    /// Decides whether an incoming remote revision should be applied (clock-skew-proof).
    public mutating func shouldApplyRemote(revision remoteRevision: Int, origin remoteOrigin: String?) -> Bool {
        guard remoteRevision > 0 else { return false }
        if remoteRevision < lastKnownRevision { return false }
        if remoteRevision == lastKnownRevision && remoteOrigin == deviceID { return false }
        if remoteRevision == lastKnownRevision && remoteOrigin == lastAppliedOrigin { return false }
        lastKnownRevision = remoteRevision
        lastAppliedOrigin = remoteOrigin
        return true
    }

    /// Authoritative remote list replacement with deduplication (prevents deleted items from resurrecting).
    public static func authoritativeWords(from remote: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        out.reserveCapacity(min(remote.count, maxCustomWords))
        for word in remote {
            let trimmed = String(word.prefix(64))
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            out.append(trimmed)
            if out.count == maxCustomWords { break }
        }
        return out
    }

    public static func authoritativeShortcuts(from remote: [[String: String]]) -> [ShortcutEntry] {
        var seen = Set<String>()
        var out: [ShortcutEntry] = []
        out.reserveCapacity(min(remote.count, maxShortcuts))
        for entry in remote {
            guard let abbr = entry["abbreviation"], !abbr.isEmpty,
                  let exp = entry["expansion"], !exp.isEmpty else { continue }
            if seen.insert(abbr.lowercased()).inserted {
                out.append(ShortcutEntry(abbreviation: abbr, expansion: exp))
                if out.count == maxShortcuts { break }
            }
        }
        return out
    }

    private static func estimateBytes(
        shortcuts: [[String: String]],
        words: [String],
        pinned: [[String: String]]?,
        recent: [[String: String]]?,
        vocab: (unigrams: [String: Int], bigrams: [String: Int], trigrams: [String: Int])?
    ) -> Int {
        var bytes = 512
        for entry in shortcuts {
            bytes += (entry["abbreviation"]?.utf8.count ?? 0) + (entry["expansion"]?.utf8.count ?? 0) + 32
        }
        for w in words { bytes += w.utf8.count + 8 }
        for list in [pinned, recent].compactMap({ $0 }) {
            for entry in list {
                for (k, v) in entry { bytes += k.utf8.count + v.utf8.count + 16 }
            }
        }
        if let vocab {
            for (k, _) in vocab.unigrams { bytes += k.utf8.count + 16 }
            for (k, _) in vocab.bigrams { bytes += k.utf8.count + 16 }
            for (k, _) in vocab.trigrams { bytes += k.utf8.count + 16 }
        }
        return bytes
    }
}
