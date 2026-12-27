import Testing
import VitekSession

@Suite struct CloudSyncEngineTests {
    @Test func authoritativePullDoesNotResurrectDeletedShortcutsOrCustomWords() {
        var deviceA = CloudSyncEngine(deviceID: "device-A")
        var deviceB = CloudSyncEngine(deviceID: "device-B")

        let initial = CloudSyncEngine.Snapshot(
            shortcuts: [
                ShortcutEntry(abbreviation: "ko", expansion: "không"),
                ShortcutEntry(abbreviation: "dc", expansion: "được"),
            ],
            customEnglishWords: ["vitek", "qoder"]
        )
        let plan1 = deviceA.preparePush(snapshot: initial, currentRemoteRevision: 0)
        #expect(plan1 != nil)
        #expect(plan1?.nextRevision == 1)

        let bAccepted1 = deviceB.shouldApplyRemote(revision: 1, origin: deviceA.deviceID)
        #expect(bAccepted1)
        var bShortcuts = CloudSyncEngine.authoritativeShortcuts(from: plan1!.shortcuts)
        var bWords = CloudSyncEngine.authoritativeWords(from: plan1!.customEnglishWords)
        #expect(bShortcuts.count == 2)
        #expect(bWords.count == 2)

        bShortcuts.removeAll { $0.abbreviation == "dc" }
        bWords.removeAll { $0 == "qoder" }
        let deletedSnap = CloudSyncEngine.Snapshot(shortcuts: bShortcuts, customEnglishWords: bWords)
        let plan2 = deviceB.preparePush(snapshot: deletedSnap, currentRemoteRevision: 1)
        #expect(plan2?.nextRevision == 2)

        let aAccepted2 = deviceA.shouldApplyRemote(revision: 2, origin: deviceB.deviceID)
        #expect(aAccepted2)
        let aShortcutsAfter = CloudSyncEngine.authoritativeShortcuts(from: plan2!.shortcuts)
        let aWordsAfter = CloudSyncEngine.authoritativeWords(from: plan2!.customEnglishWords)
        #expect(aShortcutsAfter.map(\.abbreviation) == ["ko"])
        #expect(aWordsAfter == ["vitek"])
    }

    @Test func monotonicRevisionsSurviveClockSkewAndEchoSuppression() {
        var deviceA = CloudSyncEngine(deviceID: "device-A")
        let plan = deviceA.preparePush(snapshot: CloudSyncEngine.Snapshot(), currentRemoteRevision: 5)
        #expect(plan?.nextRevision == 6)

        let selfEcho = deviceA.shouldApplyRemote(revision: 6, origin: "device-A")
        let older = deviceA.shouldApplyRemote(revision: 5, origin: "device-B")
        let newer = deviceA.shouldApplyRemote(revision: 7, origin: "device-B")
        #expect(!selfEcho)
        #expect(!older)
        #expect(newer)
    }

    @Test func disablingSubTogglesEmitsExplicitKeyRemovals() {
        var engine = CloudSyncEngine(deviceID: "device-A")
        let optedOut = CloudSyncEngine.Snapshot(
            pinnedClipboard: nil,
            recentClipboard: nil,
            personalVocabulary: nil
        )
        let plan = engine.preparePush(snapshot: optedOut, currentRemoteRevision: 0)
        #expect(plan != nil)
        #expect(plan!.removedKeys.contains(.pinnedClipboard))
        #expect(plan!.removedKeys.contains(.recentClipboard))
        #expect(plan!.removedKeys.contains(.personalUnigrams))
        #expect(plan!.removedKeys.contains(.personalBigrams))
        #expect(plan!.removedKeys.contains(.personalTrigrams))
    }

    @Test func accountChangeResetAllowsPullingLowerRevision() {
        var engine = CloudSyncEngine(deviceID: "device-A")
        let first = engine.shouldApplyRemote(revision: 42, origin: "old-device")
        let blocked = engine.shouldApplyRemote(revision: 3, origin: "new-account-device")
        #expect(first)
        #expect(!blocked)

        engine.resetForAccountChange()
        let accepted = engine.shouldApplyRemote(revision: 3, origin: "new-account-device")
        #expect(accepted)
    }

    @Test func quotaGuardCapsCountsAndRejectsOversizedPayloads() {
        var engine = CloudSyncEngine(deviceID: "device-A")
        let manyShortcuts = (0..<450).map { ShortcutEntry(abbreviation: "k\($0)", expansion: "val\($0)") }
        let manyWords = (0..<700).map { "word\($0)" }
        let bounded = engine.preparePush(
            snapshot: CloudSyncEngine.Snapshot(shortcuts: manyShortcuts, customEnglishWords: manyWords),
            currentRemoteRevision: 0
        )
        #expect(bounded != nil)
        #expect(bounded!.shortcuts.count == CloudSyncEngine.maxShortcuts)
        #expect(bounded!.customEnglishWords.count == CloudSyncEngine.maxCustomWords)

        let hugePinned = (0..<300).map { ["text": String(repeating: "x", count: 2048), "ts": "\($0)"] }
        let oversized = engine.preparePush(
            snapshot: CloudSyncEngine.Snapshot(pinnedClipboard: hugePinned),
            currentRemoteRevision: 1
        )
        #expect(oversized == nil)
    }
}
