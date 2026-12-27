import Testing
import VitekSession

@Suite struct SuggestionShortcutPolicyTests {
    private let proseWord = WordCandidate(text: "người", source: .dictionary, score: 500, appendsSpace: true)
    private let nextWord = WordCandidate(text: "bạn", source: .phrase, score: 1_000, appendsSpace: true)
    private let calcToken = WordCandidate(
        text: "540.000",
        source: .calculation,
        score: 2_500,
        appendsSpace: false,
        replacementUTF16Length: 7,
        expectedReplacedSuffix: "=45k*12"
    )
    private let emojiToken = WordCandidate(
        text: "😂",
        source: .emoji,
        score: 2_300,
        appendsSpace: true,
        replacementUTF16Length: 5,
        expectedReplacedSuffix: ":cuoi"
    )
    private let homophoneToken = WordCandidate(
        text: "xử lý",
        source: .correction,
        score: 2_100,
        appendsSpace: true,
        replacementUTF16Length: 7,
        expectedReplacedSuffix: "sử lý "
    )
    private let codeIdentifier = WordCandidate(text: "userName", source: .identifier, score: 3_000, appendsSpace: false)
    private let codeKeyword = WordCandidate(text: "return", source: .keyword, score: 500, appendsSpace: false)

    @Test func tabModeCoreBehavior() {
        let state = SuggestionShortcutPolicy.State(count: 3, selectedIndex: 1, completing: true, activeCandidate: proseWord)
        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: [], mode: .tab, state: state) == .accept(index: 1))
        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: .shift, mode: .tab, state: state) == .passThrough)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tab, state: state) == .passThrough)
        #expect(SuggestionShortcutPolicy.evaluate(key: .returnKey, modifiers: [], mode: .tab, state: state) == .passThrough)

        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: .option, mode: .tab, state: state) == .moveSelection(2))
        #expect(SuggestionShortcutPolicy.evaluate(key: .charN, modifiers: .control, mode: .tab, state: state) == .moveSelection(2))
        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: [.option, .shift], mode: .tab, state: state) == .moveSelection(0))
        #expect(SuggestionShortcutPolicy.evaluate(key: .charP, modifiers: .control, mode: .tab, state: state) == .moveSelection(0))

        #expect(SuggestionShortcutPolicy.evaluate(key: .digit(2), modifiers: .option, mode: .tab, state: state) == .accept(index: 2))
        #expect(SuggestionShortcutPolicy.evaluate(key: .digit(4), modifiers: .option, mode: .tab, state: state) == .passThrough)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: .option, mode: .tab, state: state) == .accept(index: 1))

        var cycled = state
        cycled.didCycleSelection = true
        #expect(SuggestionShortcutPolicy.evaluate(key: .returnKey, modifiers: [], mode: .tab, state: cycled) == .accept(index: 1))

        #expect(SuggestionShortcutPolicy.evaluate(key: .escape, modifiers: [], mode: .tab, state: state) == .dismiss(consumeEvent: true))
        var marked = state
        marked.composingWithMarks = true
        #expect(SuggestionShortcutPolicy.evaluate(key: .escape, modifiers: [], mode: .tab, state: marked) == .dismiss(consumeEvent: false))
    }

    @Test func tabOrSpaceModeProtectsDoubleSpaceAndCode() {
        let midWord = SuggestionShortcutPolicy.State(count: 2, selectedIndex: 0, completing: true, activeCandidate: proseWord)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: midWord) == .accept(index: 0))
        #expect(SuggestionShortcutPolicy.primaryKeyBadge(mode: .tabOrSpace, state: midWord) == "⇥/␣")

        let inlineCalc = SuggestionShortcutPolicy.State(count: 2, selectedIndex: 0, completing: false, activeCandidate: calcToken)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: inlineCalc) == .accept(index: 0))

        let inlineEmoji = SuggestionShortcutPolicy.State(count: 1, selectedIndex: 0, completing: false, activeCandidate: emojiToken)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: inlineEmoji) == .accept(index: 0))

        // Post-space next-word prediction and trailing-space homophone must stay on Tab.
        let postSpace = SuggestionShortcutPolicy.State(count: 2, selectedIndex: 0, completing: false, activeCandidate: nextWord)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: postSpace) == .passThrough)
        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: [], mode: .tabOrSpace, state: postSpace) == .accept(index: 0))
        #expect(SuggestionShortcutPolicy.primaryKeyBadge(mode: .tabOrSpace, state: postSpace) == "⇥")

        let postSpaceFix = SuggestionShortcutPolicy.State(count: 1, selectedIndex: 0, completing: false, activeCandidate: homophoneToken)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: postSpaceFix) == .passThrough)

        // Once user explicitly cycles selection, Space accepts even post-space predictions.
        var postSpaceCycled = postSpace
        postSpaceCycled.didCycleSelection = true
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: postSpaceCycled) == .accept(index: 0))

        // Code candidates never hijack Space.
        let codeId = SuggestionShortcutPolicy.State(count: 1, selectedIndex: 0, completing: true, activeCandidate: codeIdentifier)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: codeId) == .passThrough)
        #expect(SuggestionShortcutPolicy.primaryKeyBadge(mode: .tabOrSpace, state: codeId) == "⇥")

        let codeKw = SuggestionShortcutPolicy.State(count: 1, selectedIndex: 0, completing: true, activeCandidate: codeKeyword)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .tabOrSpace, state: codeKw) == .passThrough)
    }

    @Test func optionSpaceModeAndBadges() {
        let state = SuggestionShortcutPolicy.State(count: 3, selectedIndex: 0, completing: true, activeCandidate: proseWord)
        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: [], mode: .optionSpace, state: state) == .passThrough)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: [], mode: .optionSpace, state: state) == .passThrough)
        #expect(SuggestionShortcutPolicy.evaluate(key: .space, modifiers: .option, mode: .optionSpace, state: state) == .accept(index: 0))
        #expect(SuggestionShortcutPolicy.evaluate(key: .digit(1), modifiers: .option, mode: .optionSpace, state: state) == .accept(index: 1))
        #expect(SuggestionShortcutPolicy.evaluate(key: .tab, modifiers: .option, mode: .optionSpace, state: state) == .moveSelection(1))

        #expect(SuggestionShortcutPolicy.primaryKeyBadge(mode: .tab, state: state) == "⇥")
        #expect(SuggestionShortcutPolicy.primaryKeyBadge(mode: .optionSpace, state: state) == "⌥␣")
    }
}
