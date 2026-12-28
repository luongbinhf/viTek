import Foundation
import VitekEngine
import VitekSession

// Reproducible accuracy & quality evaluation suite for viTek (`swift run -c release vitek-eval`).
// Evaluates three core pillars without external network or platform dependencies:
//   1. Vietnamese Telex/VNI orthography, delayed marks, Quick Telex (`viw`/`yw`/`uyw`), and `uô ↔ ươ` switching.
//   2. Bilingual Vietnamese-English code-switching, technical tokens, and oracle `ContextLanguageHint` disambiguation.
//   3. Long-range semantic domain reranking (`SemanticRanker` + `WordPrediction`) and smart shortcut mining.

struct TypingCase {
    let name: String
    let keys: String
    let expected: String
    var options: EngineOptions = EngineOptions()
    var contextHint: ContextLanguageHint = .automatic
}

func typeSequence(_ input: String, options: EngineOptions = EngineOptions(), contextHint: ContextLanguageHint = .automatic) -> String {
    var engine = VitekEngine(options: options)
    engine.contextHint = contextHint
    var session = InputSession(engine: engine)
    var buffer = ""
    var marked: String?

    for ch in input {
        let isWordSep = ch == " " || ch == "." || ch == "," || ch == ":" || ch == "/" || ch == "-" || ch == "_"
        let output = session.handle(.character(ch))
        if isWordSep, contextHint != .automatic {
            // Re-apply test-level contextHint across word boundaries when explicitly specified
            session.engine.contextHint = contextHint
        }
        for cmd in output.commands {
            switch cmd {
            case .insert(let text):
                marked = nil
                buffer += text
            case .mark(let text):
                marked = text
            case .moveCaretLeft:
                break
            }
        }
        if output.passThrough {
            if let currentMarked = marked {
                buffer += currentMarked
                marked = nil
            }
            buffer.append(ch)
        }
    }
    let tail = session.flush()
    for cmd in tail {
        if case .insert(let text) = cmd {
            marked = nil
            buffer += text
        }
    }
    if let currentMarked = marked {
        buffer += currentMarked
    }
    return buffer
}

var quickWOptions = EngineOptions()
quickWOptions.quickTelexW = true

var traditionalOptions = EngineOptions()
traditionalOptions.toneStyle = .traditional

var vniOptions = EngineOptions(inputMethod: .vni)
var autoOptions = EngineOptions(automaticallyDetectsMethod: true)

let orthographyCases: [TypingCase] = [
    // Core Telex & delayed marks
    TypingCase(name: "telex_standard_sentence", keys: "Tooi yeeu tieengs Vieetj Nam", expected: "Tôi yêu tiếng Việt Nam"),
    TypingCase(name: "telex_delayed_marks", keys: "nguoifw khuyeenr nghieeng giuwax", expected: "người khuyển nghiêng giữa"),
    TypingCase(name: "telex_delayed_uo_compound", keys: "chuowngf trinhf dduwowcj thuwjc hieenj", expected: "chường trình được thực hiện"),
    TypingCase(name: "telex_qu_gi_clusters", keys: "quar giar quyeets gieengs", expected: "quả giả quyết giếng"),
    TypingCase(name: "telex_modern_tone", keys: "hoaf khoer thuys tuys", expected: "hoà khoẻ thuý tuý"),
    TypingCase(name: "telex_traditional_tone", keys: "hoaf khoer thuys", expected: "hòa khỏe thúy", options: traditionalOptions),
    // Smooth bidirectional compound vowel transitions (uô ↔ ươ, ă ↔ â)
    TypingCase(name: "switch_uo_to_uow_tuong", keys: "tuoongw", expected: "tương"),
    TypingCase(name: "switch_uo_to_uow_with_tone", keys: "muooiwf buoonfw", expected: "mười bườn"),
    TypingCase(name: "switch_uow_to_uo_tuong", keys: "tuowngo", expected: "tuông"),
    TypingCase(name: "switch_uow_to_uo_with_tone", keys: "muowifo duowcjo", expected: "muồi duộc"),
    TypingCase(name: "switch_aw_aa_bidirectional", keys: "trawnga traangw", expected: "trâng trăng"),
    // High-speed 100+ WPM transposition recovery + English protection
    TypingCase(name: "typo_recovery_coda_gn_hn_hc", keys: "tieegns dduowgnf mihnf chihns thihcs bahcj", expected: "tiếng đường mình chính thích bạch"),
    TypingCase(name: "typo_recovery_glide_uoi", keys: "nguwiof nguiowf muwiof", expected: "người người mười"),
    TypingCase(name: "typo_recovery_english_safe", keys: "signs designs reigns foreign john", expected: "signs designs reigns foreign john"),
    // Quick Telex W: iê, yê, uyê + double-w undo
    TypingCase(name: "quick_telex_ie", keys: "viwtj tiwngs kiwmr", expected: "việt tiếng kiểm", options: quickWOptions),
    TypingCase(name: "quick_telex_ye_uye", keys: "ywus ywn quywts chuywnj nguywnx tuywts", expected: "yếu yên quyết chuyện nguyễn tuyết", options: quickWOptions),
    TypingCase(name: "quick_telex_undo_ww", keys: "viww yww chuyww", expected: "viw yw chuyw", options: quickWOptions),
    // Double-key undo & tone replacement
    TypingCase(name: "telex_double_undo", keys: "vieetjj tooo ddd tuyss", expected: "viêtj too dd tuys"),
    TypingCase(name: "telex_tone_override_and_z", keys: "tooisrfz tooisj", expected: "tôi tội"),
    // VNI orthography
    TypingCase(name: "vni_sentence", keys: "Tie61ng Vie65t ra61t muo75t ma2", expected: "Tiếng Việt rất mượt mà", options: vniOptions),
    TypingCase(name: "vni_clusters", keys: "Truo72ng D9a5i ho5c Ba1ch khoa Ha2 No65i", expected: "Trường Đại học Bách khoa Hà Nội", options: vniOptions),
]

let bilingualCases: [TypingCase] = [
    TypingCase(name: "mixed_devops_sentence", keys: "reset server vaf check docker container nhes", expected: "reset server và check docker container nhé"),
    TypingCase(name: "mixed_git_workflow", keys: "review pull request treen github truwowcs khi deploy", expected: "review pull request trên github trước khi deploy"),
    TypingCase(name: "identifier_camelcase_preserved", keys: "bieens userName vaf parseRequestData giuwx nguyeen", expected: "biến userName và parseRequestData giữ nguyên"),
    TypingCase(name: "url_and_path_preserved", keys: "https://github.com/luongbinhf/viTek", expected: "https://github.com/luongbinhf/viTek"),
    TypingCase(name: "english_words_with_mark_letters", keys: "server express browser window raw format", expected: "server express browser window raw format"),
    // ANE Context Hint disambiguation: English context keeps ambiguous words raw
    TypingCase(name: "ane_english_hint_ambiguous_words", keys: "max tax bus box mix six raw has see", expected: "max tax bus box mix six raw has see", contextHint: .english),
    // ANE Context Hint disambiguation: Vietnamese context composes Vietnamese syllables normally
    TypingCase(name: "ane_vietnamese_hint_syllables", keys: "mas tas hoor ddi lafm sowms", expected: "má tá hổ đi làm sớm", contextHint: .vietnamese),
    // Explicit override `tets` still produces `tét` while `test` stays `test`
    TypingCase(name: "test_vs_tets_intent", keys: "chayj test xong rooif tets thuwr", expected: "chạy test xong rồi tét thử"),
    // Everyday developer & office short words that previously collided with Telex (production auto-detect mode)
    TypingCase(name: "dev_short_words_preserved", keys: "xem docs vaf check diff treen cors cho backend nhes", expected: "xem docs và check diff trên cors cho backend nhé", options: autoOptions),
    TypingCase(name: "repeated_f_english_words", keys: "xem buff vaf diff cho staff vaf stuff nhes", expected: "xem buff và diff cho staff và stuff nhé"),
    TypingCase(name: "dev_cli_and_keywords", keys: "fix bug for app vaof git add run dev env api log", expected: "fix bug for app vào git add run dev env api log"),
    TypingCase(name: "ane_english_seen_boom", keys: "have seen the boom", expected: "have seen the boom", contextHint: .english),
]

struct RankingCase {
    let name: String
    let context: String
    let prefix: String
    let expectedInTop3: String
}

let rankingCases: [RankingCase] = [
    RankingCase(
        name: "domain_tech_long_range",
        context: "Hệ thống máy chủ cơ sở dữ liệu đám mây đang cần kiểm thử bảo mật, nên hôm nay nhóm sẽ viết tài ",
        prefix: "l",
        expectedInTop3: "liệu"
    ),
    RankingCase(
        name: "domain_business_contract",
        context: "Phòng kế toán đang đối chiếu hóa đơn doanh thu và rà soát hợp ",
        prefix: "đ",
        expectedInTop3: "đồng"
    ),
    RankingCase(
        name: "domain_health_hospital",
        context: "Bác sĩ khám lâm sàng xét nghiệm máu tại bệnh ",
        prefix: "v",
        expectedInTop3: "viện"
    ),
    RankingCase(
        name: "domain_education_university",
        context: "Sinh viên đại học nghiên cứu tài liệu và bảo vệ luận ",
        prefix: "v",
        expectedInTop3: "văn"
    ),
    RankingCase(
        name: "phrase_tri_tue_nhan_tao",
        context: "Ứng dụng mô hình trí tuệ nhân ",
        prefix: "",
        expectedInTop3: "tạo"
    ),
    RankingCase(
        name: "phrase_co_so_du_lieu",
        context: "Sao lưu hệ thống cơ sở dữ ",
        prefix: "",
        expectedInTop3: "liệu"
    ),
]

struct SuiteReport: Codable {
    let suite: String
    let passed: Int
    let total: Int
    let accuracyPercent: Double
    let failures: [String]
}

func runTypingSuite(name: String, cases: [TypingCase]) -> SuiteReport {
    var passed = 0
    var failures: [String] = []
    for item in cases {
        let actual = typeSequence(item.keys, options: item.options, contextHint: item.contextHint)
        if actual == item.expected {
            passed += 1
        } else {
            failures.append("\(item.name): expected '\(item.expected)', got '\(actual)'")
        }
    }
    let pct = cases.isEmpty ? 100.0 : (Double(passed) / Double(cases.count)) * 100.0
    return SuiteReport(suite: name, passed: passed, total: cases.count, accuracyPercent: pct, failures: failures)
}

func runRankingSuite() -> (report: SuiteReport, top1Count: Int) {
    var passedTop3 = 0
    var passedTop1 = 0
    var failures: [String] = []
    for item in rankingCases {
        let candidates = WordPrediction.suggest(context: item.context + item.prefix, prefix: item.prefix, limit: 5)
        let top3 = candidates.prefix(3).map { $0.text.lowercased() }
        let target = item.expectedInTop3.lowercased()
        if top3.first == target {
            passedTop1 += 1
        }
        if top3.contains(target) {
            passedTop3 += 1
        } else {
            failures.append("\(item.name): expected '\(item.expectedInTop3)' in top-3, got \(top3)")
        }
    }

    // Also verify SemanticRanker domain classification & PersonalFrequency shortcut mining
    let techDomain = SemanticRanker.inferDomain(from: "triển khai server docker database api mã nguồn mở")
    let bizDomain = SemanticRanker.inferDomain(from: "chuyển khoản ngân hàng thanh toán hóa đơn thuế doanh thu")
    var memory = PersonalFrequency()
    for _ in 0..<5 {
        memory.record(word: "ơn", after: "cảm")
        memory.record(word: "bạn", after: "ơn", beforeThat: "cảm")
    }
    let mined = memory.suggestedShortcuts(minCount: 4, limit: 3)

    var extraChecks = 0
    let extraTotal = 3
    if techDomain == .technology { extraChecks += 1 } else { failures.append("semantic_domain_tech: got \(String(describing: techDomain))") }
    if bizDomain == .business { extraChecks += 1 } else { failures.append("semantic_domain_biz: got \(String(describing: bizDomain))") }
    if mined.contains(where: { $0.abbreviation == "cob" && $0.phrase == "cảm ơn bạn" }) {
        extraChecks += 1
    } else {
        failures.append("shortcut_mining_cob: missing expected 'cob -> cảm ơn bạn'")
    }

    let total = rankingCases.count + extraTotal
    let passed = passedTop3 + extraChecks
    let pct = (Double(passed) / Double(total)) * 100.0
    return (SuiteReport(suite: "semantic_and_mining", passed: passed, total: total, accuracyPercent: pct, failures: failures), passedTop1)
}

let orthographyReport = runTypingSuite(name: "orthography_telex_vni", cases: orthographyCases)
let bilingualReport = runTypingSuite(name: "bilingual_codeswitch", cases: bilingualCases)
let (rankingReport, top1Hits) = runRankingSuite()

func runTransformSuite(name: String, checks: [(name: String, actual: String, expected: String)], threshold: Double = 100.0) -> (SuiteReport, Bool) {
    var passed = 0
    var failures: [String] = []
    for item in checks {
        if item.actual == item.expected {
            passed += 1
        } else {
            failures.append("\(item.name): expected '\(item.expected)', got '\(item.actual)'")
        }
    }
    let pct = checks.isEmpty ? 100.0 : (Double(passed) / Double(checks.count)) * 100.0
    return (SuiteReport(suite: name, passed: passed, total: checks.count, accuracyPercent: pct, failures: failures), pct >= threshold)
}

func runBoolSuite(name: String, checks: [(name: String, ok: Bool, detail: String)], threshold: Double = 100.0) -> (SuiteReport, Bool) {
    var passed = 0
    var failures: [String] = []
    for item in checks {
        if item.ok {
            passed += 1
        } else {
            failures.append("\(item.name): \(item.detail)")
        }
    }
    let pct = checks.isEmpty ? 100.0 : (Double(passed) / Double(checks.count)) * 100.0
    return (SuiteReport(suite: name, passed: passed, total: checks.count, accuracyPercent: pct, failures: failures), pct >= threshold)
}

let diacriticChecks: [(String, String, String)] = [
    ("co_so_du_lieu", DiacriticRestorer.restore("co so du lieu"), "cơ sở dữ liệu"),
    ("so_tai_khoan", DiacriticRestorer.restore("so tai khoan"), "số tài khoản"),
    ("bao_cao_tai_chinh", DiacriticRestorer.restore("bao cao tai chinh"), "báo cáo tài chính"),
    ("chuc_mung_sinh_nhat", DiacriticRestorer.restore("chuc mung sinh nhat"), "chúc mừng sinh nhật"),
    ("toi_yeu_tieng_viet", DiacriticRestorer.restore("toi yeu tieng viet"), "tôi yêu tiếng việt"),
    ("hom_nay_troi_dep", DiacriticRestorer.restore("hom nay troi rat dep"), "hôm nay trời rất đẹp"),
    ("xin_chao_moi_nguoi", DiacriticRestorer.restore("xin chao moi nguoi"), "xin chào mọi người"),
    ("hop_dong_lao_dong", DiacriticRestorer.restore("hop dong lao dong"), "hợp đồng lao động"),
    ("pure_english_preserved", DiacriticRestorer.restore("please check the server status"), "please check the server status"),
    ("url_and_camel_preserved", DiacriticRestorer.restore("xem tai https://github.com/luongbinhf/viTek parseData"), "xem tại https://github.com/luongbinhf/viTek parseData"),
]
let (diacriticReport, diacriticOK) = runTransformSuite(name: "diacritic_restoration", checks: diacriticChecks, threshold: 90.0)

let teencodeChecks: [(String, String, String)] = [
    ("passage_core", TeencodeNormalizer.normalize("mng ơi hnay ko đi học"), "mọi người ơi hôm nay không đi học"),
    ("passage_elongation", TeencodeNormalizer.normalize("đẹpppp quáaaaa"), "đẹp quá"),
    ("passage_morphology_f", TeencodeNormalizer.normalize("mìh fải đi"), "mình phải đi"),
    ("passage_contextual_dk", TeencodeNormalizer.normalize("đk tài khoản mới"), "đăng ký tài khoản mới"),
    ("passage_contextual_dc", TeencodeNormalizer.normalize("gửi dc nhà cho mình"), "gửi địa chỉ nhà cho mình"),
    ("live_skips_ambiguous_dk", TeencodeNormalizer.normalizeWord("dk", options: .live) ?? "dk", "dk"),
    ("live_skips_valid_syllable_ban", TeencodeNormalizer.normalizeWord("ban", options: .live) ?? "ban", "ban"),
    ("english_safe_keep", TeencodeNormalizer.normalize("check server and pull request"), "check server and pull request"),
]
let (teencodeReport, teencodeOK) = runTransformSuite(name: "teencode_normalization", checks: teencodeChecks, threshold: 100.0)

let punctuationChecks: [(String, Bool, String)] = [
    ("question_khong", SmartPunctuation.isLikelyVietnameseQuestion("bạn khỏe không"), "expected question"),
    ("question_bao_nhieu", SmartPunctuation.isLikelyVietnameseQuestion("cái này giá bao nhiêu"), "expected question"),
    ("question_vocative", SmartPunctuation.isLikelyVietnameseQuestion("Bạn ăn cơm chưa anh"), "expected question"),
    ("question_polite_hoi", SmartPunctuation.isLikelyVietnameseQuestion("Cho mình hỏi lịch họp chiều nay"), "expected question"),
    ("question_choice_hay", SmartPunctuation.isLikelyVietnameseQuestion("Bạn uống trà hay cà phê"), "expected question"),
    ("non_question_khong_sao", !SmartPunctuation.isLikelyVietnameseQuestion("không sao"), "expected statement"),
    ("non_question_khong_co_gi", !SmartPunctuation.isLikelyVietnameseQuestion("không có gì"), "expected statement"),
    ("non_question_di_dau_cung", !SmartPunctuation.isLikelyVietnameseQuestion("Đi đâu cũng được"), "expected statement"),
    ("non_question_khong_biet", !SmartPunctuation.isLikelyVietnameseQuestion("Tôi không biết anh ấy đi đâu"), "expected statement"),
    ("non_question_may_hom_nay", !SmartPunctuation.isLikelyVietnameseQuestion("Mấy hôm nay trời đẹp"), "expected statement"),
    ("non_question_hay_qua", !SmartPunctuation.isLikelyVietnameseQuestion("Bài này hay quá"), "expected statement"),
    ("non_question_hay_lam_di", !SmartPunctuation.isLikelyVietnameseQuestion("Bạn hãy làm đi"), "expected statement"),
    ("cap_after_period", SmartPunctuation.shouldCapitalizeNext(before: "Xin chào. "), "expected capitalize"),
    ("no_cap_after_tp", !SmartPunctuation.shouldCapitalizeNext(before: "Tại TP. "), "expected no capitalize"),
    ("no_cap_after_vv", !SmartPunctuation.shouldCapitalizeNext(before: "sách, vở v.v. "), "expected no capitalize"),
    ("snap_comma_left", SmartPunctuation.shouldSnapPunctuationLeft(",", contextBeforeCaret: "chào bạn "), "expected snap left"),
    ("passage_punct", SmartPunctuation.autoPunctuatePassage("hôm nay trời đẹp nhưng tôi bận") == "Hôm nay trời đẹp, nhưng tôi bận.", "got \(SmartPunctuation.autoPunctuatePassage("hôm nay trời đẹp nhưng tôi bận"))"),
]
let (punctuationReport, punctuationOK) = runBoolSuite(name: "smart_punctuation", checks: punctuationChecks, threshold: 100.0)

let glideChao = GlideDecoder.decode(sampledKeys: Array("chao"), limit: 3).map(\.text)
let glideViet = GlideDecoder.decode(sampledKeys: Array("viet"), previousWords: ["tiếng"], limit: 3).map(\.text)
let glideNam = GlideDecoder.decode(sampledKeys: Array("nam"), previousWords: ["việt"], limit: 3).map(\.text)
let calcDual = WordPrediction.suggest(context: "=45k*12", prefix: "", limit: 3).map(\.text)
let homophoneFix = WordPrediction.suggest(context: "chỉnh chu ", prefix: "", limit: 3).first?.text
let homophoneShare = WordPrediction.suggest(context: "chia sẽ ", prefix: "", limit: 3).first?.text
let homophone3Word = WordPrediction.suggest(context: "vô hình chung ", prefix: "", limit: 3).first?.text
let completePhrase = WordPrediction.suggest(context: "cơ sở ", prefix: "", limit: 5, completePhrases: true).map(\.text)
let utilityChecks: [(String, Bool, String)] = [
    ("glide_chao", glideChao.contains("chào"), "got \(glideChao)"),
    ("glide_viet_ctx", glideViet.contains("việt"), "got \(glideViet)"),
    ("glide_nam_ctx", glideNam.contains("nam"), "got \(glideNam)"),
    ("calc_numeric", calcDual.first == "540.000", "got \(calcDual)"),
    ("calc_spelled", calcDual.contains("Năm trăm bốn mươi nghìn"), "got \(calcDual)"),
    ("number_spellout_currency", VietnameseNumbers.spellOut("1.250.000đ") == "Một triệu hai trăm năm mươi nghìn đồng", "spellOut mismatch"),
    ("homophone_chin_chu", homophoneFix == "chỉn chu", "got \(String(describing: homophoneFix))"),
    ("homophone_chia_se", homophoneShare == "chia sẻ", "got \(String(describing: homophoneShare))"),
    ("homophone_3word_vo_hinh_chung", homophone3Word == "vô hình trung", "got \(String(describing: homophone3Word))"),
    ("complete_phrase_du_lieu", completePhrase.contains("dữ liệu"), "got \(completePhrase)"),
]
let (utilityReport, utilityOK) = runBoolSuite(name: "glide_and_utilities", checks: utilityChecks, threshold: 100.0)

let allReports = [orthographyReport, bilingualReport, rankingReport, diacriticReport, teencodeReport, punctuationReport, utilityReport]

// MARK: - Held-Out Out-of-Sample Evaluation Suites (Phase B)

let heldOutQuestions: [(sentence: String, isQuestion: Bool)] = [
    // 30 real-world everyday Vietnamese questions
    ("Hôm nay bạn có đi họp không", true),
    ("Tài liệu này gửi cho ai", true),
    ("Bao giờ dự án này ra mắt", true),
    ("Khi nào bạn rảnh để trao đổi", true),
    ("Bạn đang ở đâu vậy", true),
    ("Sao hôm nay hệ thống chạy chậm thế", true),
    ("Cái này tính phí bao nhiêu", true),
    ("Chúng ta nên chọn phương án nào", true),
    ("Tại sao bản cập nhật bị lỗi", true),
    ("Bạn đã kiểm tra email chưa", true),
    ("Mấy giờ cuộc họp bắt đầu", true),
    ("Cho mình hỏi địa chỉ văn phòng", true),
    ("Xin hỏi làm sao để khôi phục dữ liệu", true),
    ("Bạn chọn cà phê hay trà sữa", true),
    ("Cuối tuần này đi Đà Lạt hay Vũng Tàu", true),
    ("Cái này đúng chứ", true),
    ("Anh về tới nhà chưa ạ", true),
    ("Hôm qua vui không em", true),
    ("Giá này đã gồm thuế chưa chị", true),
    ("Thế này là xong rồi à", true),
    ("Thật không đấy", true),
    ("Mình làm cách này được không bạn", true),
    ("Bạn có thích giao diện mới không", true),
    ("Phiên bản này hỗ trợ Linux không", true),
    ("Đi ăn trưa chưa mọi người", true),
    ("Có cần sao lưu trước khi nâng cấp không", true),
    ("Ai sẽ phụ trách phần kiểm thử", true),
    ("Nên dùng Telex hay VNI", true),
    ("Đây có phải bản chính thức không", true),
    ("Bạn cần thêm gì nữa không ạ", true),
    // 30 tricky non-question statements using question-like words
    ("Không có gì phải lo lắng cả", false),
    ("Mấy ngày nay thời tiết mát mẻ", false),
    ("Đọc cuốn sách này hay lắm", false),
    ("Tôi không biết anh ấy đi đâu", false),
    ("Ai cũng thích cách làm này", false),
    ("Sao cũng được tùy bạn quyết định", false),
    ("Đi đâu cũng nhớ mang theo áo mưa", false),
    ("Tôi thường hay uống trà vào buổi sáng", false),
    ("Mọi người hãy kiểm tra kỹ trước khi gửi", false),
    ("Có gì đâu mà phải bận tâm", false),
    ("Chưa rõ khi nào có thông báo mới", false),
    ("Bao giờ rảnh thì ghé qua nhà chơi", false),
    ("Khi nào hoàn thành thì báo cho nhóm", false),
    ("Dù thế nào chúng ta vẫn giữ tiến độ", false),
    ("Anh ấy không hề nói gì về chuyện đó", false),
    ("Cảm ơn bạn đã hỗ trợ nhiệt tình", false),
    ("Hôm nay nhóm đã hoàn tất báo cáo", false),
    ("Mấy bạn mới làm việc rất chăm chỉ", false),
    ("Khung cảnh buổi sáng đẹp biết bao", false),
    ("Không sao đâu mọi chuyện rồi sẽ ổn", false),
    ("Nó không hoạt động đúng như mong đợi", false),
    ("Không thể bỏ qua bước kiểm thử tự động", false),
    ("Tôi chưa từng gặp lỗi nào như vậy", false),
    ("Bản thiết kế mới trông rất gọn gàng", false),
    ("Nhóm đang tối ưu tốc độ phản hồi", false),
    ("Sản phẩm đã sẵn sàng phát hành", false),
    ("Chúc mọi người một tuần làm việc hiệu quả", false),
    ("Cậu bé hay kể chuyện cười cho cả lớp", false),
    ("Không cần vội cứ làm từ từ thôi", false),
    ("Tôi muốn hỏi thêm một chút về lịch trình", false),
]

var qTP = 0, qFP = 0, qTN = 0, qFN = 0
var qFailures: [String] = []
for item in heldOutQuestions {
    let pred = SmartPunctuation.isLikelyVietnameseQuestion(item.sentence)
    switch (item.isQuestion, pred) {
    case (true, true): qTP += 1
    case (false, false): qTN += 1
    case (false, true):
        qFP += 1
        qFailures.append("FP: '\(item.sentence)'")
    case (true, false):
        qFN += 1
        qFailures.append("FN: '\(item.sentence)'")
    }
}
let qPrecision = (qTP + qFP) == 0 ? 1.0 : Double(qTP) / Double(qTP + qFP)
let qRecall = (qTP + qFN) == 0 ? 1.0 : Double(qTP) / Double(qTP + qFN)
let qF1 = (qPrecision + qRecall) == 0 ? 0.0 : 2.0 * qPrecision * qRecall / (qPrecision + qRecall)
let questionHeldOutReport = SuiteReport(
    suite: "question_intent_heldout",
    passed: qTP + qTN,
    total: heldOutQuestions.count,
    accuracyPercent: (Double(qTP + qTN) / Double(heldOutQuestions.count)) * 100.0,
    failures: qFailures
)
let questionHeldOutOK = qF1 >= 0.95 && qPrecision >= 0.95 && qRecall >= 0.95

let cleanProseCases: [String] = [
    "Hệ thống xử lý dữ liệu hoạt động ổn định và chính xác trong suốt quá trình triển khai.",
    "Đội ngũ kỹ thuật cần kiểm tra kỹ lưỡng trước khi phát hành bản cập nhật mới.",
    "Chúng tôi cam kết chia sẻ kinh nghiệm thực tế và luôn sẵn sàng hỗ trợ người dùng.",
    "Bác sĩ khuyến cáo duy trì dinh dưỡng cân bằng và tập luyện thể dục mỗi ngày.",
    "Mọi vấn đề phát sinh đều được giải quyết nhanh chóng, rõ ràng và minh bạch.",
    "Bản báo cáo tài chính quý này cho thấy năng suất và hiệu suất đều tăng trưởng tốt.",
    "Hợp đồng lao động quy định đầy đủ trách nhiệm và quyền lợi của hai bên.",
    "Chương trình đào tạo giúp học viên trau dồi kỹ năng và nâng cao năng lực chuyên môn.",
    "Sản phẩm hướng đến trải nghiệm mượt mà, gọn gàng và dễ hiểu cho mọi đối tượng.",
    "Tài liệu hướng dẫn giải thích cặn kẽ cách cài đặt và sử dụng bàn phím tiếng Việt.",
    "Việc sao lưu dữ liệu định kỳ giúp giảm thiểu rủi ro và đảm bảo an toàn thông tin.",
    "Trân trọng cảm ơn quý khách đã đồng hành và đóng góp ý kiến xây dựng sản phẩm.",
]

let misspelledCases: [(String, String)] = [
    ("Cần sử lý nhanh vấn đề này.", "Cần xử lý nhanh vấn đề này."),
    ("Nhóm sẽ bổ xung thêm tài liệu hướng dẫn.", "Nhóm sẽ bổ sung thêm tài liệu hướng dẫn."),
    ("Đây là một kết quả suất sắc!", "Đây là một kết quả xuất sắc!"),
    ("Vô hình chung điều này gây khó khăn.", "Vô hình trung điều này gây khó khăn."),
    ("Xin vui lòng chia sẽ bài viết này.", "Xin vui lòng chia sẻ bài viết này."),
    ("CHỈNH CHU VÀ XẮP XẾP LẠI HỒ XƠ", "CHỈN CHU VÀ SẮP XẾP LẠI HỒ SƠ"),
    ("Kỷ Thuật viên đã kiễm tra kỷ lưỡng.", "Kỹ Thuật viên đã kiểm tra kỹ lưỡng."),
    ("Xem chi tiết tại https://example.com/su_ly nhé, đừng để lổi chính tả.", "Xem chi tiết tại https://example.com/su_ly nhé, đừng để lỗi chính tả."),
    ("Cần sửa chửa giao diện để hổ trợ người dùng tốt hơn.", "Cần sửa chữa giao diện để hỗ trợ người dùng tốt hơn."),
    ("Dút kinh nghiệm từ lần chiển khai trước.", "Rút kinh nghiệm từ lần triển khai trước."),
    ("Mọi thông tin phải rỏ ràng và chính sác.", "Mọi thông tin phải rõ ràng và chính xác."),
    ("Liên hệ user@example.com để được giải quyếc — dải quyết ngay.", "Liên hệ user@example.com để được giải quyếc — giải quyết ngay."),
]

var pCleanPass = 0
var pMisspelledPass = 0
var pFailures: [String] = []
for s in cleanProseCases {
    let actual = HomophoneHints.proofread(s)
    if actual == s {
        pCleanPass += 1
    } else {
        pFailures.append("FALSE_EDIT: '\(s)' -> '\(actual)'")
    }
}
for (input, expected) in misspelledCases {
    let actual = HomophoneHints.proofread(input)
    if actual == expected {
        pMisspelledPass += 1
    } else {
        pFailures.append("MISS: '\(input)' -> expected '\(expected)', got '\(actual)'")
    }
}
let proofreadReport = SuiteReport(
    suite: "proofread_heldout",
    passed: pCleanPass + pMisspelledPass,
    total: cleanProseCases.count + misspelledCases.count,
    accuracyPercent: (Double(pCleanPass + pMisspelledPass) / Double(cleanProseCases.count + misspelledCases.count)) * 100.0,
    failures: pFailures
)
let proofreadPrecision = Double(pCleanPass) / Double(cleanProseCases.count)
let proofreadRecall = Double(pMisspelledPass) / Double(misspelledCases.count)
let proofreadOK = proofreadPrecision == 1.0 && proofreadRecall >= 0.95

let polishChecks: [(String, String, String)] = [
    ("teencode_and_homophone", TextConverter.convert("mng ơi hnay ko chỉnh chu", mode: .polishVietnameseSentence), "Mọi người ơi hôm nay không chỉn chu."),
    ("question_polish", TextConverter.convert("bạn khỏe ko", mode: .polishVietnameseSentence), "Bạn khoẻ không?"),
    ("clause_comma_and_typo", TextConverter.convert("hôm nay trời đẹp nhưng tôi chưa xắp xếp xong", mode: .polishVietnameseSentence), "Hôm nay trời đẹp, nhưng tôi chưa sắp xếp xong."),
    ("tone_modern_polish", TextConverter.convert("tối qua trời hòa bình và khỏe mạnh", mode: .polishVietnameseSentence), "Tối qua trời hoà bình và khoẻ mạnh."),
    ("polite_share", TextConverter.convert("nhờ mng chia sẽ giúp mình nhé", mode: .polishVietnameseSentence), "Nhờ mọi người chia sẻ giúp mình nhé."),
    ("vocative_question", TextConverter.convert("anh ăn cơm chưa ạ", mode: .polishVietnameseSentence), "Anh ăn cơm chưa ạ?"),
    ("choice_question", TextConverter.convert("bạn dùng mac hay windows", mode: .polishVietnameseSentence), "Bạn dùng mac hay windows?"),
    ("tech_fix", TextConverter.convert("cần sử lý lổi chính tả ngay", mode: .polishVietnameseSentence), "Cần xử lý lỗi chính tả ngay."),
    ("url_preserved", TextConverter.convert("xem tại https://github.com/luongbinhf/viTek nhé", mode: .polishVietnameseSentence), "Xem tại https://github.com/luongbinhf/viTek nhé."),
    ("clean_statement", TextConverter.convert("dự án đã sẵn sàng phát hành", mode: .polishVietnameseSentence), "Dự án đã sẵn sàng phát hành."),
    ("support_typo", TextConverter.convert("cảm ơn đã hổ trợ nhiệt tình", mode: .polishVietnameseSentence), "Cảm ơn đã hỗ trợ nhiệt tình."),
    ("summary_typo", TextConverter.convert("báo cáo cần chính sác và ngắn gộn", mode: .polishVietnameseSentence), "Báo cáo cần chính xác và ngắn gọn."),
]
let (polishReport, polishOK) = runTransformSuite(name: "complete_sentence_polish", checks: polishChecks, threshold: 90.0)

let completePhraseCases: [(String, String, String)] = [
    ("co_so", "cơ sở ", "dữ liệu"),
    ("cham_soc", "chăm sóc ", "sức khỏe"),
    ("bao_ve", "bảo vệ ", "môi trường"),
    ("hop_dong", "hợp đồng ", "lao động"),
    ("tri_tue", "trí tuệ ", "nhân tạo"),
    ("phat_trien", "phát triển ", "bền vững"),
    ("quan_ly", "quản lý ", "dự án"),
    ("chinh_sach", "chính sách ", "bảo hành"),
    ("chuong_trinh", "chương trình ", "đào tạo"),
    ("kiem_soat", "kiểm soát ", "phiên bản"),
    ("giao_dien", "giao diện ", "người dùng"),
    ("cong_nghe", "giải pháp công nghệ ", "thông tin"),
    ("bien_doi", "biến đổi ", "khí hậu"),
    ("chuc_mung", "chúc mừng ", "năm mới"),
]
var cpHit1 = 0, cpHit3 = 0
var cpMRRSum = 0.0
var cpFailures: [String] = []
for (name, ctx, expected) in completePhraseCases {
    let cands = WordPrediction.suggest(context: ctx, prefix: "", limit: 5, completePhrases: true).map { $0.text.lowercased() }
    if let rankIdx = cands.firstIndex(of: expected) {
        cpMRRSum += 1.0 / Double(rankIdx + 1)
        if rankIdx == 0 { cpHit1 += 1 }
        if rankIdx < 3 { cpHit3 += 1 }
    } else {
        cpFailures.append("\(name): expected '\(expected)' in top-5, got \(cands)")
    }
}
let cpSuppressionInputs = ["tiếng", "người", "Việt", "tr", "ch", "ab"]
var cpSuppressed = 0
for w in cpSuppressionInputs {
    let out = WordPrediction.suggest(context: w, prefix: w, limit: 5, completePhrases: true)
    if out.isEmpty {
        cpSuppressed += 1
    } else {
        cpFailures.append("suppress(\(w)): expected empty, got \(out.map(\.text))")
    }
}
let cpMRR = cpMRRSum / Double(completePhraseCases.count)
let cpTotal = completePhraseCases.count + cpSuppressionInputs.count
let cpPassed = cpHit3 + cpSuppressed
let completePhraseReport = SuiteReport(
    suite: "complete_phrase_heldout",
    passed: cpPassed,
    total: cpTotal,
    accuracyPercent: (Double(cpPassed) / Double(cpTotal)) * 100.0,
    failures: cpFailures
)
let completePhraseOK = (Double(cpPassed) / Double(cpTotal)) >= 0.85

// Suite 12: Opt-in Domain Vocabulary Packs (held-out isolation & EN protection)
let domainPackCases: [(DomainVocabularyPack, String, String, String, String)] = [
    (.technology, "triển khai lên ", "production", "terraform ", "teraform "),
    (.finance, "bảng cân đối ", "kế toán", "offshore ", "ofshore "),
    (.legal, "biên bản thanh lý ", "hợp đồng", "affidavit ", "afidavit "),
    (.medical, "chụp cộng ", "hưởng từ", "arrhythmia ", "arhythmia "),
]
var dpPassed = 0
var dpFailures: [String] = []
for (pack, ctx, phrase, enTyped, enMangled) in domainPackCases {
    let offCands = WordPrediction.suggest(context: ctx, prefix: "", lexicon: .standard, completePhrases: true).map(\.text)
    let onCands = WordPrediction.suggest(context: ctx, prefix: "", lexicon: PredictionLexicon.forPacks([pack]), completePhrases: true).map(\.text)
    if !offCands.contains(phrase) && onCands.contains(phrase) {
        dpPassed += 1
    } else {
        dpFailures.append("pack.\(pack.rawValue).phrase: off=\(offCands) on=\(onCands)")
    }
    let offTyped = SimulatedTextField.result(of: enTyped, session: InputSession(engine: VitekEngine(options: EngineOptions(automaticallyDetectsMethod: true))))
    var onOpts = EngineOptions(automaticallyDetectsMethod: true)
    onOpts.customEnglishWords = DomainVocabularyPack.protectedEnglishTerms(for: [pack])
    let onTyped = SimulatedTextField.result(of: enTyped, session: InputSession(engine: VitekEngine(options: onOpts)))
    if offTyped == enMangled && onTyped == enTyped {
        dpPassed += 1
    } else {
        dpFailures.append("pack.\(pack.rawValue).en: off='\(offTyped)' on='\(onTyped)'")
    }
}
let dpTotal = domainPackCases.count * 2
let domainPacksReport = SuiteReport(
    suite: "domain_packs_heldout",
    passed: dpPassed,
    total: dpTotal,
    accuracyPercent: (Double(dpPassed) / Double(dpTotal)) * 100.0,
    failures: dpFailures
)
let domainPacksOK = dpPassed == dpTotal

let fullReports = allReports + [questionHeldOutReport, proofreadReport, polishReport, completePhraseReport, domainPacksReport]

if CommandLine.arguments.contains("--json") {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(fullReports)
    print(String(decoding: data, as: UTF8.self))
} else {
    print("viTek Evaluation Suite")
    print("======================")
    for report in fullReports {
        let label = report.suite.padding(toLength: 24, withPad: " ", startingAt: 0)
        print("• \(label) \(String(format: "%2d/%-2d (%6.2f%%)", report.passed, report.total, report.accuracyPercent))")
        for failure in report.failures {
            print("    ✗ \(failure)")
        }
    }
    let top1Label = "ranking_top1".padding(toLength: 24, withPad: " ", startingAt: 0)
    print("• \(top1Label) \(String(format: "%2d/%-2d (Top-1 hits)", top1Hits, rankingCases.count))")
    let qLabel = "question_metrics".padding(toLength: 24, withPad: " ", startingAt: 0)
    print("• \(qLabel) \(String(format: "P=%.2f%% R=%.2f%% F1=%.2f%% (TP=%d FP=%d TN=%d FN=%d)", qPrecision * 100, qRecall * 100, qF1 * 100, qTP, qFP, qTN, qFN))")
    let pLabel = "proofread_metrics".padding(toLength: 24, withPad: " ", startingAt: 0)
    print("• \(pLabel) \(String(format: "P=%.2f%% R=%.2f%% (clean=%d/%d misspelled=%d/%d)", proofreadPrecision * 100, proofreadRecall * 100, pCleanPass, cleanProseCases.count, pMisspelledPass, misspelledCases.count))")
    let cpLabel = "complete_phrase_metrics".padding(toLength: 24, withPad: " ", startingAt: 0)
    print("• \(cpLabel) \(String(format: "Hit@1=%d/%d Hit@3=%d/%d MRR=%.3f", cpHit1, completePhraseCases.count, cpHit3, completePhraseCases.count, cpMRR))")
}

let allPassed = orthographyReport.accuracyPercent == 100.0
    && bilingualReport.accuracyPercent >= 98.0
    && rankingReport.accuracyPercent >= 90.0
    && diacriticOK
    && teencodeOK
    && punctuationOK
    && utilityOK
    && questionHeldOutOK
    && proofreadOK
    && polishOK
    && completePhraseOK
    && domainPacksOK

if !allPassed {
    Foundation.exit(1)
}
