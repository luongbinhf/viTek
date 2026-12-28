import AppKit
import Foundation
import Observation
import VitekEngine
import VitekSession

/// The user's settings, saved in the input method's defaults. One store per process, shared by the
/// input menu, the settings window and every text field's controller.
@MainActor @Observable
final class SettingsStore {
    static let shared = SettingsStore()

    enum OverlayPlacement: String, CaseIterable, Sendable {
        case notchIsland
        case caret
    }

    enum PaletteHotkey: String, CaseIterable, Sendable {
        case controlOption
        case optionShift
        case controlShift
        case disabled

        func matches(modifiers: NSEvent.ModifierFlags, keyCode: UInt16, targetKeyCode: UInt16) -> Bool {
            guard self != .disabled, keyCode == targetKeyCode else { return false }
            switch self {
            case .controlOption: return modifiers == [.control, .option]
            case .optionShift: return modifiers == [.option, .shift]
            case .controlShift: return modifiers == [.control, .shift]
            case .disabled: return false
            }
        }

        func label(for key: String) -> String {
            switch self {
            case .controlOption: "⌃⌥\(key)"
            case .optionShift: "⌥⇧\(key)"
            case .controlShift: "⌃⇧\(key)"
            case .disabled: "Tắt"
            }
        }

        func spacedKeyCap(for key: String) -> String {
            switch self {
            case .controlOption: "⌃ ⌥ \(key)"
            case .optionShift: "⌥ ⇧ \(key)"
            case .controlShift: "⌃ ⇧ \(key)"
            case .disabled: "Tắt"
            }
        }
    }

    enum ModeToggleHotkey: String, CaseIterable, Sendable {
        case doubleOption
        case doubleControl
        case doubleShift
        case disabled

        var title: String {
            switch self {
            case .doubleOption: "Nhấn đúp ⌥ Option"
            case .doubleControl: "Nhấn đúp ⌃ Control"
            case .doubleShift: "Nhấn đúp ⇧ Shift"
            case .disabled: "Tắt"
            }
        }

        var shortLabel: String {
            switch self {
            case .doubleOption: "đúp ⌥"
            case .doubleControl: "đúp ⌃"
            case .doubleShift: "đúp ⇧"
            case .disabled: ""
            }
        }

        var modifierFlag: NSEvent.ModifierFlags {
            switch self {
            case .doubleOption: .option
            case .doubleControl: .control
            case .doubleShift: .shift
            case .disabled: []
            }
        }

        func matchesKeyCode(_ keyCode: UInt16) -> Bool {
            switch self {
            case .doubleOption: keyCode == 58 || keyCode == 61
            case .doubleControl: keyCode == 59 || keyCode == 62
            case .doubleShift: keyCode == 56 || keyCode == 60
            case .disabled: false
            }
        }
    }

    struct Shortcut: Identifiable, Equatable {
        let id = UUID()
        var abbreviation: String
        var expansion: String
    }

    static let defaultExcludedBundleIDs: [String] = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "org.alacritty",
        "net.kovidgoyal.kitty",
    ]

    private enum Key: String {
        case toneStyle, spellCheck, restoreInvalidWords, standaloneW, quickTelexW, bracketVowels, keepEnglishWords
        case quickStartConsonants, quickEndConsonants, smartTypoRecovery
        case shortcutsEnabled, shortcuts, shortcutsInEnglishMode, editPreviousWord, underlineComposition, showSuggestions
        case suggestionAcceptKey
        case vietnameseEnabled, quickToggleOptionDoubleTap, modeToggleHotkey, showModeSwitchHUD
        case clipboardHotkey, quickActionHotkey
        case typingScores, iCloudSyncEnabled, customEnglishWords, enabledVocabularyPacks, excludedBundleIDs
        case overlayPlacement, rememberAppMode, perAppModes, clipboardCopyToast, notchHoverClipboard
        case focusPreferEnglish, focusHideSuggestions
        case personalUnigrams, personalBigrams, personalTrigrams
        case clipboardHistoryEnabled, syncClipboardPinnedICloud, syncClipboardRecentICloud
        case syncPersonalVocabularyICloud, clipboardItems
        case autoCapitalization, doubleSpacePeriod, smartPunctuationSpacing
        case autoNormalizeTeencode, autoLearnEnglishOnEscape, englishAutoLearnerCounts
    }

    var toneStyle: ToneStyle { didSet { save(toneStyle.rawValue, .toneStyle) } }
    var spellCheck: Bool { didSet { save(spellCheck, .spellCheck) } }
    var restoreInvalidWords: Bool { didSet { save(restoreInvalidWords, .restoreInvalidWords) } }
    var standaloneW: Bool { didSet { save(standaloneW, .standaloneW, syncCloud: false) } }
    var quickTelexW: Bool { didSet { save(quickTelexW, .quickTelexW, syncCloud: false) } }
    var bracketVowels: Bool { didSet { save(bracketVowels, .bracketVowels, syncCloud: false) } }
    var quickStartConsonants: Bool { didSet { save(quickStartConsonants, .quickStartConsonants) } }
    var quickEndConsonants: Bool { didSet { save(quickEndConsonants, .quickEndConsonants) } }
    var keepEnglishWords: Bool { didSet { save(keepEnglishWords, .keepEnglishWords) } }
    var smartTypoRecovery: Bool { didSet { save(smartTypoRecovery, .smartTypoRecovery) } }
    /// A mark key typed right after a word edits that word (`viêt` + `j` → việt).
    var editPreviousWord: Bool { didSet { save(editPreviousWord, .editPreviousWord, syncCloud: false) } }
    /// Show the word being typed as underlined marked text instead of ordinary text.
    var underlineComposition: Bool { didSet { save(underlineComposition, .underlineComposition, syncCloud: false) } }
    /// Show completions and next-word predictions under the caret.
    var showSuggestions: Bool { didSet { save(showSuggestions, .showSuggestions, syncCloud: false) } }
    var suggestionAcceptKey: SuggestionAcceptKey {
        didSet { save(suggestionAcceptKey.rawValue, .suggestionAcceptKey, syncCloud: false) }
    }
    var vietnameseEnabled: Bool { didSet { save(vietnameseEnabled, .vietnameseEnabled, syncCloud: false) } }
    var modeToggleHotkey: ModeToggleHotkey {
        didSet {
            save(modeToggleHotkey.rawValue, .modeToggleHotkey, syncCloud: false)
            defaults.set(modeToggleHotkey == .doubleOption, forKey: Key.quickToggleOptionDoubleTap.rawValue)
        }
    }
    var quickToggleOptionDoubleTap: Bool {
        get { modeToggleHotkey == .doubleOption }
        set {
            if newValue {
                modeToggleHotkey = .doubleOption
            } else if modeToggleHotkey == .doubleOption {
                modeToggleHotkey = .disabled
            }
        }
    }
    var clipboardHotkey: PaletteHotkey {
        didSet { save(clipboardHotkey.rawValue, .clipboardHotkey, syncCloud: false) }
    }
    var quickActionHotkey: PaletteHotkey {
        didSet { save(quickActionHotkey.rawValue, .quickActionHotkey, syncCloud: false) }
    }
    var showModeSwitchHUD: Bool { didSet { save(showModeSwitchHUD, .showModeSwitchHUD, syncCloud: false) } }
    var shortcutsEnabled: Bool {
        didSet {
            cachedShortcutTable = nil
            save(shortcutsEnabled, .shortcutsEnabled)
        }
    }
    var shortcutsInEnglishMode: Bool { didSet { save(shortcutsInEnglishMode, .shortcutsInEnglishMode) } }
    var shortcuts: [Shortcut] {
        didSet {
            cachedShortcutTable = nil
            save(shortcuts.map { ["abbreviation": $0.abbreviation, "expansion": $0.expansion] }, .shortcuts)
        }
    }
    var iCloudSyncEnabled: Bool {
        didSet {
            save(iCloudSyncEnabled, .iCloudSyncEnabled, syncCloud: false)
            if iCloudSyncEnabled {
                CloudSettingsSync.shared.syncNow()
            }
        }
    }
    var customEnglishWords: [String] {
        didSet {
            cachedCustomEnglishWordSet = nil
            save(customEnglishWords, .customEnglishWords)
        }
    }
    var enabledVocabularyPacks: Set<DomainVocabularyPack> {
        didSet {
            cachedCustomEnglishWordSet = nil
            save(DomainVocabularyPack.formatCSV(enabledVocabularyPacks), .enabledVocabularyPacks, syncCloud: false)
        }
    }
    var activeLexicon: PredictionLexicon { PredictionLexicon.forPacks(enabledVocabularyPacks) }
    var excludedBundleIDs: [String] {
        didSet {
            excludedBundleIDSet = Set(excludedBundleIDs)
            // Clear any stale per-app VI override for apps added to the always-English exclusion list.
            var prunedModes = false
            for id in excludedBundleIDSet where perAppModes[id] != nil {
                perAppModes.removeValue(forKey: id)
                prunedModes = true
            }
            if prunedModes {
                defaults.set(perAppModes, forKey: Key.perAppModes.rawValue)
            }
            save(excludedBundleIDs, .excludedBundleIDs, syncCloud: false)
        }
    }
    var focusPreferEnglish: Bool { didSet { save(focusPreferEnglish, .focusPreferEnglish, syncCloud: false) } }
    var focusHideSuggestions: Bool { didSet { save(focusHideSuggestions, .focusHideSuggestions, syncCloud: false) } }
    var clipboardHistoryEnabled: Bool {
        didSet {
            save(clipboardHistoryEnabled, .clipboardHistoryEnabled, syncCloud: false)
            if clipboardHistoryEnabled {
                ClipboardMonitor.shared.start()
            } else {
                ClipboardMonitor.shared.stop()
            }
            DynamicIslandPanel.updateHoverMonitoring()
        }
    }
    var overlayPlacement: OverlayPlacement {
        didSet {
            save(overlayPlacement.rawValue, .overlayPlacement, syncCloud: false)
            DynamicIslandPanel.updateHoverMonitoring()
        }
    }
    var rememberAppMode: Bool { didSet { save(rememberAppMode, .rememberAppMode, syncCloud: false) } }
    var clipboardCopyToast: Bool { didSet { save(clipboardCopyToast, .clipboardCopyToast, syncCloud: false) } }
    var notchHoverClipboard: Bool {
        didSet {
            save(notchHoverClipboard, .notchHoverClipboard, syncCloud: false)
            DynamicIslandPanel.updateHoverMonitoring()
        }
    }
    private(set) var perAppModes: [String: Bool]
    var syncClipboardPinnedICloud: Bool { didSet { save(syncClipboardPinnedICloud, .syncClipboardPinnedICloud, syncCloud: true) } }
    var syncClipboardRecentICloud: Bool { didSet { save(syncClipboardRecentICloud, .syncClipboardRecentICloud, syncCloud: true) } }
    var syncPersonalVocabularyICloud: Bool { didSet { save(syncPersonalVocabularyICloud, .syncPersonalVocabularyICloud, syncCloud: true) } }
    var autoCapitalization: Bool { didSet { save(autoCapitalization, .autoCapitalization, syncCloud: true) } }
    var doubleSpacePeriod: Bool { didSet { save(doubleSpacePeriod, .doubleSpacePeriod, syncCloud: true) } }
    var smartPunctuationSpacing: Bool { didSet { save(smartPunctuationSpacing, .smartPunctuationSpacing, syncCloud: true) } }
    var autoNormalizeTeencode: Bool { didSet { save(autoNormalizeTeencode, .autoNormalizeTeencode, syncCloud: true) } }
    var autoLearnEnglishOnEscape: Bool { didSet { save(autoLearnEnglishOnEscape, .autoLearnEnglishOnEscape, syncCloud: false) } }
    var effectiveShowSuggestions: Bool { showSuggestions && !focusHideSuggestions }
    private(set) var personalFrequency: PersonalFrequency
    private(set) var clipboardHistory: ClipboardHistory
    private(set) var englishAutoLearner: EnglishAutoLearner

    private(set) var typingScores: [String: [String: Int]]

    /// Bumped on every change, so a controller can tell cheaply that it must reload.
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var excludedBundleIDSet: Set<String> = []
    @ObservationIgnored private var cachedShortcutTable: Shortcuts?
    @ObservationIgnored private var cachedCustomEnglishWordSet: Set<String>?
    @ObservationIgnored private var personalFlushTask: Task<Void, Never>?
    @ObservationIgnored private var typingScoresFlushTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let fallback = EngineOptions()
        func bool(_ key: Key, _ fallback: Bool) -> Bool { defaults.object(forKey: key.rawValue) as? Bool ?? fallback }
        toneStyle = defaults.string(forKey: Key.toneStyle.rawValue).flatMap(ToneStyle.init) ?? fallback.toneStyle
        spellCheck = bool(.spellCheck, fallback.spellCheck)
        restoreInvalidWords = bool(.restoreInvalidWords, fallback.restoreInvalidWords)
        standaloneW = bool(.standaloneW, fallback.standaloneW)
        quickTelexW = bool(.quickTelexW, fallback.quickTelexW)
        bracketVowels = bool(.bracketVowels, fallback.bracketVowels)
        quickStartConsonants = bool(.quickStartConsonants, fallback.quickStartConsonants)
        quickEndConsonants = bool(.quickEndConsonants, fallback.quickEndConsonants)
        keepEnglishWords = bool(.keepEnglishWords, fallback.keepEnglishWords)
        smartTypoRecovery = bool(.smartTypoRecovery, fallback.smartTypoRecovery)
        editPreviousWord = bool(.editPreviousWord, true)
        underlineComposition = bool(.underlineComposition, false)
        showSuggestions = bool(.showSuggestions, false)
        suggestionAcceptKey = defaults.string(forKey: Key.suggestionAcceptKey.rawValue)
            .flatMap(SuggestionAcceptKey.init) ?? .tab
        vietnameseEnabled = bool(.vietnameseEnabled, true)
        if let rawToggle = defaults.string(forKey: Key.modeToggleHotkey.rawValue),
           let parsedToggle = ModeToggleHotkey(rawValue: rawToggle) {
            modeToggleHotkey = parsedToggle
        } else {
            modeToggleHotkey = bool(.quickToggleOptionDoubleTap, true) ? .doubleOption : .disabled
        }
        clipboardHotkey = defaults.string(forKey: Key.clipboardHotkey.rawValue)
            .flatMap(PaletteHotkey.init) ?? .controlOption
        quickActionHotkey = defaults.string(forKey: Key.quickActionHotkey.rawValue)
            .flatMap(PaletteHotkey.init) ?? .controlOption
        showModeSwitchHUD = bool(.showModeSwitchHUD, true)
        shortcutsEnabled = bool(.shortcutsEnabled, true)
        shortcutsInEnglishMode = bool(.shortcutsInEnglishMode, false)
        let stored = defaults.array(forKey: Key.shortcuts.rawValue) as? [[String: String]] ?? []
        shortcuts = stored.compactMap { entry in
            guard let abbreviation = entry["abbreviation"], let expansion = entry["expansion"] else { return nil }
            return Shortcut(abbreviation: abbreviation, expansion: expansion)
        }
        typingScores = defaults.dictionary(forKey: Key.typingScores.rawValue) as? [String: [String: Int]] ?? [:]
        iCloudSyncEnabled = bool(.iCloudSyncEnabled, false)
        customEnglishWords = defaults.stringArray(forKey: Key.customEnglishWords.rawValue) ?? []
        enabledVocabularyPacks = DomainVocabularyPack.parseCSV(defaults.string(forKey: Key.enabledVocabularyPacks.rawValue) ?? "")
        let initialExcluded = defaults.stringArray(forKey: Key.excludedBundleIDs.rawValue) ?? Self.defaultExcludedBundleIDs
        excludedBundleIDs = initialExcluded
        excludedBundleIDSet = Set(initialExcluded)
        focusPreferEnglish = bool(.focusPreferEnglish, false)
        focusHideSuggestions = bool(.focusHideSuggestions, false)
        clipboardHistoryEnabled = bool(.clipboardHistoryEnabled, true)
        overlayPlacement = defaults.string(forKey: Key.overlayPlacement.rawValue)
            .flatMap(OverlayPlacement.init) ?? .notchIsland
        rememberAppMode = bool(.rememberAppMode, true)
        clipboardCopyToast = bool(.clipboardCopyToast, true)
        notchHoverClipboard = bool(.notchHoverClipboard, true)
        perAppModes = defaults.dictionary(forKey: Key.perAppModes.rawValue) as? [String: Bool] ?? [:]
        syncClipboardPinnedICloud = bool(.syncClipboardPinnedICloud, false)
        syncClipboardRecentICloud = bool(.syncClipboardRecentICloud, false)
        syncPersonalVocabularyICloud = bool(.syncPersonalVocabularyICloud, false)
        autoCapitalization = bool(.autoCapitalization, false)
        doubleSpacePeriod = bool(.doubleSpacePeriod, false)
        smartPunctuationSpacing = bool(.smartPunctuationSpacing, false)
        autoNormalizeTeencode = bool(.autoNormalizeTeencode, false)
        autoLearnEnglishOnEscape = bool(.autoLearnEnglishOnEscape, false)
        let unigrams = defaults.dictionary(forKey: Key.personalUnigrams.rawValue) as? [String: Int] ?? [:]
        let bigrams = defaults.dictionary(forKey: Key.personalBigrams.rawValue) as? [String: Int] ?? [:]
        let trigrams = defaults.dictionary(forKey: Key.personalTrigrams.rawValue) as? [String: Int] ?? [:]
        personalFrequency = PersonalFrequency(unigrams: unigrams, bigrams: bigrams, trigrams: trigrams)
        let savedClipboard = defaults.array(forKey: Key.clipboardItems.rawValue) as? [[String: String]] ?? []
        clipboardHistory = ClipboardHistory(serialized: savedClipboard)
        let savedAutoLearn = defaults.dictionary(forKey: Key.englishAutoLearnerCounts.rawValue) as? [String: Int] ?? [:]
        englishAutoLearner = EnglishAutoLearner(undoCounts: savedAutoLearn)
    }

    var engineOptions: EngineOptions {
        let customSet: Set<String>
        if let cached = cachedCustomEnglishWordSet {
            customSet = cached
        } else {
            var built = Set(customEnglishWords.map { $0.lowercased() })
            built.formUnion(DomainVocabularyPack.protectedEnglishTerms(for: enabledVocabularyPacks))
            cachedCustomEnglishWordSet = built
            customSet = built
        }
        return EngineOptions(
            automaticallyDetectsMethod: true,
            toneStyle: toneStyle,
            spellCheck: spellCheck,
            restoreInvalidWords: restoreInvalidWords,
            standaloneW: standaloneW,
            bracketVowels: bracketVowels,
            quickStartConsonants: quickStartConsonants,
            quickEndConsonants: quickEndConsonants,
            keepEnglishWords: keepEnglishWords,
            quickTelexW: quickTelexW,
            smartTypoRecovery: smartTypoRecovery,
            customEnglishWords: customSet
        )
    }

    func effectiveVietnamese(for bundleID: String?) -> Bool {
        LanguageModeResolver.effectiveVietnamese(
            globalEnabled: vietnameseEnabled,
            focusPreferEnglish: focusPreferEnglish,
            bundleID: bundleID,
            excludedBundleIDs: excludedBundleIDSet,
            rememberAppMode: rememberAppMode,
            perAppModes: perAppModes
        )
    }

    func setVietnamese(_ enabled: Bool, for bundleID: String?) {
        if rememberAppMode, let bundleID, !bundleID.isEmpty {
            // Never record a Vietnamese override for an app in the always-English exclusion list.
            if excludedBundleIDSet.contains(bundleID) {
                perAppModes.removeValue(forKey: bundleID)
                defaults.set(perAppModes, forKey: Key.perAppModes.rawValue)
            } else {
                perAppModes[bundleID] = enabled
                defaults.set(perAppModes, forKey: Key.perAppModes.rawValue)
            }
        } else {
            vietnameseEnabled = enabled
        }
        revision += 1
    }

    func reloadFocusFilterFromDefaults() {
        let pref = defaults.object(forKey: Key.focusPreferEnglish.rawValue) as? Bool ?? false
        let hide = defaults.object(forKey: Key.focusHideSuggestions.rawValue) as? Bool ?? false
        if focusPreferEnglish != pref { focusPreferEnglish = pref }
        if focusHideSuggestions != hide { focusHideSuggestions = hide }
    }

    func notifyAppSwitch() {
        revision += 1
    }

    func forgetPerAppModes() {
        perAppModes = [:]
        defaults.removeObject(forKey: Key.perAppModes.rawValue)
        revision += 1
    }

    func isExcluded(app bundleID: String?) -> Bool {
        !effectiveVietnamese(for: bundleID)
    }

    nonisolated static func currentMacroTimestamp() -> MacroTimestamp {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: Date())
        return MacroTimestamp(
            year: c.year ?? 2026,
            month: c.month ?? 1,
            day: c.day ?? 1,
            hour: c.hour ?? 0,
            minute: c.minute ?? 0,
            weekday: c.weekday
        )
    }

    /// The shortcuts the session expands. Rows with an empty side or a space in the abbreviation are
    /// still being edited and do not count; of two rows with the same abbreviation, the lower wins.
    var shortcutTable: Shortcuts {
        if let cached = cachedShortcutTable { return cached }
        let built = buildShortcutTable(clipboardSnapshot: nil)
        cachedShortcutTable = built
        return built
    }

    /// Builds a `Shortcuts` snapshot safe to pass to background suggestion actors, capturing
    /// the clipboard text on MainActor only when a shortcut actually uses `{{clipboard}}`.
    /// Reuses the cached `Shortcuts` indices without rebuilding tables.
    func shortcutTableForSuggestions() -> Shortcuts {
        let base = shortcutTable
        guard base.usesClipboardMacro else { return base }
        let snapshot = NSPasteboard.general.string(forType: .string) ?? ""
        return base.withClipboardProvider { snapshot }
    }

    private func buildShortcutTable(clipboardSnapshot: String?) -> Shortcuts {
        guard shortcutsEnabled else { return Shortcuts() }
        var table: [String: String] = [:]
        for shortcut in shortcuts {
            let abbreviation = shortcut.abbreviation.trimmingCharacters(in: .whitespaces)
            guard !abbreviation.isEmpty, !abbreviation.contains(" "), !shortcut.expansion.isEmpty else { continue }
            table[abbreviation.lowercased()] = shortcut.expansion
        }
        return Shortcuts(
            table,
            timestampProvider: { SettingsStore.currentMacroTimestamp() },
            clipboardProvider: {
                if let clipboardSnapshot { return clipboardSnapshot }
                guard Thread.isMainThread else { return "" }
                return MainActor.assumeIsolated { NSPasteboard.general.string(forType: .string) ?? "" }
            },
            uuidProvider: { UUID().uuidString }
        )
    }

    @discardableResult
    func recordEscapeUndo(rawKeys: String, composed: String) -> String? {
        guard autoLearnEnglishOnEscape else { return nil }
        let existing = Set(customEnglishWords.map { $0.lowercased() })
        let promoted = englishAutoLearner.recordEscapeUndo(
            rawKeys: rawKeys,
            composed: composed,
            existingCustomWords: existing
        )
        defaults.set(englishAutoLearner.undoCounts, forKey: Key.englishAutoLearnerCounts.rawValue)
        if let promoted,
           !customEnglishWords.contains(where: { $0.caseInsensitiveCompare(promoted) == .orderedSame }) {
            customEnglishWords.append(promoted)
            return promoted
        }
        return nil
    }

    func habits(in app: String?) -> TypingHabits {
        let scores = app.flatMap { typingScores[$0] }
        return TypingHabits(telexScore: scores?["telex"] ?? 0, vniScore: scores?["vni"] ?? 0)
    }

    func observe(_ evidence: TypingHabits.Evidence, in app: String?) {
        guard let app else { return }
        let previous = habits(in: app)
        var habits = previous
        habits.observe(evidence)
        guard habits != previous else { return }
        typingScores[app] = ["telex": habits.telexScore, "vni": habits.vniScore]
        guard typingScoresFlushTask == nil else { return }
        typingScoresFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2), tolerance: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            self.typingScoresFlushTask = nil
            self.defaults.set(self.typingScores, forKey: Key.typingScores.rawValue)
        }
    }

    func forgetTypingHabits() {
        typingScoresFlushTask?.cancel()
        typingScoresFlushTask = nil
        typingScores = [:]
        defaults.removeObject(forKey: Key.typingScores.rawValue)
    }

    func recordPersonalWord(_ word: String, after previous: String? = nil, beforeThat: String? = nil) {
        personalFrequency.record(word: word, after: previous, beforeThat: beforeThat)
        guard personalFlushTask == nil else { return }
        personalFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3), tolerance: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flushPersonalFrequency()
        }
    }

    func flushPersonalFrequency() {
        personalFlushTask?.cancel()
        personalFlushTask = nil
        defaults.set(personalFrequency.unigrams, forKey: Key.personalUnigrams.rawValue)
        defaults.set(personalFrequency.bigrams, forKey: Key.personalBigrams.rawValue)
        defaults.set(personalFrequency.trigrams, forKey: Key.personalTrigrams.rawValue)
        if iCloudSyncEnabled && syncPersonalVocabularyICloud {
            CloudSettingsSync.shared.pushToCloud()
        }
    }

    func forgetPersonalFrequency() {
        personalFlushTask?.cancel()
        personalFlushTask = nil
        personalFrequency.reset()
        defaults.removeObject(forKey: Key.personalUnigrams.rawValue)
        defaults.removeObject(forKey: Key.personalBigrams.rawValue)
        defaults.removeObject(forKey: Key.personalTrigrams.rawValue)
    }

    func mergePersonalFrequencyFromCloud(_ remote: PersonalFrequency) {
        let before = personalFrequency
        personalFrequency.merge(remote)
        guard personalFrequency != before else { return }
        defaults.set(personalFrequency.unigrams, forKey: Key.personalUnigrams.rawValue)
        defaults.set(personalFrequency.bigrams, forKey: Key.personalBigrams.rawValue)
        defaults.set(personalFrequency.trigrams, forKey: Key.personalTrigrams.rawValue)
    }

    // MARK: Clipboard

    @discardableResult
    func recordClipboard(_ text: String, timestamp: Int = Int(Date().timeIntervalSince1970)) -> Bool {
        guard clipboardHistoryEnabled, clipboardHistory.record(text, timestamp: timestamp) else { return false }
        persistClipboard(syncCloud: iCloudSyncEnabled && syncClipboardRecentICloud)
        return true
    }

    func addPinnedClipboard(_ text: String, alias: String = "", timestamp: Int = Int(Date().timeIntervalSince1970)) {
        guard clipboardHistory.addPinned(text, alias: alias, timestamp: timestamp) else { return }
        persistClipboard(syncCloud: iCloudSyncEnabled && syncClipboardPinnedICloud)
    }

    func updateClipboardItem(oldText: String, newText: String, alias: String, isPinned: Bool? = nil) {
        guard clipboardHistory.updateItem(
            oldText: oldText,
            newText: newText,
            alias: alias,
            isPinned: isPinned,
            timestamp: Int(Date().timeIntervalSince1970)
        ) else { return }
        persistClipboard(syncCloud: iCloudSyncEnabled && (syncClipboardPinnedICloud || syncClipboardRecentICloud))
    }

    func movePinnedClipboard(from sourceIndex: Int, to destinationIndex: Int) {
        clipboardHistory.movePinned(from: sourceIndex, to: destinationIndex)
        persistClipboard(syncCloud: iCloudSyncEnabled && syncClipboardPinnedICloud)
    }

    func togglePinClipboard(_ text: String) {
        clipboardHistory.togglePin(text: text)
        persistClipboard(syncCloud: iCloudSyncEnabled && (syncClipboardPinnedICloud || syncClipboardRecentICloud))
    }

    func removeClipboard(_ text: String) {
        clipboardHistory.remove(text: text)
        persistClipboard(syncCloud: false)
    }

    func clearUnpinnedClipboard() {
        clipboardHistory.clearUnpinned()
        persistClipboard(syncCloud: false)
    }

    func clearAllClipboard() {
        clipboardHistory.clearAll()
        persistClipboard(syncCloud: false)
    }

    func mergeClipboardFromCloud(pinned: [[String: String]], recent: [[String: String]]?) {
        let before = clipboardHistory
        clipboardHistory.mergeCloud(pinned: pinned, recent: recent)
        guard clipboardHistory != before else { return }
        defaults.set(clipboardHistory.serialized(), forKey: Key.clipboardItems.rawValue)
    }

    private func persistClipboard(syncCloud: Bool) {
        defaults.set(clipboardHistory.serialized(), forKey: Key.clipboardItems.rawValue)
        revision += 1
        if syncCloud {
            CloudSettingsSync.shared.pushToCloud()
        }
    }

    // MARK: Shortcut files

    var shortcutEntries: [ShortcutEntry] {
        shortcuts.map { ShortcutEntry(abbreviation: $0.abbreviation, expansion: $0.expansion) }
    }

    /// Adds the entries, replacing the expansion of an abbreviation the list already has.
    /// Returns how many were added and how many replaced.
    @discardableResult
    func importShortcuts(_ entries: [ShortcutEntry]) -> (added: Int, replaced: Int) {
        var list = shortcuts
        var added = 0, replaced = 0
        for entry in entries {
            let key = entry.abbreviation.lowercased()
            if let index = list.lastIndex(where: { $0.abbreviation.trimmingCharacters(in: .whitespaces).lowercased() == key }) {
                if list[index].expansion != entry.expansion { replaced += 1 }
                list[index].expansion = entry.expansion
            } else {
                list.append(Shortcut(abbreviation: entry.abbreviation, expansion: entry.expansion))
                added += 1
            }
        }
        shortcuts = list
        return (added, replaced)
    }

    // MARK: Cross-platform `.vitekbackup` v1

    func exportBackupBundle() -> VitekBackupBundle {
        let portableSettings: [String: String] = [
            "toneStyle": toneStyle.rawValue,
            "spellCheck": spellCheck ? "1" : "0",
            "restoreInvalidWords": restoreInvalidWords ? "1" : "0",
            "keepEnglishWords": keepEnglishWords ? "1" : "0",
            "quickStartConsonants": quickStartConsonants ? "1" : "0",
            "quickEndConsonants": quickEndConsonants ? "1" : "0",
            "smartTypoRecovery": smartTypoRecovery ? "1" : "0",
            "shortcutsEnabled": shortcutsEnabled ? "1" : "0",
            "shortcutsInEnglishMode": shortcutsInEnglishMode ? "1" : "0",
            "autoCapitalization": autoCapitalization ? "1" : "0",
            "doubleSpacePeriod": doubleSpacePeriod ? "1" : "0",
            "smartPunctuationSpacing": smartPunctuationSpacing ? "1" : "0",
            "autoNormalizeTeencode": autoNormalizeTeencode ? "1" : "0",
            "suggestionAcceptKey": suggestionAcceptKey.rawValue,
            "vocabularyPacks": DomainVocabularyPack.formatCSV(enabledVocabularyPacks),
        ]
        var shortcutMap: [String: String] = [:]
        for item in shortcuts {
            let key = item.abbreviation.trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !item.expansion.isEmpty else { continue }
            shortcutMap[key] = item.expansion
        }
        return VitekBackupBundle(
            exportedAt: Int(Date().timeIntervalSince1970),
            settings: portableSettings,
            shortcuts: shortcutMap,
            customEnglishWords: customEnglishWords,
            pinnedClipboard: clipboardHistory.pinnedItems
        )
    }

    @discardableResult
    func importBackupBundle(_ incoming: VitekBackupBundle) -> (shortcuts: Int, customWords: Int, pinned: Int) {
        let merged = VitekBackupBundle.merge(local: exportBackupBundle(), incoming: incoming)
        func boolVal(_ key: String, fallback: Bool) -> Bool {
            guard let raw = merged.settings[key] else { return fallback }
            return raw == "1" || raw == "true"
        }
        if let rawTone = merged.settings["toneStyle"], let style = ToneStyle(rawValue: rawTone) {
            toneStyle = style
        }
        spellCheck = boolVal("spellCheck", fallback: spellCheck)
        restoreInvalidWords = boolVal("restoreInvalidWords", fallback: restoreInvalidWords)
        keepEnglishWords = boolVal("keepEnglishWords", fallback: keepEnglishWords)
        quickStartConsonants = boolVal("quickStartConsonants", fallback: quickStartConsonants)
        quickEndConsonants = boolVal("quickEndConsonants", fallback: quickEndConsonants)
        smartTypoRecovery = boolVal("smartTypoRecovery", fallback: smartTypoRecovery)
        shortcutsEnabled = boolVal("shortcutsEnabled", fallback: shortcutsEnabled)
        shortcutsInEnglishMode = boolVal("shortcutsInEnglishMode", fallback: shortcutsInEnglishMode)
        autoCapitalization = boolVal("autoCapitalization", fallback: autoCapitalization)
        doubleSpacePeriod = boolVal("doubleSpacePeriod", fallback: doubleSpacePeriod)
        smartPunctuationSpacing = boolVal("smartPunctuationSpacing", fallback: smartPunctuationSpacing)
        autoNormalizeTeencode = boolVal("autoNormalizeTeencode", fallback: autoNormalizeTeencode)
        if let rawAccept = merged.settings["suggestionAcceptKey"], let accept = SuggestionAcceptKey(rawValue: rawAccept) {
            suggestionAcceptKey = accept
        }
        if let rawPacks = merged.settings["vocabularyPacks"] {
            enabledVocabularyPacks = DomainVocabularyPack.parseCSV(rawPacks)
        }

        shortcuts = merged.shortcuts.keys.sorted().compactMap { key in
            guard let value = merged.shortcuts[key] else { return nil }
            return Shortcut(abbreviation: key, expansion: value)
        }
        customEnglishWords = merged.customEnglishWords
        for item in merged.pinnedClipboard.reversed() {
            clipboardHistory.addPinned(item.text, alias: item.alias, timestamp: item.timestamp)
        }
        persistClipboard(syncCloud: false)
        return (merged.shortcuts.count, merged.customEnglishWords.count, merged.pinnedClipboard.count)
    }

    private func save(_ value: Any, _ key: Key, syncCloud: Bool = true) {
        defaults.set(value, forKey: key.rawValue)
        revision += 1
        if syncCloud, iCloudSyncEnabled {
            CloudSettingsSync.shared.pushToCloud()
        }
    }
}
