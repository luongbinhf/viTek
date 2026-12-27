/// Pure-Swift, platform-agnostic per-touch state machine for multi-touch software keyboards.
/// Tracks each active finger independently by `touchID`, eliminating cross-finger key misrouting
/// during rapid two-thumb typing, supporting one-finger hold-drag-release accent strips without
/// double-typing the base key, and suppressing spurious release backspaces after key repeat.
public struct TouchInputRouter: Sendable {
    public struct Track: Sendable, Equatable {
        public let touchID: Int
        public let originKeyIndex: Int
        public var currentKeyIndex: Int
        public var startX: Double
        public var startY: Double
        public var flickCharacter: Character?
        public var accentVariants: [String]?
        public var selectedAccentIndex: Int?
        public var didTriggerRepeat: Bool
        public var suppressedCommit: Bool

        public init(touchID: Int, keyIndex: Int, startX: Double, startY: Double) {
            self.touchID = touchID
            self.originKeyIndex = keyIndex
            self.currentKeyIndex = keyIndex
            self.startX = startX
            self.startY = startY
            self.flickCharacter = nil
            self.accentVariants = nil
            self.selectedAccentIndex = nil
            self.didTriggerRepeat = false
            self.suppressedCommit = false
        }
    }

    public enum ReleaseResult: Sendable, Equatable {
        case commitKey(keyIndex: Int)
        case commitFlick(Character)
        case commitAccent(String)
        case suppressed
    }

    private var tracks: [Int: Track] = [:]

    public init() {}

    public var activeTouchCount: Int { tracks.count }

    public func track(for touchID: Int) -> Track? {
        tracks[touchID]
    }

    public mutating func begin(touchID: Int, keyIndex: Int, x: Double, y: Double) {
        tracks[touchID] = Track(touchID: touchID, keyIndex: keyIndex, startX: x, startY: y)
    }

    /// Updates slide target or flick character for a specific finger without touching other fingers.
    public mutating func updateSlide(touchID: Int, hoveredKeyIndex: Int?, flick: Character?) {
        guard var t = tracks[touchID] else { return }
        if t.accentVariants != nil { return }
        t.flickCharacter = flick
        if let hoveredKeyIndex {
            t.currentKeyIndex = hoveredKeyIndex
        }
        tracks[touchID] = t
    }

    /// Activates the accent strip for the finger holding `originKeyIndex`, suppressing the base key.
    @discardableResult
    public mutating func activateAccentStrip(forKeyIndex keyIndex: Int, variants: [String]) -> Int? {
        guard !variants.isEmpty else { return nil }
        guard let touchID = tracks.values.first(where: { $0.originKeyIndex == keyIndex && $0.accentVariants == nil })?.touchID else {
            return nil
        }
        tracks[touchID]?.accentVariants = variants
        tracks[touchID]?.selectedAccentIndex = 0
        tracks[touchID]?.flickCharacter = nil
        tracks[touchID]?.suppressedCommit = true
        return touchID
    }

    /// Updates the highlighted variant index as the user drags along the accent strip.
    public mutating func selectAccent(touchID: Int, variantIndex: Int?) {
        guard var t = tracks[touchID], let variants = t.accentVariants else { return }
        if let variantIndex, variants.indices.contains(variantIndex) {
            t.selectedAccentIndex = variantIndex
        } else {
            t.selectedAccentIndex = nil
        }
        tracks[touchID] = t
    }

    /// Marks the active touch on `keyIndex` as having fired key-repeat (e.g. Backspace),
    /// so releasing the finger will not fire an extra trailing backspace.
    public mutating func markDidRepeat(forKeyIndex keyIndex: Int) {
        for (id, var t) in tracks where t.originKeyIndex == keyIndex || t.currentKeyIndex == keyIndex {
            t.didTriggerRepeat = true
            t.suppressedCommit = true
            tracks[id] = t
        }
    }

    /// Marks any active accent-strip touch as consumed (e.g. when tapped by a second finger).
    public mutating func consumeActiveAccentStrips() {
        for (id, var t) in tracks where t.accentVariants != nil {
            t.accentVariants = nil
            t.selectedAccentIndex = nil
            t.suppressedCommit = true
            tracks[id] = t
        }
    }

    /// Ends tracking for `touchID` and returns the exact commit action for that finger only.
    public mutating func end(touchID: Int, insideOrigin: Bool) -> ReleaseResult {
        guard let t = tracks.removeValue(forKey: touchID) else {
            return .suppressed
        }
        if let variants = t.accentVariants {
            if let sel = t.selectedAccentIndex, variants.indices.contains(sel) {
                return .commitAccent(variants[sel])
            }
            return .suppressed
        }
        if t.didTriggerRepeat || t.suppressedCommit {
            return .suppressed
        }
        if let flick = t.flickCharacter {
            return .commitFlick(flick)
        }
        if insideOrigin || t.currentKeyIndex != t.originKeyIndex {
            return .commitKey(keyIndex: t.currentKeyIndex)
        }
        return .suppressed
    }

    public mutating func cancel(touchID: Int) {
        tracks.removeValue(forKey: touchID)
    }

    public mutating func cancelAll() {
        tracks.removeAll(keepingCapacity: true)
    }
}
