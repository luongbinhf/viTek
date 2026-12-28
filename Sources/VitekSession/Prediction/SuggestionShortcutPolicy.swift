/// Which primary key accepts the active suggestion when the suggestion bar is visible.
public enum SuggestionAcceptKey: String, Sendable, CaseIterable {
    /// 1-key `Tab` accepts the active suggestion (default, recommended).
    case tab
    /// `Tab` or `Space` accepts mid-word completions and inline utility tokens (`=calc`, `:emoji`);
    /// post-space next-word predictions stay on `Tab` to avoid colliding with double-space periods.
    case tabOrSpace
    /// Legacy `⌥Space` mode — leaves both `Tab` and `Space` 100% to the host application.
    case optionSpace
}

/// Pure-Swift, platform-agnostic key-routing policy for the suggestion bar.
/// Shared across macOS `VitekInputController` and tests without any Foundation dependency.
public enum SuggestionShortcutPolicy: Sendable {
    public enum Key: Equatable, Sendable {
        case tab
        case space
        case returnKey
        case escape
        case digit(Int)
        case charN
        case charP
        case other
    }

    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let shift = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let control = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public struct State: Equatable, Sendable {
        public var count: Int
        public var selectedIndex: Int
        public var didCycleSelection: Bool
        public var completing: Bool
        public var activeCandidate: WordCandidate?
        public var composingWithMarks: Bool

        public init(
            count: Int,
            selectedIndex: Int = 0,
            didCycleSelection: Bool = false,
            completing: Bool = false,
            activeCandidate: WordCandidate? = nil,
            composingWithMarks: Bool = false
        ) {
            self.count = count
            self.selectedIndex = selectedIndex
            self.didCycleSelection = didCycleSelection
            self.completing = completing
            self.activeCandidate = activeCandidate
            self.composingWithMarks = composingWithMarks
        }
    }

    public enum Decision: Equatable, Sendable {
        case accept(index: Int)
        case moveSelection(Int)
        case dismiss(consumeEvent: Bool)
        case passThrough
    }

    /// True when pressing plain `Space` should accept the active candidate.
    /// Intentionally excludes `.code` candidates and uncycled post-space next-word predictions
    /// so `doubleSpacePeriod` and intentional double spaces remain intact.
    public static func canAcceptWithSpace(mode: SuggestionAcceptKey, state: State) -> Bool {
        guard mode == .tabOrSpace, state.count > 0, let candidate = state.activeCandidate else {
            return false
        }
        guard candidate.source != .identifier && candidate.source != .keyword else {
            return false
        }
        if state.didCycleSelection {
            return true
        }
        let isInlineUtility = candidate.replacementUTF16Length != nil
            && !(candidate.expectedReplacedSuffix?.hasSuffix(" ") ?? false)
        if isInlineUtility {
            return true
        }
        return state.completing
    }

    /// Compact keycap badge displayed on the currently selected suggestion pill.
    public static func primaryKeyBadge(mode: SuggestionAcceptKey, state: State) -> String {
        switch mode {
        case .optionSpace:
            return "⌥␣"
        case .tab:
            return "⇥"
        case .tabOrSpace:
            return canAcceptWithSpace(mode: mode, state: state) ? "⇥/␣" : "⇥"
        }
    }

    public static func evaluate(
        key: Key,
        modifiers: Modifiers,
        mode: SuggestionAcceptKey,
        state: State
    ) -> Decision {
        guard state.count > 0 else { return .passThrough }
        let active = min(max(0, state.selectedIndex), state.count - 1)

        // Direct numeric pick: ⌥1..⌥5
        if modifiers == .option, case .digit(let idx) = key {
            return (0..<state.count).contains(idx) ? .accept(index: idx) : .passThrough
        }

        // Backwards-compatible ⌥Space always accepts the active candidate.
        if modifiers == .option, key == .space {
            return .accept(index: active)
        }

        // Cycle candidates forward / backward without touching normal Tab navigation.
        if (modifiers == .option && key == .tab) || (modifiers == .control && key == .charN) {
            return .moveSelection((active + 1) % state.count)
        }
        if (modifiers == [.option, .shift] && key == .tab) || (modifiers == .control && key == .charP) {
            return .moveSelection((active - 1 + state.count) % state.count)
        }

        // Plain Tab accepts in `.tab` and `.tabOrSpace`; Shift+Tab always belongs to the host app.
        if modifiers == .shift, key == .tab {
            return .passThrough
        }
        if modifiers.isEmpty, key == .tab {
            return (mode == .tab || mode == .tabOrSpace) ? .accept(index: active) : .passThrough
        }

        // Plain Space accepts only when `canAcceptWithSpace` approves.
        if modifiers.isEmpty, key == .space {
            return canAcceptWithSpace(mode: mode, state: state) ? .accept(index: active) : .passThrough
        }

        // Return accepts only after the user explicitly cycled selection.
        if modifiers.isEmpty, key == .returnKey {
            return state.didCycleSelection ? .accept(index: active) : .passThrough
        }

        // Escape dismisses cleanly: let Esc fall through to raw-key restore when composing with marks.
        if modifiers.isEmpty, key == .escape {
            return .dismiss(consumeEvent: !state.composingWithMarks)
        }

        return .passThrough
    }
}
