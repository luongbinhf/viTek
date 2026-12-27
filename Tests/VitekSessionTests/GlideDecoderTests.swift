import Testing
import VitekSession

@Suite struct GlideDecoderTests {
    @Test func decodesContinuousVietnameseSwipePathsWithNoiseKeys() {
        // Swiping v -> u -> i -> e -> r -> t on QWERTY should rank "việt" / "viết"
        let viet = GlideDecoder.decode(sampledKeys: Array("vuiert"))
        #expect(!viet.isEmpty)
        #expect(viet.contains { $0.text == "việt" || $0.text == "viết" })

        // Swiping k -> h -> j -> o -> b -> n -> g should decode "không"
        let khong = GlideDecoder.decode(sampledKeys: Array("khjobng"))
        #expect(khong.first?.text == "không")

        // Swiping n -> g -> u -> o -> i should decode "người"
        let nguoi = GlideDecoder.decode(sampledKeys: Array("nguoi"))
        #expect(nguoi.first?.text == "người")
    }

    @Test func usesPreviousWordContextAndCapitalization() {
        // After "cảm", swiping o -> n strongly prefers "ơn"
        let on = GlideDecoder.decode(sampledKeys: Array("on"), previousWords: ["cảm"])
        #expect(on.contains { $0.text == "ơn" })

        let cap = GlideDecoder.decode(sampledKeys: Array("xcvbin"), capitalizeFirst: true)
        #expect(cap.first?.text.first?.isUppercase == true)
    }

    @Test func tolerates2DAdjacentKeyDriftOnEndpointsAndInterior() {
        // Finger drifts to adjacent `y` instead of `u` while swiping `người` (`ngyoi`)
        let nguoiDrift = GlideDecoder.decode(sampledKeys: Array("ngyoi"))
        #expect(nguoiDrift.contains { $0.text == "người" })

        // Finger starts on adjacent `x` instead of `c` while swiping `chào` (`xhao`)
        let chaoDrift = GlideDecoder.decode(sampledKeys: Array("xhao"))
        #expect(chaoDrift.contains { $0.text == "chào" })
    }

    @Test func restoresVietnameseDiacriticsOfflineWithViterbiBigrams() {
        #expect(DiacriticRestorer.restore("hom nay troi rat dep") == "hôm nay trời rất đẹp")
        #expect(DiacriticRestorer.restore("Cam on ban rat nhieu!") == "Cảm ơn bạn rất nhiều!")
        #expect(DiacriticRestorer.restore("Toi yeu tieng Viet va bo go viTek") == "Tôi yêu tiếng Việt và bộ gõ viTek")
        #expect(DiacriticRestorer.restore("gui bao cao tai chinh qua github.com cho userName") == "gửi báo cáo tài chính qua github.com cho userName")
        #expect(DiacriticRestorer.restore("co so du lieu va hop dong lao dong") == "cơ sở dữ liệu và hợp đồng lao động")

        // English sentences and standalone English words must stay untouched
        #expect(DiacriticRestorer.restore("an apple") == "an apple")
        #expect(DiacriticRestorer.restore("an apple a day") == "an apple a day")
        #expect(DiacriticRestorer.restore("can you help me") == "can you help me")
        #expect(DiacriticRestorer.restore("you can do it") == "you can do it")
        #expect(DiacriticRestorer.restore("may I go") == "may I go")
        #expect(DiacriticRestorer.restore("on the table") == "on the table")
        #expect(DiacriticRestorer.restore("so do I") == "so do I")
        #expect(DiacriticRestorer.restore("ban") == "ban")
    }
}
