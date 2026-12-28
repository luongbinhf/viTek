import CVitekCore
import CVitekCoreHeaders
import Foundation
import VitekEngine
import VitekSession

// Cross-platform golden test-vector generator and Swift/C-ABI parity verifier.
// Generates `spec/test-vectors.json` (>1,000 vectors) so Linux, Windows, and Android ports
// prove exact behavioral parity against the canonical Swift 6 engine and session.

struct TypingVector: Codable, Equatable {
    let name: String
    let keys: String
    let inputMethod: String
    let automaticallyDetectsMethod: Bool
    let toneStyle: String
    let quickTelexW: Bool
    let quickStartConsonants: Bool
    let quickEndConsonants: Bool
    let smartTypoRecovery: Bool
    let keepEnglishWords: Bool
    let autoNormalizeTeencode: Bool
    let contextHint: String
    let packs: String?
    let expected: String
}

struct ShortcutVector: Codable, Equatable {
    let name: String
    let abbr: String
    let expansion: String
    let typed: String
    let shortcutsInEnglishMode: Bool
    let isVietnamese: Bool
    let expectedText: String
    let expectedBackUTF16: Int
    let expectedBackChars: Int
}

struct ConversionVector: Codable, Equatable {
    let name: String
    let mode: String
    let modeID: Int
    let input: String
    let expected: String
}

struct SmartPunctuationVector: Codable, Equatable {
    let name: String
    let kind: String // "capitalize", "doubleSpace", "snapLeft"
    let context: String
    let key: String?
    let expectedBool: Bool?
    let expectedString: String?
}

struct PredictionVector: Codable, Equatable {
    let name: String
    let context: String
    let prefix: String
    let limit: Int
    let completePhrases: Bool?
    let packs: String?
    let expectedTop: [String]
}

struct LanguageModeVector: Codable, Equatable {
    let name: String
    let globalEnabled: Bool
    let focusPreferEnglish: Bool
    let isSecureInput: Bool
    let isStructuredASCIIField: Bool
    let bundleID: String?
    let excludedBundleIDs: [String]
    let rememberAppMode: Bool
    let perAppModes: [String: Bool]
    let manualFieldOverride: Bool?
    let expectedVietnamese: Bool
}

struct SuggestionShortcutVector: Codable, Equatable {
    let name: String
    let mode: String
    let key: String
    let modifiers: [String]
    let count: Int
    let selectedIndex: Int
    let didCycleSelection: Bool
    let completing: Bool
    let activeSource: String
    let activeSuffix: String?
    let composingWithMarks: Bool
    let expectedDecision: String
    let expectedBadge: String
}

struct BackupVector: Codable, Equatable {
    let name: String
    let kind: String
    let input: String
    let incoming: String?
    let expected: String?
    let expectedValid: Bool
}

struct EncryptedBackupVector: Codable, Equatable {
    let name: String
    let kind: String // "seal_deterministic", "open", "reject"
    let passphrase: String
    let backupJSON: String?
    let saltHex: String?
    let nonceHex: String?
    let iterations: Int?
    let envelope: String?
    let expectedEnvelope: String?
    let expectedPlaintext: String?
    let expectedValid: Bool
}

struct GoldenSpec: Codable, Equatable {
    let schemaVersion: Int
    let abiVersion: Int
    let generatorVersion: String
    let typing: [TypingVector]
    let shortcuts: [ShortcutVector]
    let conversions: [ConversionVector]
    let smartPunctuation: [SmartPunctuationVector]
    let predictions: [PredictionVector]
    let languageMode: [LanguageModeVector]
    let suggestionShortcuts: [SuggestionShortcutVector]
    let backups: [BackupVector]
    let encryptedBackups: [EncryptedBackupVector]

    var totalVectors: Int {
        typing.count + shortcuts.count + conversions.count + smartPunctuation.count
            + predictions.count + languageMode.count + suggestionShortcuts.count
            + backups.count + encryptedBackups.count
    }
}

// MARK: - Swift Runners

private func parseHint(_ raw: String) -> ContextLanguageHint {
    switch raw {
    case "vietnamese": .vietnamese
    case "english": .english
    default: .automatic
    }
}

private func runTypingSwift(
    keys: String,
    options: EngineOptions,
    autoNormalizeTeencode: Bool,
    contextHint: ContextLanguageHint
) -> String {
    var engine = VitekEngine(options: options)
    engine.contextHint = contextHint
    var session = InputSession(engine: engine, autoNormalizeTeencode: autoNormalizeTeencode)
    var buffer = ""
    var marked = ""

    func apply(_ commands: [HostCommand]) {
        for cmd in commands {
            switch cmd {
            case .mark(let text):
                marked = text
            case .insert(let text):
                marked = ""
                buffer += text
            case .moveCaretLeft:
                break
            }
        }
    }

    for ch in keys {
        if ch == "⌫" {
            let out = session.handle(.backspace)
            apply(out.commands)
            if out.passThrough && !buffer.isEmpty { buffer.removeLast() }
        } else if ch == "⎋" {
            apply(session.restoreRawKeys())
        } else {
            let out = session.handle(.character(ch))
            apply(out.commands)
            if out.passThrough {
                buffer.append(ch)
                if ch == " " && contextHint != .automatic {
                    session.engine.contextHint = contextHint
                }
            }
        }
    }
    apply(session.flush())
    if !marked.isEmpty { buffer += marked }
    return buffer
}

// MARK: - C ABI Runners

private func makeCOptions(from v: TypingVector) -> VitekOptions {
    var opts = vitek_options_default()
    opts.input_method = v.inputMethod == "vni" ? VITEK_INPUT_VNI.rawValue : VITEK_INPUT_TELEX.rawValue
    opts.tone_style = v.toneStyle == "traditional" ? VITEK_TONE_TRADITIONAL.rawValue : VITEK_TONE_MODERN.rawValue
    opts.automatically_detects_method = v.automaticallyDetectsMethod ? 1 : 0
    opts.quick_telex_w = v.quickTelexW ? 1 : 0
    opts.quick_start_consonants = v.quickStartConsonants ? 1 : 0
    opts.quick_end_consonants = v.quickEndConsonants ? 1 : 0
    opts.smart_typo_recovery = v.smartTypoRecovery ? 1 : 0
    opts.keep_english_words = v.keepEnglishWords ? 1 : 0
    opts.auto_normalize_teencode = v.autoNormalizeTeencode ? 1 : 0
    return opts
}

private func runTypingCABI(_ v: TypingVector) -> String {
    var opts = makeCOptions(from: v)
    guard let handle = vitek_session_create(&opts) else { return "" }
    defer { vitek_session_destroy(handle) }
    let hintVal: UInt32 = switch v.contextHint {
    case "vietnamese": VITEK_LANG_HINT_VIETNAMESE.rawValue
    case "english": VITEK_LANG_HINT_ENGLISH.rawValue
    default: VITEK_LANG_HINT_AUTOMATIC.rawValue
    }
    vitek_session_set_context_hint(handle, hintVal)
    if let packs = v.packs, !packs.isEmpty {
        _ = packs.withCString { vitek_session_set_vocabulary_packs(handle, $0) }
    }

    var buffer = ""
    var marked = ""
    var cmds = [VitekCommand](repeating: VitekCommand(), count: 8)

    func apply(count: Int32) {
        for i in 0..<Int(count) {
            let cmd = cmds[i]
            switch cmd.kind {
            case VITEK_CMD_MARK.rawValue:
                marked = cmd.text_utf8.map { String(cString: $0) } ?? ""
            case VITEK_CMD_INSERT.rawValue:
                marked = ""
                if let p = cmd.text_utf8 { buffer += String(cString: p) }
            default:
                break
            }
        }
    }

    for ch in v.keys {
        var passThrough = false
        if ch == "⌫" {
            let n = vitek_session_handle_key(handle, 0, VITEK_EVENT_BACKSPACE.rawValue, &passThrough, &cmds, Int32(cmds.count))
            apply(count: n)
            if passThrough && !buffer.isEmpty { buffer.removeLast() }
        } else if ch == "⎋" {
            let n = vitek_session_restore_raw_keys(handle, &cmds, Int32(cmds.count))
            apply(count: n)
        } else {
            let scalar = ch.unicodeScalars.first!.value
            let n = vitek_session_handle_key(handle, scalar, VITEK_EVENT_CHARACTER.rawValue, &passThrough, &cmds, Int32(cmds.count))
            apply(count: n)
            if passThrough {
                buffer.append(ch)
                if ch == " " && hintVal != VITEK_LANG_HINT_AUTOMATIC.rawValue {
                    vitek_session_set_context_hint(handle, hintVal)
    if let packs = v.packs, !packs.isEmpty {
        _ = packs.withCString { vitek_session_set_vocabulary_packs(handle, $0) }
    }
                }
            }
        }
    }
    let tail = vitek_session_flush(handle, &cmds, Int32(cmds.count))
    apply(count: tail)
    if !marked.isEmpty { buffer += marked }
    return buffer
}

private func runConvertCABI(text: String, modeID: UInt32) -> String {
    let needed = text.withCString { vitek_convert_text($0, modeID, nil, 0) }
    guard needed >= 0 else { return "" }
    var buf = [CChar](repeating: 0, count: Int(needed) + 1)
    text.withCString { _ = vitek_convert_text($0, modeID, &buf, Int32(buf.count)) }
    return buf.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
}

private func runDoubleSpaceCABI(_ clause: String) -> String {
    var buf = [CChar](repeating: 0, count: 16)
    clause.withCString { _ = vitek_smart_double_space_punctuation($0, &buf, Int32(buf.count)) }
    return buf.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
}

private func runShortcutCABI(_ v: ShortcutVector) -> (String, Int, Int) {
    var opts = vitek_options_default()
    opts.automatically_detects_method = 1
    opts.shortcuts_in_english_mode = v.shortcutsInEnglishMode ? 1 : 0
    guard let handle = vitek_session_create(&opts) else { return ("", 0, 0) }
    defer { vitek_session_destroy(handle) }

    var cmds = [VitekCommand](repeating: VitekCommand(), count: 8)
    _ = vitek_session_set_vietnamese(handle, v.isVietnamese, &cmds, Int32(cmds.count))
    v.abbr.withCString { aPtr in
        v.expansion.withCString { ePtr in
            var abbrArr: [UnsafePointer<CChar>?] = [aPtr]
            var expArr: [UnsafePointer<CChar>?] = [ePtr]
            _ = vitek_session_set_shortcuts(handle, &abbrArr, &expArr, 1)
        }
    }

    var text = ""
    var backUTF16 = 0
    var backChars = 0
    func apply(count: Int32) {
        for i in 0..<Int(count) {
            let cmd = cmds[i]
            if cmd.kind == VITEK_CMD_INSERT.rawValue, let p = cmd.text_utf8 {
                text += String(cString: p)
            } else if cmd.kind == VITEK_CMD_MOVE_CARET_LEFT.rawValue {
                backUTF16 = Int(cmd.back_utf16)
                backChars = Int(cmd.back_chars)
            }
        }
    }
    for ch in v.typed {
        var passThrough = false
        let scalar = ch.unicodeScalars.first!.value
        let n = vitek_session_handle_key(handle, scalar, VITEK_EVENT_CHARACTER.rawValue, &passThrough, &cmds, Int32(cmds.count))
        apply(count: n)
        if passThrough { text.append(ch) }
    }
    apply(count: vitek_session_flush(handle, &cmds, Int32(cmds.count)))
    return (text, backUTF16, backChars)
}

// MARK: - Golden Spec Builder

private func buildSpec() -> GoldenSpec {
    var typing: [TypingVector] = []
    func addTyping(
        _ name: String,
        _ keys: String,
        inputMethod: InputMethod = .telex,
        auto: Bool = false,
        tone: ToneStyle = .modern,
        quickTelexW: Bool = true,
        quickStart: Bool = false,
        quickEnd: Bool = false,
        smartTypo: Bool = true,
        keepEnglish: Bool = true,
        teencode: Bool = false,
        hint: ContextLanguageHint = .automatic,
        packs: String? = nil
    ) {
        var opts = EngineOptions(
            inputMethod: inputMethod,
            automaticallyDetectsMethod: auto,
            toneStyle: tone,
            quickStartConsonants: quickStart,
            quickEndConsonants: quickEnd,
            keepEnglishWords: keepEnglish,
            quickTelexW: quickTelexW,
            smartTypoRecovery: smartTypo
        )
        if let packs {
            opts.customEnglishWords = DomainVocabularyPack.protectedEnglishTerms(for: DomainVocabularyPack.parseCSV(packs))
        }
        let expected = runTypingSwift(keys: keys, options: opts, autoNormalizeTeencode: teencode, contextHint: hint)
        let hintStr = switch hint { case .vietnamese: "vietnamese"; case .english: "english"; case .automatic: "automatic" }
        typing.append(TypingVector(
            name: name,
            keys: keys,
            inputMethod: inputMethod.rawValue,
            automaticallyDetectsMethod: auto,
            toneStyle: tone.rawValue,
            quickTelexW: quickTelexW,
            quickStartConsonants: quickStart,
            quickEndConsonants: quickEnd,
            smartTypoRecovery: smartTypo,
            keepEnglishWords: keepEnglish,
            autoNormalizeTeencode: teencode,
            contextHint: hintStr,
            packs: packs,
            expected: expected
        ))
    }

    // Core Vietnamese Telex, VNI, auto-detect, orthography, compound vowels, undo, bypass & editing
    let curatedTelex: [(String, String)] = [
        ("telex.sentence", "Tooi yeeu tieengs Vieetj Nam "),
        ("telex.delayed_marks", "nguoifw khuyeenr nghieeng giuwax "),
        ("telex.uo_compound", "chuowngf trinhf dduwowcj thuwjc hieenj "),
        ("telex.qu_gi", "quar giar quyeets gieengs "),
        ("telex.modern_oa_oe_uy", "hoaf khoer thuys tuys "),
        ("telex.uo_to_uow", "tuoongw muooiwf buoonfw "),
        ("telex.uow_to_uo", "tuowngo muowifo duowcjo "),
        ("telex.aw_aa", "trawnga traangw "),
        ("telex.typo_coda", "tieegns dduowgnf mihnf chihns thihcs bahcj "),
        ("telex.typo_glide", "nguwiof nguiowf muwiof "),
        ("telex.typo_english_safe", "signs designs reigns foreign john "),
        ("telex.quick_ie", "viwtj tiwngs kiwmr "),
        ("telex.quick_ye_uye", "ywus ywn quywts chuywnj nguywnx tuywts "),
        ("telex.quick_undo_ww", "viww yww chuyww "),
        ("telex.double_undo", "vieetjj tooo ddd tuyss "),
        ("telex.tone_override_z", "tooisrfz tooisj "),
        ("telex.backspace_displayed", "vieetj⌫t "),
        ("telex.escape_restore", "vieetj⎋ "),
        ("telex.url_bypass", "https://github.com/luongbinhf/viTek "),
        ("telex.camelcase_bypass", "userName parseRequestData SwiftUI "),
        ("telex.snake_case_bypass", "snake_case_value foo_bar "),
        ("telex.email_bypass", "hello@vitek.dev "),
        ("telex.test_vs_tets", "chayj test xong rooif tets thuwr "),
        ("telex.standalone_w", "w tw uw "),
        ("telex.vietnamese_diacritics", "Tieengs Vieetj dduwowcj thieets kees cho daan toocj "),
        ("telex.digits_literal", "var1 win10 iso27001 "),
    ]
    for (name, keys) in curatedTelex { addTyping(name, keys) }
    for (name, keys) in curatedTelex.prefix(12) { addTyping(name + ".auto", keys, auto: true) }

    addTyping("telex.traditional_oa_oe_uy", "hoaf khoer thuys ", tone: .traditional)
    addTyping("telex.traditional_auto", "hoaf binhf khoer manhj ", auto: true, tone: .traditional)
    addTyping("telex.quick_start", "cca gga kka nna ppa qqa tta ", quickStart: true)
    addTyping("telex.quick_end", "bah cug kah ", quickEnd: true)
    addTyping("telex.teencode_live", "mng ko dc ", teencode: true)
    addTyping("telex.teencode_safe_dk", "dk ban ", teencode: true)
    addTyping("vni.sentence", "Tie61ng Vie65t ra61t muo75t ma2 ", inputMethod: .vni)
    addTyping("vni.clusters", "Truo72ng D9a5i ho5c Ba1ch khoa Ha2 No65i ", inputMethod: .vni)
    addTyping("vni.undo", "a66 d99 o77 a88 ", inputMethod: .vni)
    addTyping("auto.mixed", "vieetj vie65t reset server userName github.com ", auto: true)
    addTyping("auto.dev_words", "xem docs vaf check diff treen cors cho backend nhes ", auto: true)
    addTyping("auto.hint_en", "max tax bus box mix six raw has see ", auto: true, hint: .english)
    addTyping("auto.hint_vi", "mas tas hoor ddi lafm sowms ", auto: true, hint: .vietnamese)
    addTyping("pack.tech.terraform", "terraform ", auto: true, packs: "tech")
    addTyping("pack.finance.offshore", "offshore ", auto: true, packs: "finance")
    addTyping("pack.legal.affidavit", "affidavit ", auto: true, packs: "legal")
    addTyping("pack.medical.arrhythmia", "arrhythmia ", auto: true, packs: "medical")

    // Common Vietnamese syllable matrix (ensures broad orthography parity across ports)
    let commonTelexWords = [
        "xin", "chaof", "camr", "own", "banj", "anh", "chij", "em", "minhf", "tooi",
        "chungs", "ta", "moij", "nguwowif", "hoom", "nay", "ngayf", "mai", "dduwowcj", "khoong",
        "chuwa", "rooif", "ddang", "sex", "raast", "quas", "nhes", "nha", "aj", "owi",
        "ddi", "lafm", "veef", "awn", "uoongs", "ngur", "nghir", "tieengs", "vieetj", "nam",
        "chuyeenj", "truwowngf", "dduwowngf", "thanhf", "phoos", "nhaf", "phongf", "coong", "ty", "duwj",
        "ans", "baos", "caos", "kieemr", "tra", "guwir", "nhaanj", "xem", "giups", "hoox",
        "trowj", "thowif", "gian", "ddieenj", "thoaij", "mays", "tinhs", "banf", "phims", "sangs",
        "truwaw", "chieeuf", "toois", "tuaanf", "thangs", "nawm", "sau", "truwowcs", "lucs", "khi",
        "naof", "nhieeuf", "its", "lowns", "nhor", "cao", "thaaps", "nhanh", "chaamj", "mowis",
        "cux", "toots", "xaaus", "ddepj", "vui", "buoonf", "khoer", "meetj", "thichs", "yeeu",
        "nhows", "thuwowng", "hieeur", "bieets", "nghir", "nois", "vieets", "ddocj", "nghe", "nhinf",
        "thaays", "timf", "gawpj", "mua", "bans", "trar", "tieenf", "hangf", "ddown", "gias",
        "giamr", "khuyeesn", "maix", "giao", "chuyeenr", "khoarn", "ngaan", "hocj", "sinh", "vieen",
        "thaayf", "coo", "giaos", "baif", "taapj", "ddieemr", "thi", "ddaij", "nghieen", "cuwus",
        "laapj", "trinhf", "phaanf", "meemf", "heej", "thoongs", "duwx", "lieeuj", "mangj", "baor",
        "maatj", "caapj", "nhaatj", "phieen", "banr", "suwar", "looix", "hopj", "nhoms", "kees",
        "hoachj", "mucj", "tieeu", "tieesn", "ddooj", "hoanf", "xacs", "phanr", "hooif", "ddoongf",
        "gia", "ddinhf", "boos", "mej", "khachs", "ddoois", "tacs", "howpj", "caf", "phee",
        "traf", "suwax", "cowm", "phowr", "banhs", "mif", "nuwowcs", "cuoois", "ngaon", "tuyeetj",
        "voiwf", "saachs", "ser", "nhanhs", "nheej", "muwowjt", "maf", "oonr", "ddinhj", "an",
        "toanf", "rieng", "tuw", "mafx", "nguoofn", "mowr", "thuwj", "hieenj", "chuowng", "baor",
        "veej", "mooi", "giux", "giupw", "ddoocj", "laapj", "tuwj", "do", "hanhj", "phucs",
        "quyeets", "khuyeenr", "nghieeng", "nguyeenx", "trung", "dduwcs", "hoaf", "binhf", "tuyeesn", "chuyeenr",
        "khur", "thuur", "gix", "giowf", "phuwt", "giaay", "nguowif", "muowif", "cwuowif", "buwowcs",
        "thuowr", "huow", "quauj", "quyeetj", "khuys", "ngoeor", "hoair", "khuwyu", "xoong", "oocs",
        "bieetj", "tuyees", "xuaats", "saecs", "chuaanr", "chinhs", "dduwowcs", "tuwowis", "vuwowtn", "nguwowngj",
    ]
    for (idx, word) in commonTelexWords.enumerated() {
        addTyping("syllable.telex.\(idx).\(word)", word + " ")
    }
    for (idx, word) in commonTelexWords.prefix(80).enumerated() {
        addTyping("syllable.auto.\(idx).\(word)", word + " ", auto: true)
    }

    // All 306 built-in English protected words in BOTH fixed Telex and auto-detect modes
    for word in EnglishWords.all {
        addTyping("english.telex.\(word)", word + " ")
        addTyping("english.auto.\(word)", word + " ", auto: true)
    }

    // Shortcuts vectors
    let shortcutVectors: [ShortcutVector] = [
        ShortcutVector(name: "lower", abbr: "ko", expansion: "không", typed: "ko ", shortcutsInEnglishMode: false, isVietnamese: true, expectedText: "không ", expectedBackUTF16: 0, expectedBackChars: 0),
        ShortcutVector(name: "title", abbr: "ko", expansion: "không", typed: "Ko ", shortcutsInEnglishMode: false, isVietnamese: true, expectedText: "Không ", expectedBackUTF16: 0, expectedBackChars: 0),
        ShortcutVector(name: "upper", abbr: "ko", expansion: "không", typed: "KO ", shortcutsInEnglishMode: false, isVietnamese: true, expectedText: "KHÔNG ", expectedBackUTF16: 0, expectedBackChars: 0),
        ShortcutVector(name: "cursor_mdlink", abbr: "md", expansion: "[{{cursor}}](url)", typed: "md ", shortcutsInEnglishMode: false, isVietnamese: true, expectedText: "[](url) ", expectedBackUTF16: 7, expectedBackChars: 7),
        ShortcutVector(name: "english_mode_enabled", abbr: "brb", expansion: "be right back", typed: "brb ", shortcutsInEnglishMode: true, isVietnamese: false, expectedText: "be right back ", expectedBackUTF16: 0, expectedBackChars: 0),
        ShortcutVector(name: "english_mode_disabled", abbr: "brb", expansion: "be right back", typed: "brb ", shortcutsInEnglishMode: false, isVietnamese: false, expectedText: "brb ", expectedBackUTF16: 0, expectedBackChars: 0),
    ]

    // Conversion vectors (all 17 modes)
    let conversionInputs: [(String, TextConverter.LegacyEncoding, Int, String)] = [
        ("auto_unicode_nfd", .autoToUnicode, 0, "Tie\u{0302}\u{0301}ng Vie\u{0323}\u{0302}t"),
        ("nfd_to_nfc", .nfdToNFC, 1, "ngu\u{031B}o\u{031B}\u{0300}i"),
        ("strip_accents", .stripAccents, 2, "Tôi yêu tiếng Việt"),
        ("vni_windows", .vniWindows, 3, "Vie\u{00E4}t Nam"),
        ("tcvn3", .tcvn3, 4, "Vi\u{00D6}t Nam"),
        ("uppercase", .uppercase, 5, "tiếng việt đ"),
        ("lowercase", .lowercase, 6, "TIẾNG VIỆT Đ"),
        ("title_case", .titleCase, 7, "tôi yêu tiếng việt"),
        ("normalize_teencode", .normalizeTeencode, 8, "mng ơi hnay ko đi học"),
        ("auto_punctuate", .autoPunctuate, 9, "hôm nay trời đẹp nhưng tôi bận"),
        ("restore_diacritics", .restoreDiacriticsOffline, 10, "co so du lieu"),
        ("retro_convert", .retroConvertTelexVNI, 11, "Tooi yeeu tieengs Vieetj"),
        ("clean_formatting", .cleanFormatting, 12, "Xin   chào   bạn  ."),
        ("modern_tone", .modernToneStyle, 13, "hòa khỏe thúy"),
        ("traditional_tone", .traditionalToneStyle, 14, "hoà khoẻ thuý"),
        ("url_slug", .urlSlug, 15, "Bộ gõ tiếng Việt viTek!"),
        ("number_to_words", .numberToVietnameseWords, 16, "1.250.000đ"),
        ("proofread_spelling", .proofreadSpelling, 17, "Chỉnh chu và chia sẽ vô hình chung rất cần thiết, xem https://example.com/su_ly nhé."),
        ("polish_vietnamese", .polishVietnameseSentence, 18, "mng ơi hnay ko chỉnh chu nhưng vẫn cố gắng"),
    ]
    let conversions = conversionInputs.map { name, mode, id, input in
        ConversionVector(name: name, mode: mode.rawValue, modeID: id, input: input, expected: TextConverter.convert(input, mode: mode))
    }

    // Smart punctuation vectors
    let smartPunctuation: [SmartPunctuationVector] = [
        SmartPunctuationVector(name: "cap.after_period", kind: "capitalize", context: "Xin chào. ", key: nil, expectedBool: SmartPunctuation.shouldCapitalizeNext(before: "Xin chào. "), expectedString: nil),
        SmartPunctuationVector(name: "cap.after_tp_abbrev", kind: "capitalize", context: "Tại TP. ", key: nil, expectedBool: SmartPunctuation.shouldCapitalizeNext(before: "Tại TP. "), expectedString: nil),
        SmartPunctuationVector(name: "cap.after_vv_abbrev", kind: "capitalize", context: "sách, vở v.v. ", key: nil, expectedBool: SmartPunctuation.shouldCapitalizeNext(before: "sách, vở v.v. "), expectedString: nil),
        SmartPunctuationVector(name: "double.question", kind: "doubleSpace", context: "bạn khỏe không", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "bạn khỏe không")),
        SmartPunctuationVector(name: "double.statement_khong_sao", kind: "doubleSpace", context: "không sao", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "không sao")),
        SmartPunctuationVector(name: "double.statement_khong_co_gi", kind: "doubleSpace", context: "không có gì", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "không có gì")),
        SmartPunctuationVector(name: "double.vocative_chua_anh", kind: "doubleSpace", context: "Bạn ăn cơm chưa anh", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Bạn ăn cơm chưa anh")),
        SmartPunctuationVector(name: "double.vocative_bao_nhieu_a", kind: "doubleSpace", context: "Cái này bao nhiêu ạ", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Cái này bao nhiêu ạ")),
        SmartPunctuationVector(name: "double.vocative_khong_em", kind: "doubleSpace", context: "Anh có rảnh không em", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Anh có rảnh không em")),
        SmartPunctuationVector(name: "double.vocative_nhi_ban", kind: "doubleSpace", context: "Hôm nay trời đẹp nhỉ bạn", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Hôm nay trời đẹp nhỉ bạn")),
        SmartPunctuationVector(name: "double.polite_cho_minh_hoi", kind: "doubleSpace", context: "Cho mình hỏi lịch họp chiều nay", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Cho mình hỏi lịch họp chiều nay")),
        SmartPunctuationVector(name: "double.polite_xin_hoi", kind: "doubleSpace", context: "Xin hỏi đường ra bến xe", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Xin hỏi đường ra bến xe")),
        SmartPunctuationVector(name: "double.choice_tra_ca_phe", kind: "doubleSpace", context: "Bạn uống trà hay cà phê", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Bạn uống trà hay cà phê")),
        SmartPunctuationVector(name: "double.choice_mac_windows", kind: "doubleSpace", context: "Dùng Mac hay Windows", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Dùng Mac hay Windows")),
        SmartPunctuationVector(name: "double.choice_hay_la", kind: "doubleSpace", context: "Chọn cái này hay là cái kia", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Chọn cái này hay là cái kia")),
        SmartPunctuationVector(name: "double.tag_dung_chu", kind: "doubleSpace", context: "Đúng chứ", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Đúng chứ")),
        SmartPunctuationVector(name: "double.tag_that_a", kind: "doubleSpace", context: "Thật à", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Thật à")),
        SmartPunctuationVector(name: "double.tag_sao_co", kind: "doubleSpace", context: "Sao cơ", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Sao cơ")),
        SmartPunctuationVector(name: "double.guard_di_dau_cung_duoc", kind: "doubleSpace", context: "Đi đâu cũng được", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Đi đâu cũng được")),
        SmartPunctuationVector(name: "double.guard_ai_cung_biet", kind: "doubleSpace", context: "Ai cũng biết điều đó", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Ai cũng biết điều đó")),
        SmartPunctuationVector(name: "double.guard_sao_cung_duoc", kind: "doubleSpace", context: "Sao cũng được", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Sao cũng được")),
        SmartPunctuationVector(name: "double.guard_du_the_nao", kind: "doubleSpace", context: "Dù thế nào cũng ổn", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Dù thế nào cũng ổn")),
        SmartPunctuationVector(name: "double.guard_khi_nao_thi", kind: "doubleSpace", context: "Khi nào xong thì báo mình nhé", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Khi nào xong thì báo mình nhé")),
        SmartPunctuationVector(name: "double.guard_bao_gio_thi", kind: "doubleSpace", context: "Bao giờ rảnh thì ghé chơi", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Bao giờ rảnh thì ghé chơi")),
        SmartPunctuationVector(name: "double.guard_khong_biet_dau", kind: "doubleSpace", context: "Tôi không biết anh ấy đi đâu", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Tôi không biết anh ấy đi đâu")),
        SmartPunctuationVector(name: "double.guard_chua_ro", kind: "doubleSpace", context: "Chưa rõ khi nào có kết quả", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Chưa rõ khi nào có kết quả")),
        SmartPunctuationVector(name: "double.guard_may_hom_nay", kind: "doubleSpace", context: "Mấy hôm nay trời đẹp", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Mấy hôm nay trời đẹp")),
        SmartPunctuationVector(name: "double.guard_may_ban_nay", kind: "doubleSpace", context: "Mấy bạn này làm tốt lắm", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Mấy bạn này làm tốt lắm")),
        SmartPunctuationVector(name: "double.guard_dep_biet_bao", kind: "doubleSpace", context: "Đẹp biết bao", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Đẹp biết bao")),
        SmartPunctuationVector(name: "double.guard_hay_qua", kind: "doubleSpace", context: "Bài này hay quá", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Bài này hay quá")),
        SmartPunctuationVector(name: "double.guard_thuong_hay", kind: "doubleSpace", context: "Tôi thường hay đi bộ", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Tôi thường hay đi bộ")),
        SmartPunctuationVector(name: "double.guard_hay_lam_di", kind: "doubleSpace", context: "Bạn hãy làm đi", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Bạn hãy làm đi")),
        SmartPunctuationVector(name: "double.guard_co_gi_dau", kind: "doubleSpace", context: "Có gì đâu", key: nil, expectedBool: nil, expectedString: SmartPunctuation.doubleSpacePunctuation(for: "Có gì đâu")),
        SmartPunctuationVector(name: "snap.comma", kind: "snapLeft", context: "chào bạn ", key: ",", expectedBool: SmartPunctuation.shouldSnapPunctuationLeft(",", contextBeforeCaret: "chào bạn "), expectedString: nil),
        SmartPunctuationVector(name: "snap.double_space_no", kind: "snapLeft", context: "chào bạn  ", key: ",", expectedBool: SmartPunctuation.shouldSnapPunctuationLeft(",", contextBeforeCaret: "chào bạn  "), expectedString: nil),
    ]

    // Prediction vectors
    let predictionInputs: [(String, String, String, Int, Bool, String?)] = [
        ("phrase.co_so_du_lieu", "cơ sở dữ ", "", 5, false, nil),
        ("prefix.nguoi", "ngư", "ngư", 3, false, nil),
        ("calc.dual", "=45k*12", "", 3, false, nil),
        ("emoji.cuoi", "Xin chào :cuoi", "", 3, false, nil),
        ("homophone.chin_chu", "chỉnh chu ", "", 3, false, nil),
        ("homophone.3word_vo_hinh_chung", "vô hình chung ", "", 3, false, nil),
        ("homophone.3word_loi_chinh_ta", "lổi chính tả ", "", 3, false, nil),
        ("code.json_parse", "JSON.par", "par", 3, false, nil),
        ("suppress.url", "https://example.com/ng", "ng", 3, false, nil),
        ("complete.co_so", "cơ sở ", "", 5, true, nil),
        ("complete.cham_soc", "chăm sóc ", "", 5, true, nil),
        ("complete.suppress_exact_word", "tiếng", "tiếng", 5, true, nil),
        ("complete.suppress_short_ascii", "ng", "ng", 5, true, nil),
        ("pack.off.tech", "triển khai lên ", "", 5, true, nil),
        ("pack.on.tech", "triển khai lên ", "", 5, true, "tech"),
        ("pack.off.finance", "bảng cân đối ", "", 5, true, nil),
        ("pack.on.finance", "bảng cân đối ", "", 5, true, "finance"),
        ("pack.off.legal", "biên bản thanh lý ", "", 5, true, nil),
        ("pack.on.legal", "biên bản thanh lý ", "", 5, true, "legal"),
        ("pack.off.medical", "chụp cộng ", "", 5, true, nil),
        ("pack.on.medical", "chụp cộng ", "", 5, true, "medical"),
    ]
    let predictions = predictionInputs.map { name, ctx, prefix, limit, complete, packs in
        let lex = packs.map { PredictionLexicon.forPacks(DomainVocabularyPack.parseCSV($0)) } ?? .standard
        let top = WordPrediction.suggest(context: ctx, prefix: prefix, lexicon: lex, limit: limit, completePhrases: complete).map(\.text)
        return PredictionVector(
            name: name,
            context: ctx,
            prefix: prefix,
            limit: limit,
            completePhrases: complete ? true : nil,
            packs: packs,
            expectedTop: top
        )
    }

    // LanguageModeResolver vectors
    let languageMode: [LanguageModeVector] = [
        LanguageModeVector(name: "default_vi", globalEnabled: true, focusPreferEnglish: false, isSecureInput: false, isStructuredASCIIField: false, bundleID: "com.apple.TextEdit", excludedBundleIDs: ["com.apple.Terminal"], rememberAppMode: true, perAppModes: [:], manualFieldOverride: nil, expectedVietnamese: true),
        LanguageModeVector(name: "excluded_wins_over_per_app", globalEnabled: true, focusPreferEnglish: false, isSecureInput: false, isStructuredASCIIField: false, bundleID: "com.apple.Terminal", excludedBundleIDs: ["com.apple.Terminal"], rememberAppMode: true, perAppModes: ["com.apple.Terminal": true], manualFieldOverride: nil, expectedVietnamese: false),
        LanguageModeVector(name: "secure_input_en", globalEnabled: true, focusPreferEnglish: false, isSecureInput: true, isStructuredASCIIField: false, bundleID: "com.apple.Safari", excludedBundleIDs: [], rememberAppMode: true, perAppModes: ["com.apple.Safari": true], manualFieldOverride: true, expectedVietnamese: false),
        LanguageModeVector(name: "focus_filter_en", globalEnabled: true, focusPreferEnglish: true, isSecureInput: false, isStructuredASCIIField: false, bundleID: "com.apple.Notes", excludedBundleIDs: [], rememberAppMode: false, perAppModes: [:], manualFieldOverride: nil, expectedVietnamese: false),
        LanguageModeVector(name: "per_app_en", globalEnabled: true, focusPreferEnglish: false, isSecureInput: false, isStructuredASCIIField: false, bundleID: "com.microsoft.VSCode", excludedBundleIDs: [], rememberAppMode: true, perAppModes: ["com.microsoft.VSCode": false], manualFieldOverride: nil, expectedVietnamese: false),
    ]

    // SuggestionShortcutPolicy vectors
    let proseCand = WordCandidate(text: "người", source: .dictionary, score: 500, appendsSpace: true)
    let nextCand = WordCandidate(text: "bạn", source: .phrase, score: 1_000, appendsSpace: true)
    let calcCand = WordCandidate(text: "540.000", source: .calculation, score: 2_500, appendsSpace: false, replacementUTF16Length: 7, expectedReplacedSuffix: "=45k*12")
    func makePolicyVec(_ name: String, _ mode: SuggestionAcceptKey, _ key: SuggestionShortcutPolicy.Key, _ keyStr: String, _ mods: SuggestionShortcutPolicy.Modifiers, _ modStrs: [String], completing: Bool, cand: WordCandidate, sourceStr: String, cycled: Bool = false, marked: Bool = false) -> SuggestionShortcutVector {
        let state = SuggestionShortcutPolicy.State(count: 3, selectedIndex: 0, didCycleSelection: cycled, completing: completing, activeCandidate: cand, composingWithMarks: marked)
        let decision = SuggestionShortcutPolicy.evaluate(key: key, modifiers: mods, mode: mode, state: state)
        let decStr: String = switch decision {
        case .accept(let idx): "accept:\(idx)"
        case .moveSelection(let idx): "move:\(idx)"
        case .dismiss(let consume): "dismiss:\(consume)"
        case .passThrough: "passThrough"
        }
        return SuggestionShortcutVector(
            name: name, mode: mode.rawValue, key: keyStr, modifiers: modStrs, count: 3, selectedIndex: 0,
            didCycleSelection: cycled, completing: completing, activeSource: sourceStr,
            activeSuffix: cand.expectedReplacedSuffix, composingWithMarks: marked,
            expectedDecision: decStr, expectedBadge: SuggestionShortcutPolicy.primaryKeyBadge(mode: mode, state: state)
        )
    }
    let suggestionShortcuts: [SuggestionShortcutVector] = [
        makePolicyVec("tab.accept", .tab, .tab, "tab", [], [], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("tab.shift_passthrough", .tab, .tab, "tab", .shift, ["shift"], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("tab.cycle_opt_tab", .tab, .tab, "tab", .option, ["option"], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("tab.cycle_ctrl_n", .tab, .charN, "n", .control, ["control"], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("tab.esc_consume", .tab, .escape, "escape", [], [], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("tab.esc_marked_passthrough", .tab, .escape, "escape", [], [], completing: true, cand: proseCand, sourceStr: "dictionary", marked: true),
        makePolicyVec("tabOrSpace.midword_space", .tabOrSpace, .space, "space", [], [], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("tabOrSpace.postspace_passthrough", .tabOrSpace, .space, "space", [], [], completing: false, cand: nextCand, sourceStr: "phrase"),
        makePolicyVec("tabOrSpace.calc_space", .tabOrSpace, .space, "space", [], [], completing: false, cand: calcCand, sourceStr: "calculation"),
        makePolicyVec("optionSpace.tab_passthrough", .optionSpace, .tab, "tab", [], [], completing: true, cand: proseCand, sourceStr: "dictionary"),
        makePolicyVec("optionSpace.opt_space_accept", .optionSpace, .space, "space", .option, ["option"], completing: true, cand: proseCand, sourceStr: "dictionary"),
    ]

    // Cross-platform `.vitekbackup` v1 vectors
    let rawDirtyBackup = #"{"formatVersion":1,"exportedAt":100,"settings":{"toneStyle":"traditional","keepLocal":"1"},"shortcuts":{"ko":"không"},"customEnglishWords":["TypeScript","vitek","VITEK"],"pinnedClipboard":[{"text":"ghp_1234567890abcdefghijklmnopqrstuvwx","alias":"tok","ts":1},{"text":"482910","alias":"otp","ts":2},{"text":"Chào bạn \uD83D\uDE00","alias":"Lời chào","ts":50}]}"#
    let rawIncomingBackup = #"{"formatVersion":1,"exportedAt":200,"settings":{"toneStyle":"modern"},"shortcuts":{"ko":"không nhé","brb":"be right back"},"customEnglishWords":["Rust","swift"],"pinnedClipboard":[{"text":"Địa chỉ Hà Nội","alias":"VP","ts":80}]}"#
    let normalizedDirty = try! VitekBackupBundle.decode(rawDirtyBackup).encode()
    let mergedBackup = VitekBackupBundle.merge(
        local: try! VitekBackupBundle.decode(rawDirtyBackup),
        incoming: try! VitekBackupBundle.decode(rawIncomingBackup)
    ).encode()
    let rawTombstoneLocal = #"{"formatVersion":1,"exportedAt":100,"shortcuts":{"old":"cũ","keep":"ok"},"customEnglishWords":["legacy","vitek"],"pinnedClipboard":[{"text":"Snippet cũ","alias":"cũ","ts":90}]}"#
    let rawTombstoneDel = #"{"formatVersion":1,"exportedAt":150,"deletedShortcuts":{"old":150},"deletedCustomEnglishWords":{"Legacy":150},"deletedPinnedClipboard":{"Snippet cũ":150}}"#
    let rawTombstoneRecreate = #"{"formatVersion":1,"exportedAt":250,"shortcuts":{"old":"mới"},"customEnglishWords":["legacy"],"pinnedClipboard":[{"text":"Snippet cũ","alias":"mới","ts":250}]}"#
    let mergedTombstone = VitekBackupBundle.merge(
        local: try! VitekBackupBundle.decode(rawTombstoneLocal),
        incoming: try! VitekBackupBundle.decode(rawTombstoneDel)
    ).encode()
    let recreatedTombstone = VitekBackupBundle.merge(
        local: try! VitekBackupBundle.decode(mergedTombstone),
        incoming: try! VitekBackupBundle.decode(rawTombstoneRecreate)
    ).encode()
    let rawPackLocal = #"{"formatVersion":1,"exportedAt":100,"settings":{"vocabularyPacks":"tech,finance"}}"#
    let rawPackIncoming = #"{"formatVersion":1,"exportedAt":220,"settings":{"vocabularyPacks":"legal,medical"}}"#
    let mergedPacks = VitekBackupBundle.merge(
        local: try! VitekBackupBundle.decode(rawPackLocal),
        incoming: try! VitekBackupBundle.decode(rawPackIncoming)
    ).encode()
    let backups: [BackupVector] = [
        BackupVector(name: "normalize_strip_secrets_and_otp", kind: "normalize", input: rawDirtyBackup, incoming: nil, expected: normalizedDirty, expectedValid: true),
        BackupVector(name: "merge_timestamp_precedence", kind: "merge", input: rawDirtyBackup, incoming: rawIncomingBackup, expected: mergedBackup, expectedValid: true),
        BackupVector(name: "merge_tombstone_no_resurrection", kind: "merge", input: rawTombstoneLocal, incoming: rawTombstoneDel, expected: mergedTombstone, expectedValid: true),
        BackupVector(name: "merge_newer_recreation_clears_tombstone", kind: "merge", input: mergedTombstone, incoming: rawTombstoneRecreate, expected: recreatedTombstone, expectedValid: true),
        BackupVector(name: "merge_vocabulary_packs_setting", kind: "merge", input: rawPackLocal, incoming: rawPackIncoming, expected: mergedPacks, expectedValid: true),
        BackupVector(name: "reject_future_version", kind: "reject", input: #"{"formatVersion":99}"#, incoming: nil, expected: nil, expectedValid: false),
        BackupVector(name: "reject_trailing_junk", kind: "reject", input: #"{"formatVersion":1} trailing"#, incoming: nil, expected: nil, expectedValid: false),
    ]

    // Cross-platform `.viteksync` v1 E2EE vectors (deterministic PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305)
    let e2eeBundle = VitekBackupBundle(
        exportedAt: 1_735_000_000,
        settings: ["toneStyle": "modern", "vocabularyPacks": "tech"],
        shortcuts: ["ko": "không"],
        customEnglishWords: ["vitek", "rust"],
        pinnedClipboard: [ClipboardItem(text: "Chào bạn 😀", alias: "Lời chào", isPinned: true, timestamp: 10)]
    )
    let e2eePlain = e2eeBundle.encode()
    let e2eeSalt: [UInt8] = Array(0..<16)
    let e2eeNonce: [UInt8] = Array(16..<28)
    let e2eeSaltHex = e2eeSalt.map { String(format: "%02x", $0) }.joined()
    let e2eeNonceHex = e2eeNonce.map { String(format: "%02x", $0) }.joined()
    let e2eePass = "vitek-e2ee-golden-pass"
    let e2eeEnv = try! VitekEncryptedBackup.sealDeterministic(
        e2eeBundle,
        passphrase: e2eePass,
        salt: e2eeSalt,
        nonce: e2eeNonce,
        iterations: 10_000
    )
    let e2eeTamperedAAD = e2eeEnv.replacingOccurrences(of: "\"iterations\": 10000", with: "\"iterations\": 10001")
    let e2eeTamperedCT = e2eeEnv.replacingOccurrences(of: "  \"ciphertext\": \"", with: "  \"ciphertext\": \"AAAA")
    let encryptedBackups: [EncryptedBackupVector] = [
        EncryptedBackupVector(
            name: "seal_deterministic_parity",
            kind: "seal_deterministic",
            passphrase: e2eePass,
            backupJSON: e2eePlain,
            saltHex: e2eeSaltHex,
            nonceHex: e2eeNonceHex,
            iterations: 10_000,
            envelope: nil,
            expectedEnvelope: e2eeEnv,
            expectedPlaintext: nil,
            expectedValid: true
        ),
        EncryptedBackupVector(
            name: "open_valid_envelope",
            kind: "open",
            passphrase: e2eePass,
            backupJSON: nil,
            saltHex: nil,
            nonceHex: nil,
            iterations: nil,
            envelope: e2eeEnv,
            expectedEnvelope: nil,
            expectedPlaintext: e2eePlain,
            expectedValid: true
        ),
        EncryptedBackupVector(
            name: "reject_wrong_passphrase",
            kind: "reject",
            passphrase: "wrong-passphrase",
            backupJSON: nil,
            saltHex: nil,
            nonceHex: nil,
            iterations: nil,
            envelope: e2eeEnv,
            expectedEnvelope: nil,
            expectedPlaintext: nil,
            expectedValid: false
        ),
        EncryptedBackupVector(
            name: "reject_tampered_aad_iterations",
            kind: "reject",
            passphrase: e2eePass,
            backupJSON: nil,
            saltHex: nil,
            nonceHex: nil,
            iterations: nil,
            envelope: e2eeTamperedAAD,
            expectedEnvelope: nil,
            expectedPlaintext: nil,
            expectedValid: false
        ),
        EncryptedBackupVector(
            name: "reject_tampered_ciphertext",
            kind: "reject",
            passphrase: e2eePass,
            backupJSON: nil,
            saltHex: nil,
            nonceHex: nil,
            iterations: nil,
            envelope: e2eeTamperedCT,
            expectedEnvelope: nil,
            expectedPlaintext: nil,
            expectedValid: false
        ),
    ]

    let version = String(cString: vitek_core_version())
    return GoldenSpec(
        schemaVersion: 1,
        abiVersion: Int(vitek_core_abi_version()),
        generatorVersion: version,
        typing: typing,
        shortcuts: shortcutVectors,
        conversions: conversions,
        smartPunctuation: smartPunctuation,
        predictions: predictions,
        languageMode: languageMode,
        suggestionShortcuts: suggestionShortcuts,
        backups: backups,
        encryptedBackups: encryptedBackups
    )
}

// MARK: - Verification (Swift + C ABI)

private func verifySpec(_ spec: GoldenSpec) -> Int {
    var failures = 0
    for v in spec.typing {
        let method: InputMethod = v.inputMethod == "vni" ? .vni : .telex
        let tone: ToneStyle = v.toneStyle == "traditional" ? .traditional : .modern
        var opts = EngineOptions(
            inputMethod: method,
            automaticallyDetectsMethod: v.automaticallyDetectsMethod,
            toneStyle: tone,
            quickStartConsonants: v.quickStartConsonants,
            quickEndConsonants: v.quickEndConsonants,
            keepEnglishWords: v.keepEnglishWords,
            quickTelexW: v.quickTelexW,
            smartTypoRecovery: v.smartTypoRecovery
        )
        if let packs = v.packs, !packs.isEmpty {
            opts.customEnglishWords = DomainVocabularyPack.protectedEnglishTerms(for: DomainVocabularyPack.parseCSV(packs))
        }
        let swiftOut = runTypingSwift(keys: v.keys, options: opts, autoNormalizeTeencode: v.autoNormalizeTeencode, contextHint: parseHint(v.contextHint))
        if swiftOut != v.expected {
            print("FAIL [swift typing] \(v.name): expected '\(v.expected)', got '\(swiftOut)'")
            failures += 1
        }
        let cOut = runTypingCABI(v)
        if cOut != v.expected {
            print("FAIL [c-abi typing] \(v.name): expected '\(v.expected)', got '\(cOut)'")
            failures += 1
        }
    }

    for v in spec.shortcuts {
        let (cText, cUTF16, cChars) = runShortcutCABI(v)
        if cText != v.expectedText || cUTF16 != v.expectedBackUTF16 || cChars != v.expectedBackChars {
            print("FAIL [c-abi shortcut] \(v.name): expected ('\(v.expectedText)', \(v.expectedBackUTF16), \(v.expectedBackChars)), got ('\(cText)', \(cUTF16), \(cChars))")
            failures += 1
        }
    }

    for v in spec.conversions {
        let cOut = runConvertCABI(text: v.input, modeID: UInt32(v.modeID))
        if cOut != v.expected {
            print("FAIL [c-abi convert] \(v.name): expected '\(v.expected)', got '\(cOut)'")
            failures += 1
        }
    }

    for v in spec.smartPunctuation {
        switch v.kind {
        case "capitalize":
            let actual = v.context.withCString { vitek_smart_should_capitalize($0) }
            if actual != v.expectedBool {
                print("FAIL [c-abi smartPunct] \(v.name): expected \(String(describing: v.expectedBool)), got \(actual)")
                failures += 1
            }
        case "doubleSpace":
            let actual = runDoubleSpaceCABI(v.context)
            if actual != v.expectedString {
                print("FAIL [c-abi smartPunct] \(v.name): expected '\(String(describing: v.expectedString))', got '\(actual)'")
                failures += 1
            }
        case "snapLeft":
            let scalar = v.key?.unicodeScalars.first?.value ?? 0
            let actual = v.context.withCString { vitek_smart_should_snap_left(scalar, $0) }
            if actual != v.expectedBool {
                print("FAIL [c-abi smartPunct] \(v.name): expected \(String(describing: v.expectedBool)), got \(actual)")
                failures += 1
            }
        default:
            failures += 1
        }
    }

    if let handle = vitek_session_create(nil) {
        defer { vitek_session_destroy(handle) }
        for v in spec.predictions {
            let packsCSV = v.packs ?? ""
            _ = packsCSV.withCString { vitek_session_set_vocabulary_packs(handle, $0) }
            var cands = [VitekCandidate](repeating: VitekCandidate(), count: max(v.limit, 1))
            let useComplete = v.completePhrases ?? false
            let n = v.context.withCString { ctxPtr in
                v.prefix.withCString { pfxPtr in
                    if useComplete {
                        vitek_session_suggest_ex(handle, ctxPtr, pfxPtr, Int32(v.limit), true, &cands, Int32(cands.count))
                    } else {
                        vitek_session_suggest(handle, ctxPtr, pfxPtr, Int32(v.limit), &cands, Int32(cands.count))
                    }
                }
            }
            let got = (0..<Int(n)).compactMap { cands[$0].text_utf8.map { String(cString: $0) } }
            if got != v.expectedTop {
                print("FAIL [c-abi predict] \(v.name): expected \(v.expectedTop), got \(got)")
                failures += 1
            }
        }
    } else {
        failures += 1
    }

    for v in spec.languageMode {
        let actual = LanguageModeResolver.effectiveVietnamese(
            globalEnabled: v.globalEnabled,
            focusPreferEnglish: v.focusPreferEnglish,
            isSecureInput: v.isSecureInput,
            isStructuredASCIIField: v.isStructuredASCIIField,
            bundleID: v.bundleID,
            excludedBundleIDs: Set(v.excludedBundleIDs),
            rememberAppMode: v.rememberAppMode,
            perAppModes: v.perAppModes,
            manualFieldOverride: v.manualFieldOverride
        )
        if actual != v.expectedVietnamese {
            print("FAIL [swift langMode] \(v.name): expected \(v.expectedVietnamese), got \(actual)")
            failures += 1
        }
    }

    for v in spec.backups {
        switch v.kind {
        case "normalize":
            let swiftOut = try? VitekBackupBundle.decode(v.input).encode()
            if swiftOut != v.expected {
                print("FAIL [swift backup] \(v.name)")
                failures += 1
            }
            let needed = v.input.withCString { vitek_backup_validate_and_normalize($0, nil, 0) }
            var buf = [CChar](repeating: 0, count: max(Int(needed) + 1, 1))
            _ = v.input.withCString { vitek_backup_validate_and_normalize($0, &buf, Int32(buf.count)) }
            let cOut = needed >= 0 ? String(decoding: buf.prefix(Int(needed)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
            if cOut != v.expected {
                print("FAIL [c-abi backup] \(v.name)")
                failures += 1
            }
        case "merge":
            let incoming = v.incoming ?? ""
            let swiftOut = (try? VitekBackupBundle.decode(v.input)).flatMap { local in
                (try? VitekBackupBundle.decode(incoming)).map { inc in
                    VitekBackupBundle.merge(local: local, incoming: inc).encode()
                }
            }
            if swiftOut != v.expected {
                print("FAIL [swift backup merge] \(v.name)")
                failures += 1
            }
            let needed = v.input.withCString { l in incoming.withCString { r in vitek_backup_merge(l, r, nil, 0) } }
            var buf = [CChar](repeating: 0, count: max(Int(needed) + 1, 1))
            _ = v.input.withCString { l in incoming.withCString { r in vitek_backup_merge(l, r, &buf, Int32(buf.count)) } }
            let cOut = needed >= 0 ? String(decoding: buf.prefix(Int(needed)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
            if cOut != v.expected {
                print("FAIL [c-abi backup merge] \(v.name)")
                failures += 1
            }
        case "reject":
            let swiftOK = (try? VitekBackupBundle.decode(v.input)) != nil
            let cNeeded = v.input.withCString { vitek_backup_validate_and_normalize($0, nil, 0) }
            if swiftOK || cNeeded != -1 {
                print("FAIL [backup reject] \(v.name): swiftOK=\(swiftOK) cNeeded=\(cNeeded)")
                failures += 1
            }
        default:
            failures += 1
        }
    }

    func decodeHexBytes(_ hex: String) -> [UInt8] {
        var bytes: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            bytes.append(UInt8(hex[idx..<next], radix: 16) ?? 0)
            idx = next
        }
        return bytes
    }
    for v in spec.encryptedBackups {
        switch v.kind {
        case "seal_deterministic":
            guard let json = v.backupJSON, let saltHex = v.saltHex, let nonceHex = v.nonceHex,
                  let iters = v.iterations, let expected = v.expectedEnvelope,
                  let bundle = try? VitekBackupBundle.decode(json),
                  let actual = try? VitekEncryptedBackup.sealDeterministic(
                      bundle, passphrase: v.passphrase, salt: decodeHexBytes(saltHex),
                      nonce: decodeHexBytes(nonceHex), iterations: iters
                  ),
                  actual == expected else {
                print("FAIL [swift e2ee seal] \(v.name)")
                failures += 1
                continue
            }
        case "open":
            guard let env = v.envelope, let expected = v.expectedPlaintext else {
                failures += 1
                continue
            }
            let swiftOut = (try? VitekEncryptedBackup.open(env, passphrase: v.passphrase))?.encode()
            if swiftOut != expected {
                print("FAIL [swift e2ee open] \(v.name)")
                failures += 1
            }
            let needed = env.withCString { e in v.passphrase.withCString { p in vitek_backup_decrypt(e, p, nil, 0) } }
            var buf = [CChar](repeating: 0, count: max(Int(needed) + 1, 1))
            _ = env.withCString { e in v.passphrase.withCString { p in vitek_backup_decrypt(e, p, &buf, Int32(buf.count)) } }
            let cOut = needed >= 0 ? String(decoding: buf.prefix(Int(needed)).map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
            if cOut != expected {
                print("FAIL [c-abi e2ee open] \(v.name)")
                failures += 1
            }
        case "reject":
            let env = v.envelope ?? ""
            let swiftOK = (try? VitekEncryptedBackup.open(env, passphrase: v.passphrase)) != nil
            let cNeeded = env.withCString { e in v.passphrase.withCString { p in vitek_backup_decrypt(e, p, nil, 0) } }
            if swiftOK || cNeeded != -1 {
                print("FAIL [e2ee reject] \(v.name): swiftOK=\(swiftOK) cNeeded=\(cNeeded)")
                failures += 1
            }
        default:
            failures += 1
        }
    }

    return failures
}

// MARK: - CLI Entrypoint

let args = CommandLine.arguments
let mode = args.count >= 2 ? args[1] : "--help"
let targetPath = args.count >= 3 ? args[2] : "spec/test-vectors.json"
let targetURL = URL(fileURLWithPath: targetPath)

func writeStderr(_ message: String) {
    FileHandle.standardError.write(Data(message.utf8))
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

switch mode {
case "--generate":
    let spec = buildSpec()
    let data = try encoder.encode(spec) + Data("\n".utf8)
    try FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: targetURL)
    print("Generated \(targetPath): \(spec.totalVectors) vectors (typing=\(spec.typing.count), shortcuts=\(spec.shortcuts.count), conversions=\(spec.conversions.count), smartPunct=\(spec.smartPunctuation.count), predictions=\(spec.predictions.count), langMode=\(spec.languageMode.count), suggestionShortcuts=\(spec.suggestionShortcuts.count), backups=\(spec.backups.count), encryptedBackups=\(spec.encryptedBackups.count))")

case "--check":
    let spec = buildSpec()
    let expectedData = try encoder.encode(spec) + Data("\n".utf8)
    guard let existing = try? Data(contentsOf: targetURL), existing == expectedData else {
        writeStderr("Golden spec \(targetPath) is out of date. Run: swift run vitek-spec --generate \(targetPath)\n")
        exit(1)
    }
    print("Checked \(targetPath): \(spec.totalVectors) vectors up to date")

case "--verify":
    let data = try Data(contentsOf: targetURL)
    let spec = try JSONDecoder().decode(GoldenSpec.self, from: data)
    let failures = verifySpec(spec)
    if failures > 0 {
        writeStderr("FAILED \(failures) vector checks in \(targetPath)\n")
        exit(1)
    }
    print("Verified \(targetPath): \(spec.totalVectors) vectors matched Swift and CVitekCore C ABI")

default:
    writeStderr("Usage: vitek-spec <--generate|--check|--verify> [spec/test-vectors.json]\n")
    exit(2)
}
