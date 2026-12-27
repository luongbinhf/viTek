import Testing
import VitekEngine
import VitekSession

@Suite struct HostPolicyTests {
    @Test func languageModeResolverEnforcesPrecedence() {
        let excluded: Set<String> = ["com.apple.Terminal"]
        // Excluded app MUST stay English even if perAppModes has a stale `true` entry
        #expect(!LanguageModeResolver.effectiveVietnamese(
            globalEnabled: true,
            bundleID: "com.apple.Terminal",
            excludedBundleIDs: excluded,
            rememberAppMode: true,
            perAppModes: ["com.apple.Terminal": true]
        ))

        // Focus filter and secure input always force English
        #expect(!LanguageModeResolver.effectiveVietnamese(
            globalEnabled: true,
            focusPreferEnglish: true,
            bundleID: "com.apple.Notes",
            rememberAppMode: true,
            perAppModes: ["com.apple.Notes": true]
        ))
        #expect(!LanguageModeResolver.effectiveVietnamese(
            globalEnabled: true,
            isSecureInput: true,
            bundleID: "com.apple.Notes"
        ))
        #expect(!LanguageModeResolver.effectiveVietnamese(
            globalEnabled: true,
            isStructuredASCIIField: true
        ))

        // Non-excluded app honors per-app memory when enabled, else global
        #expect(!LanguageModeResolver.effectiveVietnamese(
            globalEnabled: true,
            bundleID: "com.apple.dt.Xcode",
            excludedBundleIDs: excluded,
            rememberAppMode: true,
            perAppModes: ["com.apple.dt.Xcode": false]
        ))
        #expect(LanguageModeResolver.effectiveVietnamese(
            globalEnabled: true,
            bundleID: "com.apple.dt.Xcode",
            excludedBundleIDs: excluded,
            rememberAppMode: false,
            perAppModes: ["com.apple.dt.Xcode": false]
        ))
    }

    @Test func touchInputRouterHandlesTwoThumbOverlapWithoutCrossTalk() {
        var router = TouchInputRouter()
        // Thumb A presses 't' (index 4), Thumb B presses 'h' (index 15) before Thumb A lifts
        router.begin(touchID: 1, keyIndex: 4, x: 10, y: 10)
        router.begin(touchID: 2, keyIndex: 15, x: 20, y: 10)
        #expect(router.activeTouchCount == 2)

        // Thumb A lifts first -> MUST commit 't' (index 4), NEVER 'h' (index 15)
        #expect(router.end(touchID: 1, insideOrigin: true) == .commitKey(keyIndex: 4))
        // Thumb B slides to index 16 then lifts -> commits index 16
        router.updateSlide(touchID: 2, hoveredKeyIndex: 16, flick: nil)
        #expect(router.end(touchID: 2, insideOrigin: false) == .commitKey(keyIndex: 16))
        #expect(router.activeTouchCount == 0)
    }

    @Test func touchInputRouterSupportsOneFingerAccentStripAndSuppressesBaseKey() {
        var router = TouchInputRouter()
        router.begin(touchID: 10, keyIndex: 10, x: 10, y: 10)
        let activated = router.activateAccentStrip(forKeyIndex: 10, variants: ["a", "á", "à", "ả", "ã", "ạ"])
        #expect(activated == 10)

        // Sliding to variant index 1 ("á") and releasing commits ONLY "á", never base key
        router.selectAccent(touchID: 10, variantIndex: 1)
        #expect(router.end(touchID: 10, insideOrigin: true) == .commitAccent("á"))

        // Second-finger tap consumes strip so releasing the original finger does not emit base key
        router.begin(touchID: 11, keyIndex: 10, x: 10, y: 10)
        router.activateAccentStrip(forKeyIndex: 10, variants: ["a", "á"])
        router.consumeActiveAccentStrips()
        #expect(router.end(touchID: 11, insideOrigin: true) == .suppressed)
    }

    @Test func touchInputRouterSuppressesTrailingBackspaceAfterKeyRepeat() {
        var router = TouchInputRouter()
        router.begin(touchID: 20, keyIndex: 28, x: 5, y: 5)
        router.markDidRepeat(forKeyIndex: 28)
        #expect(router.end(touchID: 20, insideOrigin: true) == .suppressed)
    }

    @Test func secretFilterCatchesJWTBearerAssignmentsAndCloudRecentMerge() {
        #expect(ClipboardHistory.looksLikeSecret("Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.signature12345678"))
        #expect(ClipboardHistory.looksLikeSecret("export OPENAI_API_KEY=\"sk-proj-1234567890abcdefghijklmnop\""))
        #expect(ClipboardHistory.looksLikeSecret("{\"token\":\"ghp_1234567890abcdefghijklmnopqrstuv\"}"))
        #expect(ClipboardHistory.looksLikeSecret("-----BEGIN RSA PRIVATE KEY-----\nMIIE..."))
        #expect(!ClipboardHistory.looksLikeSecret("Xin chào bạn, hẹn gặp 9h nhé!"))
        #expect(!ClipboardHistory.looksLikeSecret("https://github.com/luongbinhf/viTek"))

        var history = ClipboardHistory()
        history.mergeCloud(
            pinned: [],
            recent: [
                ["text": "Ghi chú bình thường", "ts": "100"],
                ["text": "Bearer sk-proj-1234567890abcdefghijklmnop", "ts": "101"],
            ]
        )
        #expect(history.items.map(\.text) == ["Ghi chú bình thường"])
    }
}
