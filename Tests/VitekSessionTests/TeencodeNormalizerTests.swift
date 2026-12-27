import Testing
import VitekSession

@Suite struct TeencodeNormalizerTests {
    @Test func normalizesCommonChatAbbreviationsAndPreservesCase() {
        #expect(TeencodeNormalizer.normalize("Ko đc đâu mng ơi, mik mún về quá rùi!") == "Không được đâu mọi người ơi, mình muốn về quá rồi!")
        #expect(TeencodeNormalizer.normalize("KO ĐC LUN") == "KHÔNG ĐƯỢC LUÔN")
        #expect(TeencodeNormalizer.normalize("hnay a đi làm vs e nhé, tks a nhìu") == "hôm nay anh đi làm với em nhé, cảm ơn anh nhiều")
        #expect(TeencodeNormalizer.normalize("mng ơi mai 8h30 họp tại cty nhé") == "mọi người ơi mai 8 giờ 30 họp tại công ty nhé")
        // Real Vietnamese words must stay intact
        #expect(TeencodeNormalizer.normalize("vị bùn phai màu") == "vị bùn phai màu")
    }

    @Test func disambiguatesContextDependentAbbreviations() {
        // đk -> được / đăng ký / điều kiện
        #expect(TeencodeNormalizer.normalize("có đk ko?") == "có được không?")
        #expect(TeencodeNormalizer.normalize("nhớ đk tài khoản sớm nhé") == "nhớ đăng ký tài khoản sớm nhé")
        #expect(TeencodeNormalizer.normalize("đủ đk tham gia rồi") == "đủ điều kiện tham gia rồi")

        // bt -> biết / bình thường / bài tập
        #expect(TeencodeNormalizer.normalize("mình ko bt chuyện đó") == "mình không biết chuyện đó")
        #expect(TeencodeNormalizer.normalize("thấy cũng bt mà") == "thấy cũng bình thường mà")
        #expect(TeencodeNormalizer.normalize("tối nay phải làm bt toán") == "tối nay phải làm bài tập toán")

        // bh -> bây giờ / bao giờ / bảo hiểm
        #expect(TeencodeNormalizer.normalize("bh mấy giờ rồi?") == "bây giờ mấy giờ rồi?")
        #expect(TeencodeNormalizer.normalize("bh mới xong việc?") == "bao giờ mới xong việc?")
        #expect(TeencodeNormalizer.normalize("nhớ đóng bh y tế nhé") == "nhớ đóng bảo hiểm y tế nhé")

        // dc -> địa chỉ vs được
        #expect(TeencodeNormalizer.normalize("gửi dc nhà cho mình nhé") == "gửi địa chỉ nhà cho mình nhé")
        #expect(TeencodeNormalizer.normalize("làm thế có dc ko") == "làm thế có được không")

        // bn -> bao nhiêu vs bạn
        #expect(TeencodeNormalizer.normalize("món này hết bn tiền?") == "món này hết bao nhiêu tiền?")
        #expect(TeencodeNormalizer.normalize("chào bn nhé") == "chào bạn nhé")

        // ck -> chuyển khoản vs chồng
        #expect(TeencodeNormalizer.normalize("em vừa ck tiền cho anh rồi") == "em vừa chuyển khoản tiền cho anh rồi")
        #expect(TeencodeNormalizer.normalize("hai vợ ck đi chơi") == "hai vợ chồng đi chơi")

        // mk -> mật khẩu vs mình
        #expect(TeencodeNormalizer.normalize("cho xin mk wifi với") == "cho xin mật khẩu wifi với")
        #expect(TeencodeNormalizer.normalize("mk đang trên đường về") == "mình đang trên đường về")
    }

    @Test func decodesMorphologicalRulesAndElongations() {
        #expect(TeencodeNormalizer.normalize("fải đi fòng họp ngay") == "phải đi phòng họp ngay")
        #expect(TeencodeNormalizer.normalize("mìh đag rất vuiiiii và thấy đẹpppppp wáaaaa") == "mình đang rất vui và thấy đẹp quá")
        #expect(TeencodeNormalizer.normalize("đj chơi với chj cho zui") == "đi chơi với chị cho vui")
        #expect(TeencodeNormalizer.normalize("thik làm nhah cho sạk sẽ") == "thích làm nhanh cho sạch sẽ")
    }

    @Test func protectsURLsEmailsCodeIdentifiersAndEnglishSentences() {
        let technical = "Xem https://github.com/ko/bt hoặc gửi a@b.com cho userName và snake_case_bt rồi push code!"
        #expect(TeencodeNormalizer.normalize(technical) == technical)

        let english = "Please check a file with the team and push to main"
        #expect(TeencodeNormalizer.normalize(english) == english)

        // Math, comparisons, and already-prefixed weekdays must not be mangled
        #expect(TeencodeNormalizer.normalize("A vs B") == "A vs B")
        #expect(TeencodeNormalizer.normalize("version 1 vs 2") == "version 1 vs 2")
        #expect(TeencodeNormalizer.normalize("c = a + b") == "c = a + b")
        #expect(TeencodeNormalizer.normalize("thứ t2 tới thứ t6") == "thứ t2 tới thứ t6")
    }
}

@Suite struct TeencodeSuggestionTests {
    @Test func ambiguousTeencodeSurfacesAsSuggestionsInsteadOfAutoReplacing() {
        // `dk` typed mid-word should offer both common expansions as non-intrusive suggestions,
        // while never auto-replacing at Space in live InputSession.
        let suggestions = WordPrediction.suggest(context: "nhớ dk", prefix: "dk", limit: 5)
        #expect(suggestions.contains { $0.text == "đăng ký" })
        #expect(suggestions.contains { $0.text == "được" })

        let dkLive = InputSession(autoNormalizeTeencode: true)
        #expect(SimulatedTextField.result(of: "dk ", session: dkLive) == "dk ")

        // Code policy / technical connectors must never receive teencode suggestions
        let inCode = WordPrediction.suggest(context: "const dk", prefix: "dk", mode: .code)
        #expect(!inCode.contains { $0.text == "đăng ký" })
        #expect(!inCode.contains { $0.text == "được" })

        // URL / technical token context must stay clean
        let inUrl = WordPrediction.suggest(context: "https://site.com/dk", prefix: "dk")
        #expect(!inUrl.contains { $0.text == "đăng ký" })
    }
}
