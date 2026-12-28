import CVitekCore
import CVitekCoreHeaders
import Foundation
import Testing
import VitekEngine
import VitekSession

@Suite struct CVitekCoreTests {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func decodeCString(_ buf: [CChar]) -> String {
        buf.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    @Test func abiVersionAndDefaultsMatchRepository() throws {
        #expect(vitek_core_abi_version() == 1)
        let expectedVersion = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(String(cString: vitek_core_version()) == expectedVersion)

        let defaults = vitek_options_default()
        let swiftDefaults = EngineOptions()
        #expect(defaults.struct_size == UInt32(MemoryLayout<VitekOptions>.size))
        #expect((defaults.spell_check != 0) == swiftDefaults.spellCheck)
        #expect((defaults.restore_invalid_words != 0) == swiftDefaults.restoreInvalidWords)
        #expect((defaults.keep_english_words != 0) == swiftDefaults.keepEnglishWords)
        #expect((defaults.quick_telex_w != 0) == swiftDefaults.quickTelexW)
        #expect((defaults.smart_typo_recovery != 0) == swiftDefaults.smartTypoRecovery)
    }

    @Test func typingLifecycleShortcutsEscapeResumeAndCustomWords() {
        var opts = vitek_options_default()
        opts.automatically_detects_method = 1
        guard let handle = vitek_session_create(&opts) else {
            Issue.record("vitek_session_create returned nil")
            return
        }
        defer { vitek_session_destroy(handle) }

        #expect(vitek_session_is_vietnamese(handle))
        #expect(!vitek_session_is_composing(handle))

        // Register custom shortcut with {{cursor}} and custom English word
        "md".withCString { abbr in
            "[{{cursor}}](url)".withCString { exp in
                var abbrs: [UnsafePointer<CChar>?] = [abbr]
                var exps: [UnsafePointer<CChar>?] = [exp]
                #expect(vitek_session_set_shortcuts(handle, &abbrs, &exps, 1) == 1)
            }
        }
        "vitek".withCString { word in
            var words: [UnsafePointer<CChar>?] = [word]
            #expect(vitek_session_set_custom_english_words(handle, &words, 1) == 1)
        }

        var cmds = [VitekCommand](repeating: VitekCommand(), count: 8)
        var passThrough = false

        // Escape raw-key restore
        for ch in "vieetj" {
            _ = vitek_session_handle_key(handle, ch.unicodeScalars.first!.value, VITEK_EVENT_CHARACTER.rawValue, &passThrough, &cmds, 8)
        }
        #expect(vitek_session_is_composing(handle))
        var compBuf = [CChar](repeating: 0, count: 64)
        let compLen = vitek_session_composition(handle, &compBuf, 64)
        #expect(compLen > 0)
        #expect(decodeCString(compBuf) == "việt")

        let restoredCount = vitek_session_restore_raw_keys(handle, &cmds, 8)
        #expect(restoredCount == 1)
        #expect(String(cString: cmds[0].text_utf8!) == "vieetj")
        #expect(!vitek_session_is_composing(handle))

        // Resume committed word and edit tone
        #expect("viêt".withCString { vitek_session_resume(handle, $0) })
        let n = vitek_session_handle_key(handle, Character("j").unicodeScalars.first!.value, VITEK_EVENT_CHARACTER.rawValue, &passThrough, &cmds, 8)
        #expect(n == 1)
        #expect(String(cString: cmds[0].text_utf8!) == "việt")
        vitek_session_discard(handle)
        #expect(!vitek_session_is_composing(handle))

        // Shortcut with {{cursor}}
        for ch in "md " {
            let count = vitek_session_handle_key(handle, ch.unicodeScalars.first!.value, VITEK_EVENT_CHARACTER.rawValue, &passThrough, &cmds, 8)
            if ch == " " {
                #expect(count == 2)
                #expect(cmds[0].kind == VITEK_CMD_INSERT.rawValue)
                #expect(String(cString: cmds[0].text_utf8!) == "[](url) ")
                #expect(cmds[1].kind == VITEK_CMD_MOVE_CARET_LEFT.rawValue)
                #expect(cmds[1].back_utf16 == 7)
                #expect(cmds[1].back_chars == 7)
            }
        }

        // Toggle VI -> EN
        _ = vitek_session_set_vietnamese(handle, false, &cmds, 8)
        #expect(!vitek_session_is_vietnamese(handle))
    }

    @Test func suggestionsCalculatorEmojiAndHomophoneViaCABI() {
        guard let handle = vitek_session_create(nil) else {
            Issue.record("vitek_session_create returned nil")
            return
        }
        defer { vitek_session_destroy(handle) }

        var cands = [VitekCandidate](repeating: VitekCandidate(), count: 5)
        let calcCount = "=45k*12".withCString { ctx in
            "".withCString { pfx in
                vitek_session_suggest(handle, ctx, pfx, 3, &cands, 5)
            }
        }
        #expect(calcCount == 2)
        #expect(String(cString: cands[0].text_utf8!) == "540.000")
        #expect(cands[0].source == VITEK_CANDIDATE_CALCULATION.rawValue)
        #expect(String(cString: cands[1].text_utf8!) == "Năm trăm bốn mươi nghìn")
        #expect(String(cString: cands[0].expected_suffix_utf8!) == "=45k*12")

        let emojiCount = "Xin chào :cuoi".withCString { ctx in
            "".withCString { pfx in
                vitek_session_suggest(handle, ctx, pfx, 3, &cands, 5)
            }
        }
        #expect(emojiCount >= 1)
        #expect(cands[0].source == VITEK_CANDIDATE_EMOJI.rawValue)
        #expect(String(cString: cands[0].text_utf8!) == "😂")

        let fixCount = "chỉnh chu ".withCString { ctx in
            "".withCString { pfx in
                vitek_session_suggest(handle, ctx, pfx, 3, &cands, 5)
            }
        }
        #expect(fixCount >= 1)
        #expect(String(cString: cands[0].text_utf8!) == "chỉn chu")
        #expect(cands[0].source == VITEK_CANDIDATE_CORRECTION.rawValue)

        let completeCount = "cơ sở ".withCString { ctx in
            "".withCString { pfx in
                vitek_session_suggest_ex(handle, ctx, pfx, 5, true, &cands, 5)
            }
        }
        let completeTexts = (0..<Int(completeCount)).compactMap { cands[$0].text_utf8.map { String(cString: $0) } }
        #expect(completeTexts.contains("dữ liệu"))

        let suppressedCount = "tiếng".withCString { ctx in
            "tiếng".withCString { pfx in
                vitek_session_suggest_ex(handle, ctx, pfx, 5, true, &cands, 5)
            }
        }
        #expect(suppressedCount == 0)
    }

    @Test func conversionsSmartPunctuationAndNullSafety() {
        #expect(vitek_convert_text(nil, VITEK_CONVERT_STRIP_ACCENTS.rawValue, nil, 0) == -1)
        #expect(vitek_convert_text("abc", 999, nil, 0) == -1)
        #expect(vitek_session_is_vietnamese(nil) == false)
        #expect(vitek_session_resume(nil, "việt") == false)
        vitek_session_destroy(nil)

        let text = "Tôi yêu tiếng Việt"
        let needed = text.withCString { vitek_convert_text($0, VITEK_CONVERT_STRIP_ACCENTS.rawValue, nil, 0) }
        var buf = [CChar](repeating: 0, count: Int(needed) + 1)
        _ = text.withCString { vitek_convert_text($0, VITEK_CONVERT_STRIP_ACCENTS.rawValue, &buf, Int32(buf.count)) }
        #expect(decodeCString(buf) == "Toi yeu tieng Viet")

        let proofInput = "chỉnh chu và chia sẽ"
        let pNeed = proofInput.withCString { vitek_convert_text($0, VITEK_CONVERT_PROOFREAD_SPELLING.rawValue, nil, 0) }
        var pBuf = [CChar](repeating: 0, count: Int(pNeed) + 1)
        _ = proofInput.withCString { vitek_convert_text($0, VITEK_CONVERT_PROOFREAD_SPELLING.rawValue, &pBuf, Int32(pBuf.count)) }
        #expect(decodeCString(pBuf) == "chỉn chu và chia sẻ")

        let polishInput = "mng ơi ko chỉnh chu"
        let polNeed = polishInput.withCString { vitek_convert_text($0, VITEK_CONVERT_POLISH_VIETNAMESE.rawValue, nil, 0) }
        var polBuf = [CChar](repeating: 0, count: Int(polNeed) + 1)
        _ = polishInput.withCString { vitek_convert_text($0, VITEK_CONVERT_POLISH_VIETNAMESE.rawValue, &polBuf, Int32(polBuf.count)) }
        #expect(decodeCString(polBuf) == "Mọi người ơi không chỉn chu.")

        var calcBuf = [CChar](repeating: 0, count: 32)
        let calcLen = "=45k*12".withCString { vitek_inline_calculate($0, &calcBuf, 32) }
        #expect(calcLen > 0)
        #expect(decodeCString(calcBuf) == "540.000")

        #expect("Xin chào. ".withCString { vitek_smart_should_capitalize($0) })
        #expect(!"Tại TP. ".withCString { vitek_smart_should_capitalize($0) })
        #expect("chào bạn ".withCString { vitek_smart_should_snap_left(UInt32(UInt8(ascii: ",")), $0) })

        var punctBuf = [CChar](repeating: 0, count: 8)
        _ = "bạn khỏe không".withCString { vitek_smart_double_space_punctuation($0, &punctBuf, 8) }
        #expect(decodeCString(punctBuf) == "? ")

        let dirty = "{\"formatVersion\":1,\"exportedAt\":100,\"settings\":{\"toneStyle\":\"traditional\"},\"pinnedClipboard\":[{\"text\":\"ghp_1234567890abcdefghijklmnopqrstuvwx\",\"alias\":\"s\",\"ts\":1},{\"text\":\"482910\",\"alias\":\"otp\",\"ts\":2},{\"text\":\"Chào bạn\",\"alias\":\"ok\",\"ts\":3}]}"
        let bNeed = dirty.withCString { vitek_backup_validate_and_normalize($0, nil, 0) }
        #expect(bNeed > 0)
        var bBuf = [CChar](repeating: 0, count: Int(bNeed) + 1)
        _ = dirty.withCString { vitek_backup_validate_and_normalize($0, &bBuf, Int32(bBuf.count)) }
        let normalized = decodeCString(bBuf)
        #expect(!normalized.contains("ghp_") && !normalized.contains("482910") && normalized.contains("Chào bạn"))
        #expect("{\"formatVersion\":99}".withCString { vitek_backup_validate_and_normalize($0, nil, 0) } == -1)

        let incoming = "{\"formatVersion\":1,\"exportedAt\":200,\"settings\":{\"toneStyle\":\"modern\"},\"shortcuts\":{\"brb\":\"be right back\"}}"
        let mNeed = normalized.withCString { l in incoming.withCString { r in vitek_backup_merge(l, r, nil, 0) } }
        #expect(mNeed > 0)
        var mBuf = [CChar](repeating: 0, count: Int(mNeed) + 1)
        _ = normalized.withCString { l in incoming.withCString { r in vitek_backup_merge(l, r, &mBuf, Int32(mBuf.count)) } }
        let merged = decodeCString(mBuf)
        #expect(merged.contains("\"toneStyle\": \"modern\"") && merged.contains("\"brb\": \"be right back\""))
    }
}
