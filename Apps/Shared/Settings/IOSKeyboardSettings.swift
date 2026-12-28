#if os(iOS)
import Foundation
import Observation
import VitekEngine
import VitekSession
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Shared preferences between the iOS container app (`viTekMobile`) and the keyboard extension
/// (`viTekKeyboard`) via an Apple App Group container, with graceful fallback to `.standard`.
@MainActor @Observable
final class IOSKeyboardSettings {
    static let appGroupID = "group.io.github.luongbinhf.viTek"
    static let shared = IOSKeyboardSettings()

    enum OneHandedMode: String, Sendable, CaseIterable {
        case full
        case left
        case right
    }

    struct Shortcut: Identifiable, Equatable, Hashable {
        let id = UUID()
        var abbreviation: String
        var expansion: String
    }

    private enum Key: String {
        case toneStyle, spellCheck, restoreInvalidWords, keepEnglishWords
        case quickStartConsonants, quickEndConsonants, smartTypoRecovery, editPreviousWord
        case vietnameseEnabled, shortcutsInEnglishMode
        case oneHandedMode, splitLandscapeKeyboard, flickDownSymbols, glideTypingEnabled
        case showSuggestions, hapticFeedback, keyClickSound
        case autoCapitalization, doubleSpacePeriod, smartPunctuationSpacing, autoNormalizeTeencode, showNumberRow
        case shortcutsEnabled, shortcuts, iCloudSyncEnabled, customEnglishWords, enabledVocabularyPacks
        case focusPreferEnglish, focusHideSuggestions
        case personalUnigrams, personalBigrams, personalTrigrams
        case clipboardHistoryEnabled, syncClipboardPinnedICloud, syncClipboardRecentICloud
        case syncPersonalVocabularyICloud, clipboardItems
        case duoCenterBridgeMode, duoDuplicateBoundaryKeys, duoTabletopUtilityBar, coverOneHandedMode
    }

    var toneStyle: ToneStyle { didSet { save(toneStyle.rawValue, .toneStyle) } }
    var spellCheck: Bool { didSet { save(spellCheck, .spellCheck) } }
    var restoreInvalidWords: Bool { didSet { save(restoreInvalidWords, .restoreInvalidWords) } }
    var quickStartConsonants: Bool { didSet { save(quickStartConsonants, .quickStartConsonants) } }
    var quickEndConsonants: Bool { didSet { save(quickEndConsonants, .quickEndConsonants) } }
    var keepEnglishWords: Bool { didSet { save(keepEnglishWords, .keepEnglishWords) } }
    var smartTypoRecovery: Bool { didSet { save(smartTypoRecovery, .smartTypoRecovery) } }
    var editPreviousWord: Bool { didSet { save(editPreviousWord, .editPreviousWord, syncCloud: false) } }
    var vietnameseEnabled: Bool { didSet { save(vietnameseEnabled, .vietnameseEnabled, syncCloud: false) } }
    var shortcutsInEnglishMode: Bool { didSet { save(shortcutsInEnglishMode, .shortcutsInEnglishMode) } }
    var oneHandedMode: OneHandedMode { didSet { save(oneHandedMode.rawValue, .oneHandedMode, syncCloud: false) } }
    var splitLandscapeKeyboard: Bool { didSet { save(splitLandscapeKeyboard, .splitLandscapeKeyboard, syncCloud: false) } }
    var flickDownSymbols: Bool { didSet { save(flickDownSymbols, .flickDownSymbols, syncCloud: false) } }
    var glideTypingEnabled: Bool { didSet { save(glideTypingEnabled, .glideTypingEnabled, syncCloud: false) } }
    var showSuggestions: Bool { didSet { save(showSuggestions, .showSuggestions, syncCloud: false) } }
    var hapticFeedback: Bool { didSet { save(hapticFeedback, .hapticFeedback, syncCloud: false) } }
    var keyClickSound: Bool { didSet { save(keyClickSound, .keyClickSound, syncCloud: false) } }
    var autoCapitalization: Bool { didSet { save(autoCapitalization, .autoCapitalization) } }
    var doubleSpacePeriod: Bool { didSet { save(doubleSpacePeriod, .doubleSpacePeriod) } }
    var smartPunctuationSpacing: Bool { didSet { save(smartPunctuationSpacing, .smartPunctuationSpacing) } }
    var autoNormalizeTeencode: Bool { didSet { save(autoNormalizeTeencode, .autoNormalizeTeencode) } }
    var showNumberRow: Bool { didSet { save(showNumberRow, .showNumberRow, syncCloud: false) } }
    var shortcutsEnabled: Bool {
        didSet {
            cachedShortcutTable = nil
            save(shortcutsEnabled, .shortcutsEnabled)
        }
    }
    var shortcuts: [Shortcut] {
        didSet {
            cachedShortcutTable = nil
            save(shortcuts.map { ["abbreviation": $0.abbreviation, "expansion": $0.expansion] }, .shortcuts)
        }
    }
    var iCloudSyncEnabled: Bool { didSet { save(iCloudSyncEnabled, .iCloudSyncEnabled, syncCloud: false) } }
    var customEnglishWords: [String] { didSet { save(customEnglishWords, .customEnglishWords) } }
    var enabledVocabularyPacks: Set<DomainVocabularyPack> {
        didSet { save(DomainVocabularyPack.formatCSV(enabledVocabularyPacks), .enabledVocabularyPacks, syncCloud: false) }
    }
    var activeLexicon: PredictionLexicon { PredictionLexicon.forPacks(enabledVocabularyPacks) }
    var focusPreferEnglish: Bool { didSet { save(focusPreferEnglish, .focusPreferEnglish, syncCloud: false) } }
    var focusHideSuggestions: Bool { didSet { save(focusHideSuggestions, .focusHideSuggestions, syncCloud: false) } }
    var clipboardHistoryEnabled: Bool { didSet { save(clipboardHistoryEnabled, .clipboardHistoryEnabled, syncCloud: false) } }
    var syncClipboardPinnedICloud: Bool { didSet { save(syncClipboardPinnedICloud, .syncClipboardPinnedICloud, syncCloud: true) } }
    var syncClipboardRecentICloud: Bool { didSet { save(syncClipboardRecentICloud, .syncClipboardRecentICloud, syncCloud: true) } }
    var syncPersonalVocabularyICloud: Bool { didSet { save(syncPersonalVocabularyICloud, .syncPersonalVocabularyICloud, syncCloud: true) } }
    var duoCenterBridgeMode: DuoBridgeMode { didSet { save(duoCenterBridgeMode.rawValue, .duoCenterBridgeMode, syncCloud: false) } }
    var duoDuplicateBoundaryKeys: Bool { didSet { save(duoDuplicateBoundaryKeys, .duoDuplicateBoundaryKeys, syncCloud: false) } }
    var duoTabletopUtilityBar: Bool { didSet { save(duoTabletopUtilityBar, .duoTabletopUtilityBar, syncCloud: false) } }
    var coverOneHandedMode: OneHandedMode { didSet { save(coverOneHandedMode.rawValue, .coverOneHandedMode, syncCloud: false) } }
    var effectiveShowSuggestions: Bool { showSuggestions && !focusHideSuggestions }
    private(set) var personalFrequency: PersonalFrequency
    private(set) var clipboardHistory: ClipboardHistory

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var personalFlushTask: Task<Void, Never>?
    @ObservationIgnored private var cachedShortcutTable: Shortcuts?
    @ObservationIgnored private var cachedShortcutClipText: String = ""

    init(defaults: UserDefaults = UserDefaults(suiteName: IOSKeyboardSettings.appGroupID) ?? .standard) {
        self.defaults = defaults
        let fallback = EngineOptions()
        func bool(_ key: Key, _ defaultValue: Bool) -> Bool {
            defaults.object(forKey: key.rawValue) as? Bool ?? defaultValue
        }
        toneStyle = defaults.string(forKey: Key.toneStyle.rawValue).flatMap(ToneStyle.init) ?? fallback.toneStyle
        spellCheck = bool(.spellCheck, fallback.spellCheck)
        restoreInvalidWords = bool(.restoreInvalidWords, fallback.restoreInvalidWords)
        quickStartConsonants = bool(.quickStartConsonants, fallback.quickStartConsonants)
        quickEndConsonants = bool(.quickEndConsonants, fallback.quickEndConsonants)
        keepEnglishWords = bool(.keepEnglishWords, fallback.keepEnglishWords)
        smartTypoRecovery = bool(.smartTypoRecovery, fallback.smartTypoRecovery)
        editPreviousWord = bool(.editPreviousWord, true)
        vietnameseEnabled = bool(.vietnameseEnabled, true)
        shortcutsInEnglishMode = bool(.shortcutsInEnglishMode, false)
        oneHandedMode = defaults.string(forKey: Key.oneHandedMode.rawValue).flatMap(OneHandedMode.init) ?? .full
        splitLandscapeKeyboard = bool(.splitLandscapeKeyboard, false)
        flickDownSymbols = bool(.flickDownSymbols, true)
        glideTypingEnabled = bool(.glideTypingEnabled, true)
        showSuggestions = bool(.showSuggestions, false)
        hapticFeedback = bool(.hapticFeedback, true)
        keyClickSound = bool(.keyClickSound, true)
        autoCapitalization = bool(.autoCapitalization, false)
        doubleSpacePeriod = bool(.doubleSpacePeriod, false)
        smartPunctuationSpacing = bool(.smartPunctuationSpacing, false)
        autoNormalizeTeencode = bool(.autoNormalizeTeencode, false)
        showNumberRow = bool(.showNumberRow, false)
        shortcutsEnabled = bool(.shortcutsEnabled, true)
        let stored = defaults.array(forKey: Key.shortcuts.rawValue) as? [[String: String]] ?? []
        shortcuts = stored.compactMap { entry in
            guard let abbreviation = entry["abbreviation"], let expansion = entry["expansion"] else { return nil }
            return Shortcut(abbreviation: abbreviation, expansion: expansion)
        }
        iCloudSyncEnabled = bool(.iCloudSyncEnabled, false)
        customEnglishWords = defaults.stringArray(forKey: Key.customEnglishWords.rawValue) ?? []
        enabledVocabularyPacks = DomainVocabularyPack.parseCSV(defaults.string(forKey: Key.enabledVocabularyPacks.rawValue) ?? "")
        focusPreferEnglish = bool(.focusPreferEnglish, false)
        focusHideSuggestions = bool(.focusHideSuggestions, false)
        clipboardHistoryEnabled = bool(.clipboardHistoryEnabled, true)
        syncClipboardPinnedICloud = bool(.syncClipboardPinnedICloud, false)
        syncClipboardRecentICloud = bool(.syncClipboardRecentICloud, false)
        syncPersonalVocabularyICloud = bool(.syncPersonalVocabularyICloud, false)
        duoCenterBridgeMode = defaults.string(forKey: Key.duoCenterBridgeMode.rawValue).flatMap(DuoBridgeMode.init) ?? .trackpad
        duoDuplicateBoundaryKeys = bool(.duoDuplicateBoundaryKeys, true)
        duoTabletopUtilityBar = bool(.duoTabletopUtilityBar, true)
        coverOneHandedMode = defaults.string(forKey: Key.coverOneHandedMode.rawValue).flatMap(OneHandedMode.init) ?? .full
        let unigrams = defaults.dictionary(forKey: Key.personalUnigrams.rawValue) as? [String: Int] ?? [:]
        let bigrams = defaults.dictionary(forKey: Key.personalBigrams.rawValue) as? [String: Int] ?? [:]
        let trigrams = defaults.dictionary(forKey: Key.personalTrigrams.rawValue) as? [String: Int] ?? [:]
        personalFrequency = PersonalFrequency(unigrams: unigrams, bigrams: bigrams, trigrams: trigrams)
        let savedClipboard = defaults.array(forKey: Key.clipboardItems.rawValue) as? [[String: String]] ?? []
        clipboardHistory = ClipboardHistory(serialized: savedClipboard)
    }

    var engineOptions: EngineOptions {
        var protectedTerms = Set(customEnglishWords.map { $0.lowercased() })
        protectedTerms.formUnion(DomainVocabularyPack.protectedEnglishTerms(for: enabledVocabularyPacks))
        return EngineOptions(
            automaticallyDetectsMethod: true,
            toneStyle: toneStyle,
            spellCheck: spellCheck,
            restoreInvalidWords: restoreInvalidWords,
            quickStartConsonants: quickStartConsonants,
            quickEndConsonants: quickEndConsonants,
            keepEnglishWords: keepEnglishWords,
            smartTypoRecovery: smartTypoRecovery,
            customEnglishWords: protectedTerms
        )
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

    var shortcutTable: Shortcuts {
        guard shortcutsEnabled else { return Shortcuts() }
        let latestSavedClip = clipboardHistory.items.first?.text ?? ""
        if let cached = cachedShortcutTable, cachedShortcutClipText == latestSavedClip {
            return cached
        }
        var table: [String: String] = [:]
        for shortcut in shortcuts {
            let abbreviation = shortcut.abbreviation.trimmingCharacters(in: .whitespaces)
            guard !abbreviation.isEmpty, !abbreviation.contains(" "), !shortcut.expansion.isEmpty else { continue }
            table[abbreviation.lowercased()] = shortcut.expansion
        }
        let built = Shortcuts(
            table,
            timestampProvider: { IOSKeyboardSettings.currentMacroTimestamp() },
            clipboardProvider: { latestSavedClip },
            uuidProvider: { UUID().uuidString }
        )
        cachedShortcutTable = built
        cachedShortcutClipText = latestSavedClip
        return built
    }

    var shortcutEntries: [ShortcutEntry] {
        shortcuts.map { ShortcutEntry(abbreviation: $0.abbreviation, expansion: $0.expansion) }
    }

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

    /// Refreshes values from the shared App Group defaults when the keyboard extension appears.
    func reload() {
        // Persist any pending personal frequency edits before reading from defaults to prevent overwrite race.
        if personalFlushTask != nil {
            flushPersonalFrequency()
        }
        cachedShortcutTable = nil
        isLoading = true
        defer { isLoading = false }
        let fallback = EngineOptions()
        func bool(_ key: Key, _ defaultValue: Bool) -> Bool {
            defaults.object(forKey: key.rawValue) as? Bool ?? defaultValue
        }
        toneStyle = defaults.string(forKey: Key.toneStyle.rawValue).flatMap(ToneStyle.init) ?? fallback.toneStyle
        spellCheck = bool(.spellCheck, fallback.spellCheck)
        restoreInvalidWords = bool(.restoreInvalidWords, fallback.restoreInvalidWords)
        quickStartConsonants = bool(.quickStartConsonants, fallback.quickStartConsonants)
        quickEndConsonants = bool(.quickEndConsonants, fallback.quickEndConsonants)
        keepEnglishWords = bool(.keepEnglishWords, fallback.keepEnglishWords)
        smartTypoRecovery = bool(.smartTypoRecovery, fallback.smartTypoRecovery)
        editPreviousWord = bool(.editPreviousWord, true)
        vietnameseEnabled = bool(.vietnameseEnabled, true)
        shortcutsInEnglishMode = bool(.shortcutsInEnglishMode, false)
        oneHandedMode = defaults.string(forKey: Key.oneHandedMode.rawValue).flatMap(OneHandedMode.init) ?? .full
        splitLandscapeKeyboard = bool(.splitLandscapeKeyboard, false)
        flickDownSymbols = bool(.flickDownSymbols, true)
        glideTypingEnabled = bool(.glideTypingEnabled, true)
        showSuggestions = bool(.showSuggestions, false)
        hapticFeedback = bool(.hapticFeedback, true)
        keyClickSound = bool(.keyClickSound, true)
        autoCapitalization = bool(.autoCapitalization, false)
        doubleSpacePeriod = bool(.doubleSpacePeriod, false)
        smartPunctuationSpacing = bool(.smartPunctuationSpacing, false)
        autoNormalizeTeencode = bool(.autoNormalizeTeencode, false)
        showNumberRow = bool(.showNumberRow, false)
        shortcutsEnabled = bool(.shortcutsEnabled, true)
        let stored = defaults.array(forKey: Key.shortcuts.rawValue) as? [[String: String]] ?? []
        shortcuts = stored.compactMap { entry in
            guard let abbreviation = entry["abbreviation"], let expansion = entry["expansion"] else { return nil }
            return Shortcut(abbreviation: abbreviation, expansion: expansion)
        }
        iCloudSyncEnabled = bool(.iCloudSyncEnabled, false)
        customEnglishWords = defaults.stringArray(forKey: Key.customEnglishWords.rawValue) ?? []
        enabledVocabularyPacks = DomainVocabularyPack.parseCSV(defaults.string(forKey: Key.enabledVocabularyPacks.rawValue) ?? "")
        focusPreferEnglish = bool(.focusPreferEnglish, false)
        focusHideSuggestions = bool(.focusHideSuggestions, false)
        clipboardHistoryEnabled = bool(.clipboardHistoryEnabled, true)
        syncClipboardPinnedICloud = bool(.syncClipboardPinnedICloud, false)
        syncClipboardRecentICloud = bool(.syncClipboardRecentICloud, false)
        syncPersonalVocabularyICloud = bool(.syncPersonalVocabularyICloud, false)
        duoCenterBridgeMode = defaults.string(forKey: Key.duoCenterBridgeMode.rawValue).flatMap(DuoBridgeMode.init) ?? .trackpad
        duoDuplicateBoundaryKeys = bool(.duoDuplicateBoundaryKeys, true)
        duoTabletopUtilityBar = bool(.duoTabletopUtilityBar, true)
        coverOneHandedMode = defaults.string(forKey: Key.coverOneHandedMode.rawValue).flatMap(OneHandedMode.init) ?? .full
        let unigrams = defaults.dictionary(forKey: Key.personalUnigrams.rawValue) as? [String: Int] ?? [:]
        let bigrams = defaults.dictionary(forKey: Key.personalBigrams.rawValue) as? [String: Int] ?? [:]
        let trigrams = defaults.dictionary(forKey: Key.personalTrigrams.rawValue) as? [String: Int] ?? [:]
        personalFrequency = PersonalFrequency(unigrams: unigrams, bigrams: bigrams, trigrams: trigrams)
        let savedClipboard = defaults.array(forKey: Key.clipboardItems.rawValue) as? [[String: String]] ?? []
        clipboardHistory = ClipboardHistory(serialized: savedClipboard)
    }

    private func save(_ value: Any, _ key: Key, syncCloud: Bool = true) {
        guard !isLoading else { return }
        defaults.set(value, forKey: key.rawValue)
        if syncCloud, iCloudSyncEnabled {
            NotificationCenter.default.post(name: .vitekLocalSettingsDidChange, object: nil)
        }
        #if canImport(WidgetKit)
        if key == .vietnameseEnabled || key == .toneStyle || key == .shortcuts || key == .clipboardItems {
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }

    func recordPersonalWord(_ word: String, after previous: String? = nil, beforeThat: String? = nil) {
        personalFrequency.record(word: word, after: previous, beforeThat: beforeThat)
        personalFlushTask?.cancel()
        personalFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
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
            NotificationCenter.default.post(name: .vitekLocalSettingsDidChange, object: nil)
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

    func recordClipboard(_ text: String, timestamp: Int = Int(Date().timeIntervalSince1970)) {
        guard clipboardHistoryEnabled, clipboardHistory.record(text, timestamp: timestamp) else { return }
        persistClipboard(syncCloud: iCloudSyncEnabled && syncClipboardRecentICloud)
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
        NotificationCenter.default.post(name: .vitekLocalSettingsDidChange, object: nil)
        return (merged.shortcuts.count, merged.customEnglishWords.count, merged.pinnedClipboard.count)
    }

    private func persistClipboard(syncCloud: Bool) {
        defaults.set(clipboardHistory.serialized(), forKey: Key.clipboardItems.rawValue)
        if syncCloud {
            NotificationCenter.default.post(name: .vitekLocalSettingsDidChange, object: nil)
        }
    }
}

extension Notification.Name {
    static let vitekLocalSettingsDidChange = Notification.Name("io.github.luongbinhf.viTek.localSettingsDidChange")
}
#endif
