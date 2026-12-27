import Testing
import VitekSession

@Suite struct SmartPunctuationTests {
    @Test func detectsSentenceCapitalizationSkippingAbbreviations() {
        #expect(SmartPunctuation.shouldCapitalizeNext(before: ""))
        #expect(SmartPunctuation.shouldCapitalizeNext(before: "Xin chào. "))
        #expect(SmartPunctuation.shouldCapitalizeNext(before: "Thật sao? "))
        #expect(SmartPunctuation.shouldCapitalizeNext(before: "Tuyệt vời! "))
        #expect(SmartPunctuation.shouldCapitalizeNext(before: "Dòng một\n"))
        #expect(SmartPunctuation.shouldCapitalizeNext(before: "\"Xin chào.\" "))

        // Abbreviations and mid-sentence words should NOT capitalize
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "TP. "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "TS. "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "Mr. "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "e.g. "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "i.e. "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "v.v. "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "Xin chào "))
        #expect(!SmartPunctuation.shouldCapitalizeNext(before: "Xin chào, "))
    }

    @Test func choosesQuestionMarkOrPeriodOnDoubleSpace() {
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bạn khoẻ không") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Anh ăn cơm chưa") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Mấy giờ rồi ạ") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Cái này bao nhiêu tiền") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bạn đang đi đâu đấy") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Hôm nay trời đẹp nhỉ") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bạn đi rồi à") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Sao bạn không đi") == "? ")

        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Hôm nay trời rất đẹp") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Tôi đang viết báo cáo") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Tôi không") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Không có gì") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Không sao") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Không đâu") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Tôi mua dầu") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Ngoài kia có sao") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Tôi gặp chú") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Đây là loa") == ". ")

        // v2: vocative & polite tails
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bạn ăn cơm chưa anh") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Cái này bao nhiêu ạ") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Anh có rảnh không em") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Hôm nay trời đẹp nhỉ bạn") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Đi rồi à anh") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Đúng chứ") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Thật à") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Sao cơ") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Cho mình hỏi lịch họp chiều nay") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Xin hỏi đường ra bến xe") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bạn uống trà hay cà phê") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Họp sáng hay chiều") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Dùng Mac hay Windows") == "? ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Chọn cái này hay là cái kia") == "? ")

        // v2: non-question false-positive guards
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Đi đâu cũng được") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Ai cũng biết điều đó") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Sao cũng được") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Dù thế nào cũng ổn") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Khi nào xong thì báo mình nhé") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bao giờ rảnh thì ghé chơi") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Tôi không biết anh ấy đi đâu") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Chưa rõ khi nào có kết quả") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Mấy hôm nay trời đẹp") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Mấy bạn này làm tốt lắm") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Đẹp biết bao") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bài này hay quá") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Tôi thường hay đi bộ") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Bạn hãy làm đi") == ". ")
        #expect(SmartPunctuation.doubleSpacePunctuation(for: "Có gì đâu") == ". ")
    }

    @Test func snapsStraySpaceBeforePunctuationSafely() {
        #expect(SmartPunctuation.shouldSnapPunctuationLeft(",", contextBeforeCaret: "Xin chào bạn "))
        #expect(SmartPunctuation.shouldSnapPunctuationLeft("?", contextBeforeCaret: "Bạn khoẻ không "))
        #expect(!SmartPunctuation.shouldSnapPunctuationLeft(",", contextBeforeCaret: "Xin chào bạn"))
        #expect(!SmartPunctuation.shouldSnapPunctuationLeft(",", contextBeforeCaret: "Xin chào  "))
        #expect(!SmartPunctuation.shouldSnapPunctuationLeft("a", contextBeforeCaret: "Xin chào "))
    }

    @Test func autoPunctuatesUnpunctuatedVietnamesePassage() {
        let input = """
        hôm nay trời rất đẹp nhưng mà đường hơi đông
        bạn đã ăn cơm chưa
        dự án tiến triển tốt tuy nhiên cần kiểm tra lại hiệu năng
        """
        let expected = """
        Hôm nay trời rất đẹp, nhưng mà đường hơi đông.
        Bạn đã ăn cơm chưa?
        Dự án tiến triển tốt, tuy nhiên cần kiểm tra lại hiệu năng.
        """
        #expect(SmartPunctuation.autoPunctuatePassage(input) == expected)

        // URLs, domains, abbreviations, and `những` must never be corrupted
        #expect(SmartPunctuation.autoPunctuatePassage("tôi dùng github.com hằng ngày") == "Tôi dùng github.com hằng ngày.")
        #expect(SmartPunctuation.autoPunctuatePassage("đây là v.v. và các thứ khác") == "Đây là v.v. và các thứ khác.")
        #expect(SmartPunctuation.autoPunctuatePassage("tôi rất nhớ những ngày xưa") == "Tôi rất nhớ những ngày xưa.")
        #expect(SmartPunctuation.autoPunctuatePassage("xem https://example.com/?q=abc đi bạn") == "Xem https://example.com/?q=abc đi bạn.")
    }

    @Test func englishAutoLearnerPromotesRepeatedEscapeUndos() {
        var learner = EnglishAutoLearner(threshold: 2)
        // First Esc undo records count 1 (not yet promoted)
        #expect(learner.recordEscapeUndo(rawKeys: "loom", composed: "lôm") == nil)
        #expect(learner.undoCounts["loom"] == 1)

        // Second Esc undo promotes "loom" and clears tracking counter
        #expect(learner.recordEscapeUndo(rawKeys: "Loom", composed: "Lôm") == "loom")
        #expect(learner.undoCounts["loom"] == nil)

        // Already-known English words or identical strings are ignored
        #expect(learner.recordEscapeUndo(rawKeys: "test", composed: "tét") == nil)
        #expect(learner.recordEscapeUndo(rawKeys: "abc", composed: "abc") == nil)
        #expect(learner.recordEscapeUndo(rawKeys: "loom", composed: "lôm", existingCustomWords: ["loom"]) == nil)

        // Core Telex modifier sequences must NEVER be learned across repeated Esc undos
        for (raw, composed) in [("dd", "đ"), ("uw", "ư"), ("aw", "ă"), ("ow", "ơ"), ("as", "á"), ("af", "à"), ("oo", "ô"), ("ee", "ê"), ("uws", "ứ")] {
            #expect(learner.recordEscapeUndo(rawKeys: raw, composed: composed) == nil)
            #expect(learner.recordEscapeUndo(rawKeys: raw, composed: composed) == nil)
        }
    }

    @Test func inputSessionOptionallyAutoNormalizesTeencodeRealtime() {
        let session = InputSession(autoNormalizeTeencode: true)
        #expect(SimulatedTextField.result(of: "Ko ddc mng owi ", session: session) == "Không được mọi người ơi ")
        // Real Vietnamese words must never be corrupted in live mode
        #expect(SimulatedTextField.result(of: "vij bunf phai ", session: InputSession(autoNormalizeTeencode: true)) == "vị bùn phai ")
        // Ambiguous contextual abbreviations must not misfire in live mode without look-ahead
        #expect(SimulatedTextField.result(of: "lamf 5 s ", session: InputSession(autoNormalizeTeencode: true)) == "làm 5 s ")
        #expect(SimulatedTextField.result(of: "mai 8h30 ", session: InputSession(autoNormalizeTeencode: true)) == "mai 8h30 ")
        // Explicit shortcut still takes precedence over teencode
        let withShortcut = InputSession(shortcuts: Shortcuts(["ko": "chẳng"]), autoNormalizeTeencode: true)
        #expect(SimulatedTextField.result(of: "ko ", session: withShortcut) == "chẳng ")
    }
}
