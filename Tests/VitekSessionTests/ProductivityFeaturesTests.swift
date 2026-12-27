import Testing
import VitekSession

@Suite struct ProductivityFeaturesTests {
    @Test func spellsOutVietnameseNumbersAndCurrencyAccurately() {
        #expect(VietnameseNumbers.spellOut("0") == "Không")
        #expect(VietnameseNumbers.spellOut("15") == "Mười lăm")
        #expect(VietnameseNumbers.spellOut("21") == "Hai mươi mốt")
        #expect(VietnameseNumbers.spellOut("24") == "Hai mươi tư")
        #expect(VietnameseNumbers.spellOut("105") == "Một trăm linh năm")
        #expect(VietnameseNumbers.spellOut("1.005") == "Một nghìn không trăm linh năm")
        #expect(VietnameseNumbers.spellOut("1.250.000") == "Một triệu hai trăm năm mươi nghìn")
        #expect(VietnameseNumbers.spellOut("1.250.000đ") == "Một triệu hai trăm năm mươi nghìn đồng")
        #expect(VietnameseNumbers.spellOut("-500000 VND") == "Âm năm trăm nghìn đồng")
        #expect(VietnameseNumbers.spellOut("1,5") == "Một phẩy năm")
        #expect(VietnameseNumbers.spellOut("0,5") == "Không phẩy năm")
        #expect(VietnameseNumbers.spellOut("1.2.3") == nil)
        #expect(VietnameseNumbers.spellOut("2026.12.03") == nil)
        #expect(VietnameseNumbers.spellOut("not-a-number") == nil)
        #expect(VietnameseNumbers.convertNumbersInText("Giá 50000 đồng") == "Giá năm mươi nghìn đồng")
    }

    @Test func evaluatesInlineCalculatorExpressionsAndSuggestsResults() {
        #expect(InlineCalculator.evaluate("=45000*12") == "540.000")
        #expect(InlineCalculator.evaluate("=45k*12") == "540.000")
        #expect(InlineCalculator.evaluate("=1.5tr/3") == "500.000")
        #expect(InlineCalculator.evaluate("=1.000*2") == "2.000")
        #expect(InlineCalculator.evaluate("=1,000*2") == "2.000")
        #expect(InlineCalculator.evaluate("=(120+80)*5") == "1.000")
        #expect(InlineCalculator.evaluate("=10/4") == "2,5")
        #expect(InlineCalculator.evaluate("=200*15%") == "30")
        #expect(InlineCalculator.evaluate("=10/0") == nil)
        #expect(InlineCalculator.evaluate("=123") == nil)

        let suggestions = WordPrediction.suggest(context: "Tổng tiền là =45k*12", prefix: "")
        #expect(suggestions.first?.text == "540.000")
        #expect(suggestions.first?.source == .calculation)
        #expect(suggestions.first?.replacementUTF16Length == "=45k*12".utf16.count)
        #expect(suggestions.first?.expectedReplacedSuffix == "=45k*12")
        #expect(suggestions.count == 2)
        #expect(suggestions[1].text == "Năm trăm bốn mươi nghìn")
        #expect(suggestions[1].source == .calculation)
        #expect(suggestions[1].replacementUTF16Length == "=45k*12".utf16.count)
        #expect(suggestions[1].expectedReplacedSuffix == "=45k*12")
    }

    @Test func shortcutPrefixCacheMatchesPriorityAndSharesIndices() {
        var entries: [String: String] = ["pre": "exact match"]
        for i in 0..<1_000 {
            entries["pre\(i)"] = "expansion \(i)"
        }
        entries["clip"] = "url={{clipboard}}"
        let base = Shortcuts(entries, clipboardProvider: { "initial" })
        #expect(base.usesClipboardMacro)
        #expect(base.candidateExpansions(forPrefix: "pre", limit: 3) == ["exact match", "expansion 0", "expansion 1"])

        let updated = base.withClipboardProvider { "https://example.com" }
        #expect(updated.usesClipboardMacro)
        #expect(updated.expansion(of: "clip") == "url=https://example.com")
        #expect(updated.candidateExpansions(forPrefix: "pre", limit: 3) == ["exact match", "expansion 0", "expansion 1"])

        let noClip = Shortcuts(["hi": "chào"])
        #expect(!noClip.usesClipboardMacro)
    }

    @Test func restoresVietnameseTrigramsAndExpandedHomophones() {
        #expect(DiacriticRestorer.restore("so tai khoan") == "số tài khoản")
        #expect(DiacriticRestorer.restore("bao cao tai chinh") == "báo cáo tài chính")
        #expect(DiacriticRestorer.restore("chuc mung sinh nhat") == "chúc mừng sinh nhật")

        var memory = PersonalFrequency()
        for _ in 0..<5 {
            memory.record(word: "bán", after: "hàng")
            memory.record(word: "lẻ", after: "bán", beforeThat: "hàng")
        }
        #expect(DiacriticRestorer.restore("hang ban le", personal: memory) == "hàng bán lẻ")

        #expect(WordPrediction.suggest(context: "chỉnh chu ", prefix: "").first?.text == "chỉn chu")
        #expect(WordPrediction.suggest(context: "dư giả ", prefix: "").first?.text == "dư dả")
        #expect(WordPrediction.suggest(context: "cọ sát ", prefix: "").first?.text == "cọ xát")
        #expect(WordPrediction.suggest(context: "chia sẽ ", prefix: "").first?.text == "chia sẻ")
    }

    @Test func resolvesAdvancedShortcutMacrosAndCursorOffset() {
        let ts = MacroTimestamp(year: 2026, month: 12, day: 3, hour: 9, minute: 5, weekday: 5)
        let shortcuts = Shortcuts(
            [
                "homnay": "{{weekday}}, {{iso_date}} ({{date}} {{time}})",
                "mdlink": "[{{cursor}}]({{clipboard}})",
                "guid": "{{uuid}}",
            ],
            timestampProvider: { ts },
            clipboardProvider: { "https://github.com/luongbinhf/viTek\n" },
            uuidProvider: { "1234-ABCD" }
        )

        #expect(shortcuts.expansion(of: "homnay") == "Thứ Năm, 2026-12-03 (03/12/2026 09:05)")
        #expect(shortcuts.expansion(of: "guid") == "1234-ABCD")

        let rawLink = shortcuts.expansion(of: "mdlink") ?? ""
        let extracted = Shortcuts.extractCursorOffset(from: rawLink)
        #expect(extracted.text == "[](https://github.com/luongbinhf/viTek)")
        #expect(extracted.utf16Backtrack == "](https://github.com/luongbinhf/viTek)".utf16.count)
        #expect(ShortcutPack.builtinPacks.count >= 3)
    }

    @Test func suggestsColonEmojiShortcodesAndHomophoneHints() {
        let emojis = WordPrediction.suggest(context: "Xin chào :cuoi", prefix: "")
        #expect(emojis.first?.source == .emoji)
        #expect(emojis.map(\.text).contains("😂"))
        #expect(emojis.first?.replacementUTF16Length == ":cuoi".utf16.count)

        let vn = WordPrediction.suggest(context: "Yêu :vn", prefix: "")
        #expect(vn.first?.text == "🇻🇳")

        // URL with `://` must NOT trigger colon emoji shortcodes
        #expect(WordPrediction.suggest(context: "https://cuoi", prefix: "").isEmpty)

        // Homophone hints surface non-intrusive standard Vietnamese spelling
        let fix = WordPrediction.suggest(context: "cần sử lý ", prefix: "")
        #expect(fix.first?.text == "xử lý")
        #expect(fix.first?.source == .correction)
        #expect(fix.first?.replacementUTF16Length == "sử lý ".utf16.count)

        let fixTitle = WordPrediction.suggest(context: "Bổ xung ", prefix: "")
        #expect(fixTitle.first?.text == "Bổ sung")
        #expect(fixTitle.first?.expectedReplacedSuffix == "Bổ xung ")

        let fixUpper = WordPrediction.suggest(context: "SỬ LÝ ", prefix: "")
        #expect(fixUpper.first?.text == "XỬ LÝ")

        // Homophone hints must not hijack mid-word composition (`prefix` non-empty)
        let midWord = WordPrediction.suggest(context: "cần sử lý", prefix: "lý")
        #expect(!midWord.contains { $0.source == .correction })

        // Utility tokens must respect `.code` mode and mismatched `prefix`
        #expect(WordPrediction.suggest(context: "abc :cuoi", prefix: "zz", mode: .code).isEmpty)
        #expect(WordPrediction.suggest(context: ":cuoi", prefix: "", mode: .code).isEmpty)

        // Every entry in HomophoneHints must map to a strictly different target
        #expect(HomophoneHints.allPairs.count >= 180)
        for (wrong, right) in HomophoneHints.allPairs {
            #expect(wrong != right, "identity homophone entry: \(wrong)")
        }

        // 3-word homophone & spelling corrections
        let voHinh = WordPrediction.suggest(context: "vô hình chung ", prefix: "")
        #expect(voHinh.first?.text == "vô hình trung")
        #expect(voHinh.first?.expectedReplacedSuffix == "vô hình chung ")
        let loiChinhTa = WordPrediction.suggest(context: "lổi chính tả ", prefix: "")
        #expect(loiChinhTa.first?.text == "lỗi chính tả")
        let dutKinhNghiem = WordPrediction.suggest(context: "dút kinh nghiệm ", prefix: "")
        #expect(dutKinhNghiem.first?.text == "rút kinh nghiệm")

        // Additional s/x, tr/ch, d/gi/r, hỏi/ngã, c/t coverage
        #expect(WordPrediction.suggest(context: "tập chung ", prefix: "").first?.text == "tập trung")
        #expect(WordPrediction.suggest(context: "sữa lỗi ", prefix: "").first?.text == "sửa lỗi")
        #expect(WordPrediction.suggest(context: "rủi do ", prefix: "").first?.text == "rủi ro")
        #expect(WordPrediction.suggest(context: "đặt biệt ", prefix: "").first?.text == "đặc biệt")
        #expect(WordPrediction.suggest(context: "bắc buộc ", prefix: "").first?.text == "bắt buộc")

        // Builtin office pack must not hijack the common Vietnamese word `ngay`
        let allPackAbbrs = ShortcutPack.builtinPacks.flatMap { $0.entries.map { $0.abbreviation.lowercased() } }
        #expect(!allPackAbbrs.contains("ngay"))
    }
}
