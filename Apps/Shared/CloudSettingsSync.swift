import Foundation
import VitekEngine
import VitekSession

/// Synchronizes typing options, shortcut tables, exception words, pinned/recent clipboard snippets,
/// and learned personal vocabulary across macOS and iOS via Apple's `NSUbiquitousKeyValueStore`.
/// Opt-in by default; uses monotonic revisions to prevent clock skew and authoritative replacement
/// so deletions never resurrect across devices.
@MainActor
final class CloudSettingsSync {
    static let shared = CloudSettingsSync()

    private let store = NSUbiquitousKeyValueStore.default
    private var engine = CloudSyncEngine(deviceID: UUID().uuidString)
    private var started = false
    private var isApplyingRemote = false
    private var observers: [NSObjectProtocol] = []
    private var pendingPushTask: Task<Void, Never>?
    private(set) var lastSyncError: String?

    func start() {
        guard !started else { return }
        started = true
        let external = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: store,
            queue: .main
        ) { [weak self] notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                self?.handleExternalChange(reason: reason)
            }
        }
        observers.append(external)

        #if os(iOS)
        let local = NotificationCenter.default.addObserver(
            forName: .vitekLocalSettingsDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pushToCloud() }
        }
        observers.append(local)
        #endif

        #if os(macOS)
        let enabled = SettingsStore.shared.iCloudSyncEnabled
        #elseif os(iOS)
        let enabled = IOSKeyboardSettings.shared.iCloudSyncEnabled
        #endif
        guard enabled else { return }
        if !store.synchronize() {
            lastSyncError = "iCloud KVS chưa sẵn sàng trên bản build này."
        }
        pullFromCloud()
    }

    func syncNow() {
        pendingPushTask?.cancel()
        pendingPushTask = nil
        if !store.synchronize() {
            lastSyncError = "Không thể kết nối iCloud Key-Value Store."
        } else {
            lastSyncError = nil
        }
        pullFromCloud()
        pushToCloudImmediately()
    }

    /// Debounces rapid edits to keep typing & UI snappy.
    func pushToCloud() {
        guard !isApplyingRemote else { return }
        pendingPushTask?.cancel()
        pendingPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1000))
            guard !Task.isCancelled else { return }
            self?.pushToCloudImmediately()
        }
    }

    private func handleExternalChange(reason: Int?) {
        if reason == NSUbiquitousKeyValueStoreAccountChange {
            engine.resetForAccountChange()
        } else if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
            lastSyncError = "Vượt dung lượng iCloud KVS (tối đa 1 MB)."
            return
        }
        pullFromCloud()
    }

    private func pushToCloudImmediately() {
        guard !isApplyingRemote else { return }
        #if os(macOS)
        let settings = SettingsStore.shared
        #elseif os(iOS)
        let settings = IOSKeyboardSettings.shared
        #endif
        guard settings.iCloudSyncEnabled else { return }

        let snapshot = CloudSyncEngine.Snapshot(
            toneStyle: settings.toneStyle,
            spellCheck: settings.spellCheck,
            restoreInvalidWords: settings.restoreInvalidWords,
            quickStartConsonants: settings.quickStartConsonants,
            quickEndConsonants: settings.quickEndConsonants,
            keepEnglishWords: settings.keepEnglishWords,
            smartTypoRecovery: settings.smartTypoRecovery,
            autoCapitalization: settings.autoCapitalization,
            doubleSpacePeriod: settings.doubleSpacePeriod,
            smartPunctuationSpacing: settings.smartPunctuationSpacing,
            autoNormalizeTeencode: settings.autoNormalizeTeencode,
            shortcutsEnabled: settings.shortcutsEnabled,
            shortcutsInEnglishMode: settings.shortcutsInEnglishMode,
            shortcuts: settings.shortcutEntries,
            customEnglishWords: settings.customEnglishWords,
            pinnedClipboard: settings.syncClipboardPinnedICloud ? settings.clipboardHistory.cloudPinnedSerialized() : nil,
            recentClipboard: settings.syncClipboardRecentICloud ? settings.clipboardHistory.cloudRecentSerialized(limit: 10) : nil,
            personalVocabulary: settings.syncPersonalVocabularyICloud ? settings.personalFrequency.cloudSnapshot(limit: 180) : nil
        )
        let currentRemoteRev = Int(store.longLong(forKey: CloudSyncEngine.Key.revision.rawValue))
        guard let plan = engine.preparePush(snapshot: snapshot, currentRemoteRevision: currentRemoteRev) else {
            lastSyncError = "Dữ liệu đồng bộ vượt quá giới hạn an toàn iCloud KVS."
            return
        }

        store.set(snapshot.toneStyle.rawValue, forKey: CloudSyncEngine.Key.toneStyle.rawValue)
        store.set(snapshot.spellCheck, forKey: CloudSyncEngine.Key.spellCheck.rawValue)
        store.set(snapshot.restoreInvalidWords, forKey: CloudSyncEngine.Key.restoreInvalidWords.rawValue)
        store.set(snapshot.quickStartConsonants, forKey: CloudSyncEngine.Key.quickStartConsonants.rawValue)
        store.set(snapshot.quickEndConsonants, forKey: CloudSyncEngine.Key.quickEndConsonants.rawValue)
        store.set(snapshot.keepEnglishWords, forKey: CloudSyncEngine.Key.keepEnglishWords.rawValue)
        store.set(snapshot.smartTypoRecovery, forKey: CloudSyncEngine.Key.smartTypoRecovery.rawValue)
        store.set(snapshot.autoCapitalization, forKey: CloudSyncEngine.Key.autoCapitalization.rawValue)
        store.set(snapshot.doubleSpacePeriod, forKey: CloudSyncEngine.Key.doubleSpacePeriod.rawValue)
        store.set(snapshot.smartPunctuationSpacing, forKey: CloudSyncEngine.Key.smartPunctuationSpacing.rawValue)
        store.set(snapshot.autoNormalizeTeencode, forKey: CloudSyncEngine.Key.autoNormalizeTeencode.rawValue)
        store.set(snapshot.shortcutsEnabled, forKey: CloudSyncEngine.Key.shortcutsEnabled.rawValue)
        store.set(snapshot.shortcutsInEnglishMode, forKey: CloudSyncEngine.Key.shortcutsInEnglishMode.rawValue)
        store.set(plan.shortcuts, forKey: CloudSyncEngine.Key.shortcuts.rawValue)
        store.set(plan.customEnglishWords, forKey: CloudSyncEngine.Key.customEnglishWords.rawValue)

        if let pinned = snapshot.pinnedClipboard {
            store.set(pinned, forKey: CloudSyncEngine.Key.pinnedClipboard.rawValue)
        }
        if let recent = snapshot.recentClipboard {
            store.set(recent, forKey: CloudSyncEngine.Key.recentClipboard.rawValue)
        }
        if let vocab = snapshot.personalVocabulary {
            store.set(vocab.unigrams, forKey: CloudSyncEngine.Key.personalUnigrams.rawValue)
            store.set(vocab.bigrams, forKey: CloudSyncEngine.Key.personalBigrams.rawValue)
            store.set(vocab.trigrams, forKey: CloudSyncEngine.Key.personalTrigrams.rawValue)
        }
        // Explicitly clear disabled sub-sync keys from iCloud so opted-out data does not linger.
        for key in plan.removedKeys {
            store.removeObject(forKey: key.rawValue)
        }

        store.set(Int64(plan.nextRevision), forKey: CloudSyncEngine.Key.revision.rawValue)
        store.set(engine.deviceID, forKey: CloudSyncEngine.Key.originDevice.rawValue)
        store.set(Date().timeIntervalSince1970, forKey: CloudSyncEngine.Key.updatedAt.rawValue)
        if !store.synchronize() {
            lastSyncError = "Không thể đồng bộ lên iCloud (kiểm tra tài khoản & quyền iCloud)."
        } else {
            lastSyncError = nil
        }
    }

    func pullFromCloud() {
        #if os(macOS)
        let settings = SettingsStore.shared
        #elseif os(iOS)
        let settings = IOSKeyboardSettings.shared
        #endif
        guard settings.iCloudSyncEnabled else { return }

        var remoteRevision = Int(store.longLong(forKey: CloudSyncEngine.Key.revision.rawValue))
        let remoteOrigin = store.string(forKey: CloudSyncEngine.Key.originDevice.rawValue)
        // Backwards compatibility for legacy clouds storing only `updatedAt` without `revision`.
        if remoteRevision == 0 {
            let legacyTimestamp = store.double(forKey: CloudSyncEngine.Key.updatedAt.rawValue)
            if legacyTimestamp > 0 { remoteRevision = 1 }
        }
        guard engine.shouldApplyRemote(revision: remoteRevision, origin: remoteOrigin) else { return }

        isApplyingRemote = true
        defer { isApplyingRemote = false }

        if let rawTone = store.string(forKey: CloudSyncEngine.Key.toneStyle.rawValue), let tone = ToneStyle(rawValue: rawTone) {
            settings.toneStyle = tone
        }
        if store.object(forKey: CloudSyncEngine.Key.spellCheck.rawValue) != nil {
            settings.spellCheck = store.bool(forKey: CloudSyncEngine.Key.spellCheck.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.restoreInvalidWords.rawValue) != nil {
            settings.restoreInvalidWords = store.bool(forKey: CloudSyncEngine.Key.restoreInvalidWords.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.quickStartConsonants.rawValue) != nil {
            settings.quickStartConsonants = store.bool(forKey: CloudSyncEngine.Key.quickStartConsonants.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.quickEndConsonants.rawValue) != nil {
            settings.quickEndConsonants = store.bool(forKey: CloudSyncEngine.Key.quickEndConsonants.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.keepEnglishWords.rawValue) != nil {
            settings.keepEnglishWords = store.bool(forKey: CloudSyncEngine.Key.keepEnglishWords.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.smartTypoRecovery.rawValue) != nil {
            settings.smartTypoRecovery = store.bool(forKey: CloudSyncEngine.Key.smartTypoRecovery.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.autoCapitalization.rawValue) != nil {
            settings.autoCapitalization = store.bool(forKey: CloudSyncEngine.Key.autoCapitalization.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.doubleSpacePeriod.rawValue) != nil {
            settings.doubleSpacePeriod = store.bool(forKey: CloudSyncEngine.Key.doubleSpacePeriod.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.smartPunctuationSpacing.rawValue) != nil {
            settings.smartPunctuationSpacing = store.bool(forKey: CloudSyncEngine.Key.smartPunctuationSpacing.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.autoNormalizeTeencode.rawValue) != nil {
            settings.autoNormalizeTeencode = store.bool(forKey: CloudSyncEngine.Key.autoNormalizeTeencode.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.shortcutsEnabled.rawValue) != nil {
            settings.shortcutsEnabled = store.bool(forKey: CloudSyncEngine.Key.shortcutsEnabled.rawValue)
        }
        if store.object(forKey: CloudSyncEngine.Key.shortcutsInEnglishMode.rawValue) != nil {
            settings.shortcutsInEnglishMode = store.bool(forKey: CloudSyncEngine.Key.shortcutsInEnglishMode.rawValue)
        }
        if let rawShortcuts = store.array(forKey: CloudSyncEngine.Key.shortcuts.rawValue) as? [[String: String]] {
            let incoming = CloudSyncEngine.authoritativeShortcuts(from: rawShortcuts)
            #if os(macOS)
            settings.shortcuts = incoming.map { SettingsStore.Shortcut(abbreviation: $0.abbreviation, expansion: $0.expansion) }
            #elseif os(iOS)
            settings.shortcuts = incoming.map { IOSKeyboardSettings.Shortcut(abbreviation: $0.abbreviation, expansion: $0.expansion) }
            #endif
        }
        if let customWords = store.array(forKey: CloudSyncEngine.Key.customEnglishWords.rawValue) as? [String] {
            settings.customEnglishWords = CloudSyncEngine.authoritativeWords(from: customWords)
        }

        let remotePinned = settings.syncClipboardPinnedICloud
            ? (store.array(forKey: CloudSyncEngine.Key.pinnedClipboard.rawValue) as? [[String: String]] ?? [])
            : []
        let remoteRecent = settings.syncClipboardRecentICloud
            ? (store.array(forKey: CloudSyncEngine.Key.recentClipboard.rawValue) as? [[String: String]])
            : nil
        if !remotePinned.isEmpty || remoteRecent != nil {
            settings.mergeClipboardFromCloud(pinned: remotePinned, recent: remoteRecent)
        }

        if settings.syncPersonalVocabularyICloud {
            let u = store.dictionary(forKey: CloudSyncEngine.Key.personalUnigrams.rawValue) as? [String: Int] ?? [:]
            let b = store.dictionary(forKey: CloudSyncEngine.Key.personalBigrams.rawValue) as? [String: Int] ?? [:]
            let t = store.dictionary(forKey: CloudSyncEngine.Key.personalTrigrams.rawValue) as? [String: Int] ?? [:]
            if !u.isEmpty || !b.isEmpty || !t.isEmpty {
                settings.mergePersonalFrequencyFromCloud(PersonalFrequency(unigrams: u, bigrams: b, trigrams: t))
            }
        }
    }
}
