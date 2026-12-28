import Testing
import VitekSession

@Suite struct VitekBackupTests {
    @Test func roundTripVietnameseAndEscapesDeterministically() throws {
        let bundle = VitekBackupBundle(
            exportedAt: 1_735_000_123,
            settings: ["toneStyle": "modern", "method": "telex"],
            shortcuts: [
                "md": "[{{cursor}}](https://example.com)",
                "sig": "Trân trọng,\n\"viTek\" \\ v1",
            ],
            customEnglishWords: ["TypeScript", "vitek", "VITEK", "  Kubernetes  "],
            pinnedClipboard: [
                ClipboardItem(text: "Chào bạn, hẹn gặp 9h nhé!", alias: "Lời chào", isPinned: true, timestamp: 100),
                ClipboardItem(text: "Tạm không ghim", alias: "", isPinned: false, timestamp: 101),
            ]
        )

        let encoded = bundle.encode()
        #expect(!encoded.contains("Tạm không ghim"))
        let decoded = try VitekBackupBundle.decode(encoded)

        #expect(decoded.formatVersion == VitekBackupBundle.currentFormatVersion)
        #expect(decoded.exportedAt == 1_735_000_123)
        #expect(decoded.settings == ["method": "telex", "toneStyle": "modern"])
        #expect(decoded.shortcuts["md"] == "[{{cursor}}](https://example.com)")
        #expect(decoded.shortcuts["sig"] == "Trân trọng,\n\"viTek\" \\ v1")
        #expect(decoded.customEnglishWords == ["kubernetes", "typescript", "vitek"])
        #expect(decoded.pinnedClipboard.count == 1)
        #expect(decoded.pinnedClipboard[0].text == "Chào bạn, hẹn gặp 9h nhé!")
        #expect(decoded.pinnedClipboard[0].alias == "Lời chào")
        #expect(decoded.encode() == encoded)
    }

    @Test func secretFilteringOnEncodeAndDecode() throws {
        let secrets = [
            "ghp_1234567890abcdefghijklmnopqrstuvwx",
            "sk-1234567890abcdefghijklmnopqrstuvwx",
            "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U",
            "-----BEGIN RSA PRIVATE KEY-----\nMIIEowIBAAKCAQEA",
            "482910",
        ]
        var items = secrets.enumerated().map {
            ClipboardItem(text: $1, alias: "secret\($0)", isPinned: true, timestamp: $0 + 1)
        }
        items.append(ClipboardItem(text: "Địa chỉ văn phòng Hà Nội", alias: "VP", isPinned: true, timestamp: 99))

        let bundle = VitekBackupBundle(exportedAt: 500, pinnedClipboard: items)
        let json = bundle.encode()
        for secret in secrets {
            #expect(!json.contains(secret))
        }
        #expect(json.contains("Địa chỉ văn phòng Hà Nội"))

        // Also enforce filtering when decoding an externally crafted JSON file containing secrets.
        let crafted = """
        {
          "formatVersion": 1,
          "exportedAt": 500,
          "pinnedClipboard": [
            {"text": "ghp_1234567890abcdefghijklmnopqrstuvwx", "alias": "tok", "ts": 10},
            {"text": "Xin chào \\uD83D\\uDE00", "alias": "ok", "ts": 20}
          ]
        }
        """
        let decoded = try VitekBackupBundle.decode(crafted)
        #expect(decoded.pinnedClipboard.count == 1)
        #expect(decoded.pinnedClipboard[0].text == "Xin chào 😀")
    }

    @Test func rejectsMalformedAndUnsupportedVersions() {
        #expect(throws: VitekBackupError.unsupportedVersion(99)) {
            _ = try VitekBackupBundle.decode("{\"formatVersion\": 99}")
        }
        #expect(throws: VitekBackupError.missingField("formatVersion")) {
            _ = try VitekBackupBundle.decode("{\"settings\": {}}")
        }
        #expect(throws: VitekBackupError.malformedJSON("trailing characters")) {
            _ = try VitekBackupBundle.decode("{\"formatVersion\": 1} junk")
        }
    }

    @Test func deterministicMergeRespectsTimestampPrecedence() {
        let local = VitekBackupBundle(
            exportedAt: 100,
            settings: ["toneStyle": "traditional", "keepLocal": "yes"],
            shortcuts: ["ko": "không", "dc": "được"],
            customEnglishWords: ["vitek", "swift"],
            pinnedClipboard: [
                ClipboardItem(text: "Mẫu email A", alias: "A cũ", isPinned: true, timestamp: 10),
                ClipboardItem(text: "Mẫu email B", alias: "B", isPinned: true, timestamp: 50),
            ]
        )
        let incoming = VitekBackupBundle(
            exportedAt: 200,
            settings: ["toneStyle": "modern", "theme": "dark"],
            shortcuts: ["ko": "không nhé", "brb": "be right back"],
            customEnglishWords: ["rust", "swift"],
            pinnedClipboard: [
                ClipboardItem(text: "Mẫu email A", alias: "A mới", isPinned: true, timestamp: 150),
                ClipboardItem(text: "Mẫu email C", alias: "C", isPinned: true, timestamp: 120),
            ]
        )

        let merged = VitekBackupBundle.merge(local: local, incoming: incoming)
        #expect(merged.exportedAt == 200)
        #expect(merged.settings["toneStyle"] == "modern")
        #expect(merged.settings["keepLocal"] == "yes")
        #expect(merged.settings["theme"] == "dark")
        #expect(merged.shortcuts["ko"] == "không nhé")
        #expect(merged.shortcuts["dc"] == "được")
        #expect(merged.shortcuts["brb"] == "be right back")
        #expect(merged.customEnglishWords == ["rust", "swift", "vitek"])
        #expect(merged.pinnedClipboard.map(\.text) == ["Mẫu email A", "Mẫu email C", "Mẫu email B"])
        #expect(merged.pinnedClipboard[0].alias == "A mới")
    }
}
