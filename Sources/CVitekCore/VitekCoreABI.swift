import CVitekCoreHeaders
import VitekEngine
import VitekSession

// Pure-Swift 6, zero-Foundation C11 ABI bridge for Linux (`libVitekCore.so`), Windows (`VitekCore.dll`),
// and Android JNI (`libVitekCore.so`).

private let coreVersionLiteral: StaticString = "20261228.1.001"

private final class ScratchArena {
    private var base: UnsafeMutablePointer<CChar>?
    private var capacity: Int = 0
    private var used: Int = 0

    deinit {
        base?.deallocate()
    }

    func reset(requiring bytes: Int) {
        used = 0
        let needed = max(bytes, 1)
        if needed > capacity {
            base?.deallocate()
            let nextCap = max(needed, max(capacity * 2, 256))
            base = .allocate(capacity: nextCap)
            capacity = nextCap
        }
    }

    func append(_ string: String) -> (ptr: UnsafePointer<CChar>, len: UInt32) {
        let utf8 = string.utf8
        let byteCount = utf8.count
        let start = used
        let dst = base!.advanced(by: start)
        var offset = 0
        for byte in utf8 {
            dst[offset] = CChar(bitPattern: byte)
            offset += 1
        }
        dst[byteCount] = 0
        used += byteCount + 1
        return (UnsafePointer(dst), UInt32(byteCount))
    }
}

private final class VitekSessionBox {
    var session: InputSession
    let arena = ScratchArena()
    var explicitCustomEnglishWords: Set<String> = []
    var enabledPacks: Set<DomainVocabularyPack> = []

    init(options: EngineOptions, shortcutsInEnglishMode: Bool, autoNormalizeTeencode: Bool) {
        self.session = InputSession(
            engine: VitekEngine(options: options),
            shortcuts: Shortcuts(),
            shortcutsInEnglishMode: shortcutsInEnglishMode,
            autoNormalizeTeencode: autoNormalizeTeencode
        )
    }

    func syncEffectiveEnglishWords() {
        var effective = explicitCustomEnglishWords
        effective.formUnion(DomainVocabularyPack.protectedEnglishTerms(for: enabledPacks))
        session.engine.options.customEnglishWords = effective
    }

    func writeCommands(
        _ commands: [HostCommand],
        to outCmds: UnsafeMutablePointer<VitekCommand>?,
        cap: Int32
    ) -> Int32 {
        let total = commands.count
        guard let outCmds, cap > 0, total > 0 else { return Int32(total) }
        let count = min(total, Int(cap))

        var requiredBytes = 0
        for i in 0..<count {
            switch commands[i] {
            case .mark(let text), .insert(let text):
                requiredBytes += text.utf8.count + 1
            case .moveCaretLeft:
                break
            }
        }
        arena.reset(requiring: requiredBytes)

        for i in 0..<count {
            switch commands[i] {
            case .mark(let text):
                let stored = arena.append(text)
                outCmds[i] = VitekCommand(
                    kind: VITEK_CMD_MARK.rawValue,
                    text_utf8: stored.ptr,
                    text_len: stored.len,
                    back_utf16: 0,
                    back_chars: 0
                )
            case .insert(let text):
                let stored = arena.append(text)
                outCmds[i] = VitekCommand(
                    kind: VITEK_CMD_INSERT.rawValue,
                    text_utf8: stored.ptr,
                    text_len: stored.len,
                    back_utf16: 0,
                    back_chars: 0
                )
            case .moveCaretLeft(let utf16, let chars):
                outCmds[i] = VitekCommand(
                    kind: VITEK_CMD_MOVE_CARET_LEFT.rawValue,
                    text_utf8: nil,
                    text_len: 0,
                    back_utf16: UInt32(max(0, utf16)),
                    back_chars: UInt32(max(0, chars))
                )
            }
        }
        return Int32(total)
    }

    func writeCandidates(
        _ candidates: [WordCandidate],
        to outCands: UnsafeMutablePointer<VitekCandidate>?,
        cap: Int32
    ) -> Int32 {
        let total = candidates.count
        guard let outCands, cap > 0, total > 0 else { return Int32(total) }
        let count = min(total, Int(cap))

        var requiredBytes = 0
        for i in 0..<count {
            requiredBytes += candidates[i].text.utf8.count + 1
            if let suffix = candidates[i].expectedReplacedSuffix {
                requiredBytes += suffix.utf8.count + 1
            }
        }
        arena.reset(requiring: requiredBytes)

        for i in 0..<count {
            let cand = candidates[i]
            let storedText = arena.append(cand.text)
            let suffixPtr: UnsafePointer<CChar>?
            let suffixLen: UInt32
            if let expected = cand.expectedReplacedSuffix {
                let storedSuffix = arena.append(expected)
                suffixPtr = storedSuffix.ptr
                suffixLen = storedSuffix.len
            } else {
                suffixPtr = nil
                suffixLen = 0
            }
            outCands[i] = VitekCandidate(
                text_utf8: storedText.ptr,
                text_len: storedText.len,
                expected_suffix_utf8: suffixPtr,
                expected_suffix_len: suffixLen,
                source: mapSource(cand.source),
                score: Int32(clamping: cand.score),
                replacement_utf16_len: Int32(cand.replacementUTF16Length ?? -1),
                appends_space: cand.appendsSpace ? 1 : 0
            )
        }
        return Int32(total)
    }
}

@inline(__always)
private func box(from handle: OpaquePointer?) -> VitekSessionBox? {
    guard let handle else { return nil }
    return Unmanaged<VitekSessionBox>.fromOpaque(UnsafeRawPointer(handle)).takeUnretainedValue()
}

@inline(__always)
private func decodeOptions(_ raw: UnsafePointer<VitekOptions>?) -> (EngineOptions, Bool, Bool) {
    guard let opts = raw?.pointee else {
        return (EngineOptions(), false, false)
    }
    let method: InputMethod = opts.input_method == VITEK_INPUT_VNI.rawValue ? .vni : .telex
    let tone: ToneStyle = opts.tone_style == VITEK_TONE_TRADITIONAL.rawValue ? .traditional : .modern
    let engineOpts = EngineOptions(
        inputMethod: method,
        automaticallyDetectsMethod: opts.automatically_detects_method != 0,
        toneStyle: tone,
        spellCheck: opts.spell_check != 0,
        restoreInvalidWords: opts.restore_invalid_words != 0,
        standaloneW: opts.standalone_w != 0,
        bracketVowels: opts.bracket_vowels != 0,
        quickStartConsonants: opts.quick_start_consonants != 0,
        quickEndConsonants: opts.quick_end_consonants != 0,
        keepEnglishWords: opts.keep_english_words != 0,
        quickTelexW: opts.quick_telex_w != 0,
        smartTypoRecovery: opts.smart_typo_recovery != 0
    )
    return (engineOpts, opts.shortcuts_in_english_mode != 0, opts.auto_normalize_teencode != 0)
}

@inline(__always)
private func mapSource(_ source: WordCandidate.Source) -> UInt32 {
    switch source {
    case .dictionary: VITEK_CANDIDATE_DICTIONARY.rawValue
    case .phrase: VITEK_CANDIDATE_PHRASE.rawValue
    case .identifier: VITEK_CANDIDATE_IDENTIFIER.rawValue
    case .keyword: VITEK_CANDIDATE_KEYWORD.rawValue
    case .system: VITEK_CANDIDATE_SYSTEM.rawValue
    case .emoji: VITEK_CANDIDATE_EMOJI.rawValue
    case .calculation: VITEK_CANDIDATE_CALCULATION.rawValue
    case .correction: VITEK_CANDIDATE_CORRECTION.rawValue
    }
}

private func mapConvertMode(_ mode: UInt32) -> TextConverter.LegacyEncoding? {
    switch mode {
    case VITEK_CONVERT_AUTO_TO_UNICODE.rawValue: .autoToUnicode
    case VITEK_CONVERT_NFD_TO_NFC.rawValue: .nfdToNFC
    case VITEK_CONVERT_STRIP_ACCENTS.rawValue: .stripAccents
    case VITEK_CONVERT_VNI_WINDOWS.rawValue: .vniWindows
    case VITEK_CONVERT_TCVN3.rawValue: .tcvn3
    case VITEK_CONVERT_UPPERCASE.rawValue: .uppercase
    case VITEK_CONVERT_LOWERCASE.rawValue: .lowercase
    case VITEK_CONVERT_TITLE_CASE.rawValue: .titleCase
    case VITEK_CONVERT_NORMALIZE_TEENCODE.rawValue: .normalizeTeencode
    case VITEK_CONVERT_AUTO_PUNCTUATE.rawValue: .autoPunctuate
    case VITEK_CONVERT_RESTORE_DIACRITICS_OFFLINE.rawValue: .restoreDiacriticsOffline
    case VITEK_CONVERT_RETRO_CONVERT_TELEX_VNI.rawValue: .retroConvertTelexVNI
    case VITEK_CONVERT_CLEAN_FORMATTING.rawValue: .cleanFormatting
    case VITEK_CONVERT_MODERN_TONE_STYLE.rawValue: .modernToneStyle
    case VITEK_CONVERT_TRADITIONAL_TONE_STYLE.rawValue: .traditionalToneStyle
    case VITEK_CONVERT_URL_SLUG.rawValue: .urlSlug
    case VITEK_CONVERT_NUMBER_TO_VIETNAMESE_WORDS.rawValue: .numberToVietnameseWords
    case VITEK_CONVERT_PROOFREAD_SPELLING.rawValue: .proofreadSpelling
    case VITEK_CONVERT_POLISH_VIETNAMESE.rawValue: .polishVietnameseSentence
    default: nil
    }
}

private func writeUTF8String(_ text: String, to outBuf: UnsafeMutablePointer<CChar>?, cap: Int32) -> Int32 {
    let utf8 = text.utf8
    let total = utf8.count
    guard let outBuf, cap > 0 else { return Int32(total) }
    let limit = Int(cap) - 1
    var written = 0
    for byte in utf8 {
        if written >= limit { break }
        outBuf[written] = CChar(bitPattern: byte)
        written += 1
    }
    outBuf[written] = 0
    return Int32(total)
}

// MARK: - Version & Options

@_cdecl("vitek_core_abi_version")
public func _vitek_core_abi_version() -> UInt32 {
    VITEK_CORE_ABI_VERSION
}

@_cdecl("vitek_core_version")
public func _vitek_core_version() -> UnsafePointer<CChar>? {
    UnsafeRawPointer(coreVersionLiteral.utf8Start).assumingMemoryBound(to: CChar.self)
}

@_cdecl("vitek_options_default")
public func _vitek_options_default() -> VitekOptions {
    let defaults = EngineOptions()
    return VitekOptions(
        struct_size: UInt32(MemoryLayout<VitekOptions>.size),
        input_method: defaults.inputMethod == .vni ? VITEK_INPUT_VNI.rawValue : VITEK_INPUT_TELEX.rawValue,
        tone_style: defaults.toneStyle == .traditional ? VITEK_TONE_TRADITIONAL.rawValue : VITEK_TONE_MODERN.rawValue,
        automatically_detects_method: defaults.automaticallyDetectsMethod ? 1 : 0,
        spell_check: defaults.spellCheck ? 1 : 0,
        restore_invalid_words: defaults.restoreInvalidWords ? 1 : 0,
        standalone_w: defaults.standaloneW ? 1 : 0,
        bracket_vowels: defaults.bracketVowels ? 1 : 0,
        quick_start_consonants: defaults.quickStartConsonants ? 1 : 0,
        quick_end_consonants: defaults.quickEndConsonants ? 1 : 0,
        keep_english_words: defaults.keepEnglishWords ? 1 : 0,
        quick_telex_w: defaults.quickTelexW ? 1 : 0,
        smart_typo_recovery: defaults.smartTypoRecovery ? 1 : 0,
        shortcuts_in_english_mode: 0,
        auto_normalize_teencode: 0
    )
}

// MARK: - Session Lifecycle

@_cdecl("vitek_session_create")
public func _vitek_session_create(_ options: UnsafePointer<VitekOptions>?) -> OpaquePointer? {
    let (engineOpts, shortcutsInEN, teencode) = decodeOptions(options)
    let instance = VitekSessionBox(
        options: engineOpts,
        shortcutsInEnglishMode: shortcutsInEN,
        autoNormalizeTeencode: teencode
    )
    return OpaquePointer(Unmanaged.passRetained(instance).toOpaque())
}

@_cdecl("vitek_session_destroy")
public func _vitek_session_destroy(_ handle: OpaquePointer?) {
    guard let handle else { return }
    Unmanaged<VitekSessionBox>.fromOpaque(UnsafeRawPointer(handle)).release()
}

@_cdecl("vitek_session_set_options")
public func _vitek_session_set_options(_ handle: OpaquePointer?, _ options: UnsafePointer<VitekOptions>?) {
    guard let instance = box(from: handle), let options else { return }
    let (engineOpts, shortcutsInEN, teencode) = decodeOptions(options)
    instance.session.engine.options = engineOpts
    instance.syncEffectiveEnglishWords()
    instance.session.shortcutsInEnglishMode = shortcutsInEN
    instance.session.autoNormalizeTeencode = teencode
}

@_cdecl("vitek_session_set_context_hint")
public func _vitek_session_set_context_hint(_ handle: OpaquePointer?, _ hint: UInt32) {
    guard let instance = box(from: handle) else { return }
    switch hint {
    case VITEK_LANG_HINT_VIETNAMESE.rawValue:
        instance.session.engine.contextHint = .vietnamese
    case VITEK_LANG_HINT_ENGLISH.rawValue:
        instance.session.engine.contextHint = .english
    default:
        instance.session.engine.contextHint = .automatic
    }
}

@_cdecl("vitek_session_set_vietnamese")
public func _vitek_session_set_vietnamese(
    _ handle: OpaquePointer?,
    _ enabled: Bool,
    _ outCmds: UnsafeMutablePointer<VitekCommand>?,
    _ cmdCap: Int32
) -> Int32 {
    guard let instance = box(from: handle) else { return 0 }
    let commands = instance.session.setVietnamese(enabled)
    return instance.writeCommands(commands, to: outCmds, cap: cmdCap)
}

@_cdecl("vitek_session_is_vietnamese")
public func _vitek_session_is_vietnamese(_ handle: OpaquePointer?) -> Bool {
    guard let instance = box(from: handle) else { return false }
    return instance.session.isVietnamese
}

@_cdecl("vitek_session_is_composing")
public func _vitek_session_is_composing(_ handle: OpaquePointer?) -> Bool {
    guard let instance = box(from: handle) else { return false }
    return instance.session.engine.isComposing
}

// MARK: - Dictionaries & Shortcuts

@_cdecl("vitek_session_set_shortcuts")
public func _vitek_session_set_shortcuts(
    _ handle: OpaquePointer?,
    _ abbrs: UnsafePointer<UnsafePointer<CChar>?>?,
    _ exps: UnsafePointer<UnsafePointer<CChar>?>?,
    _ count: Int32
) -> Int32 {
    guard let instance = box(from: handle) else { return 0 }
    guard let abbrs, let exps, count > 0 else {
        instance.session.shortcuts = Shortcuts()
        return 0
    }
    var table: [String: String] = [:]
    table.reserveCapacity(Int(count))
    for i in 0..<Int(count) {
        guard let aPtr = abbrs[i], let ePtr = exps[i] else { continue }
        let abbr = String(cString: aPtr)
        let exp = String(cString: ePtr)
        guard !abbr.isEmpty, !exp.isEmpty else { continue }
        table[abbr] = exp
    }
    instance.session.shortcuts = Shortcuts(table)
    return Int32(instance.session.shortcuts.count)
}

@_cdecl("vitek_session_set_custom_english_words")
public func _vitek_session_set_custom_english_words(
    _ handle: OpaquePointer?,
    _ words: UnsafePointer<UnsafePointer<CChar>?>?,
    _ count: Int32
) -> Int32 {
    guard let instance = box(from: handle) else { return 0 }
    guard let words, count > 0 else {
        instance.explicitCustomEnglishWords = []
        instance.syncEffectiveEnglishWords()
        return 0
    }
    var set = Set<String>()
    set.reserveCapacity(Int(count))
    for i in 0..<Int(count) {
        guard let wPtr = words[i] else { continue }
        let word = TextConverter.lowercaseVietnamese(String(cString: wPtr))
        if !word.isEmpty { set.insert(word) }
    }
    instance.explicitCustomEnglishWords = set
    instance.syncEffectiveEnglishWords()
    return Int32(set.count)
}

@_cdecl("vitek_session_set_vocabulary_packs")
public func _vitek_session_set_vocabulary_packs(
    _ handle: OpaquePointer?,
    _ packIDsCSV: UnsafePointer<CChar>?
) -> UInt32 {
    guard let instance = box(from: handle) else { return 0 }
    let csv = packIDsCSV.map { String(cString: $0) } ?? ""
    instance.enabledPacks = DomainVocabularyPack.parseCSV(csv)
    instance.syncEffectiveEnglishWords()
    return UInt32(DomainVocabularyPack.bitmask(for: instance.enabledPacks))
}

// MARK: - Keystroke & Editing Protocol

@_cdecl("vitek_session_handle_key")
public func _vitek_session_handle_key(
    _ handle: OpaquePointer?,
    _ unicodeScalar: UInt32,
    _ eventKind: UInt32,
    _ outPassThrough: UnsafeMutablePointer<Bool>?,
    _ outCmds: UnsafeMutablePointer<VitekCommand>?,
    _ cmdCap: Int32
) -> Int32 {
    guard let instance = box(from: handle) else {
        outPassThrough?.pointee = true
        return 0
    }
    let event: HostEvent
    switch eventKind {
    case VITEK_EVENT_BACKSPACE.rawValue:
        event = .backspace
    case VITEK_EVENT_BOUNDARY.rawValue:
        event = .boundary
    default:
        guard let scalar = Unicode.Scalar(unicodeScalar) else {
            outPassThrough?.pointee = true
            return 0
        }
        event = .character(Character(scalar))
    }
    let output = instance.session.handle(event)
    outPassThrough?.pointee = output.passThrough
    return instance.writeCommands(output.commands, to: outCmds, cap: cmdCap)
}

@_cdecl("vitek_session_restore_raw_keys")
public func _vitek_session_restore_raw_keys(
    _ handle: OpaquePointer?,
    _ outCmds: UnsafeMutablePointer<VitekCommand>?,
    _ cmdCap: Int32
) -> Int32 {
    guard let instance = box(from: handle) else { return 0 }
    let commands = instance.session.restoreRawKeys()
    return instance.writeCommands(commands, to: outCmds, cap: cmdCap)
}

@_cdecl("vitek_session_flush")
public func _vitek_session_flush(
    _ handle: OpaquePointer?,
    _ outCmds: UnsafeMutablePointer<VitekCommand>?,
    _ cmdCap: Int32
) -> Int32 {
    guard let instance = box(from: handle) else { return 0 }
    let commands = instance.session.flush()
    return instance.writeCommands(commands, to: outCmds, cap: cmdCap)
}

@_cdecl("vitek_session_discard")
public func _vitek_session_discard(_ handle: OpaquePointer?) {
    guard let instance = box(from: handle) else { return }
    instance.session.discard()
}

@_cdecl("vitek_session_resume")
public func _vitek_session_resume(_ handle: OpaquePointer?, _ wordUTF8: UnsafePointer<CChar>?) -> Bool {
    guard let instance = box(from: handle), let wordUTF8 else { return false }
    return instance.session.resume(String(cString: wordUTF8))
}

@_cdecl("vitek_session_composition")
public func _vitek_session_composition(
    _ handle: OpaquePointer?,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let instance = box(from: handle) else { return 0 }
    return writeUTF8String(instance.session.engine.composition, to: outBuf, cap: bufCap)
}

// MARK: - Suggestions & Utilities

@_cdecl("vitek_session_suggest")
public func _vitek_session_suggest(
    _ handle: OpaquePointer?,
    _ contextUTF8: UnsafePointer<CChar>?,
    _ prefixUTF8: UnsafePointer<CChar>?,
    _ limit: Int32,
    _ outCandidates: UnsafeMutablePointer<VitekCandidate>?,
    _ candCap: Int32
) -> Int32 {
    _vitek_session_suggest_ex(handle, contextUTF8, prefixUTF8, limit, false, outCandidates, candCap)
}

@_cdecl("vitek_session_suggest_ex")
public func _vitek_session_suggest_ex(
    _ handle: OpaquePointer?,
    _ contextUTF8: UnsafePointer<CChar>?,
    _ prefixUTF8: UnsafePointer<CChar>?,
    _ limit: Int32,
    _ completePhrases: Bool,
    _ outCandidates: UnsafeMutablePointer<VitekCandidate>?,
    _ candCap: Int32
) -> Int32 {
    guard let instance = box(from: handle), let contextUTF8, limit > 0 else { return 0 }
    let context = String(cString: contextUTF8)
    let prefix = prefixUTF8.map { String(cString: $0) } ?? ""
    let rawPrefix = instance.session.engine.isComposing ? instance.session.engine.rawKeys : nil
    let candidates = WordPrediction.suggest(
        context: context,
        prefix: prefix,
        lexicon: PredictionLexicon.forPacks(instance.enabledPacks),
        shortcuts: instance.session.shortcuts,
        rawPrefix: rawPrefix,
        limit: Int(limit),
        completePhrases: completePhrases
    )
    return instance.writeCandidates(candidates, to: outCandidates, cap: candCap)
}

@_cdecl("vitek_convert_text")
public func _vitek_convert_text(
    _ textUTF8: UnsafePointer<CChar>?,
    _ mode: UInt32,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let textUTF8, let legacyMode = mapConvertMode(mode) else { return -1 }
    let result = TextConverter.convert(String(cString: textUTF8), mode: legacyMode)
    return writeUTF8String(result, to: outBuf, cap: bufCap)
}

@_cdecl("vitek_smart_should_capitalize")
public func _vitek_smart_should_capitalize(_ beforeUTF8: UnsafePointer<CChar>?) -> Bool {
    guard let beforeUTF8 else { return true }
    return SmartPunctuation.shouldCapitalizeNext(before: String(cString: beforeUTF8))
}

@_cdecl("vitek_smart_double_space_punctuation")
public func _vitek_smart_double_space_punctuation(
    _ clauseUTF8: UnsafePointer<CChar>?,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    let clause = clauseUTF8.map { String(cString: $0) } ?? ""
    return writeUTF8String(SmartPunctuation.doubleSpacePunctuation(for: clause), to: outBuf, cap: bufCap)
}

@_cdecl("vitek_smart_should_snap_left")
public func _vitek_smart_should_snap_left(_ unicodeScalar: UInt32, _ beforeUTF8: UnsafePointer<CChar>?) -> Bool {
    guard let beforeUTF8, let scalar = Unicode.Scalar(unicodeScalar) else { return false }
    return SmartPunctuation.shouldSnapPunctuationLeft(Character(scalar), contextBeforeCaret: String(cString: beforeUTF8))
}

@_cdecl("vitek_inline_calculate")
public func _vitek_inline_calculate(
    _ exprUTF8: UnsafePointer<CChar>?,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let exprUTF8, let result = InlineCalculator.evaluate(String(cString: exprUTF8)) else { return -1 }
    return writeUTF8String(result, to: outBuf, cap: bufCap)
}

// MARK: - Cross-Platform `.vitekbackup` v1

@_cdecl("vitek_backup_validate_and_normalize")
public func _vitek_backup_validate_and_normalize(
    _ jsonUTF8: UnsafePointer<CChar>?,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let jsonUTF8,
          let bundle = try? VitekBackupBundle.decode(String(cString: jsonUTF8)) else {
        return -1
    }
    return writeUTF8String(bundle.encode(), to: outBuf, cap: bufCap)
}

@_cdecl("vitek_backup_merge")
public func _vitek_backup_merge(
    _ localJSONUTF8: UnsafePointer<CChar>?,
    _ incomingJSONUTF8: UnsafePointer<CChar>?,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let localJSONUTF8, let incomingJSONUTF8,
          let local = try? VitekBackupBundle.decode(String(cString: localJSONUTF8)),
          let incoming = try? VitekBackupBundle.decode(String(cString: incomingJSONUTF8)) else {
        return -1
    }
    let merged = VitekBackupBundle.merge(local: local, incoming: incoming)
    return writeUTF8String(merged.encode(), to: outBuf, cap: bufCap)
}

@_cdecl("vitek_backup_encrypt")
public func _vitek_backup_encrypt(
    _ backupJSONUTF8: UnsafePointer<CChar>?,
    _ passphraseUTF8: UnsafePointer<CChar>?,
    _ iterations: UInt32,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let backupJSONUTF8, let passphraseUTF8 else { return -1 }
    let iter = iterations == 0 ? VitekEncryptedBackup.defaultIterations : Int(iterations)
    guard let bundle = try? VitekBackupBundle.decode(String(cString: backupJSONUTF8)),
          let envelope = try? VitekEncryptedBackup.seal(
              bundle,
              passphrase: String(cString: passphraseUTF8),
              iterations: iter
          ) else {
        return -1
    }
    return writeUTF8String(envelope, to: outBuf, cap: bufCap)
}

@_cdecl("vitek_backup_decrypt")
public func _vitek_backup_decrypt(
    _ envelopeJSONUTF8: UnsafePointer<CChar>?,
    _ passphraseUTF8: UnsafePointer<CChar>?,
    _ outBuf: UnsafeMutablePointer<CChar>?,
    _ bufCap: Int32
) -> Int32 {
    guard let envelopeJSONUTF8, let passphraseUTF8,
          let bundle = try? VitekEncryptedBackup.open(
              String(cString: envelopeJSONUTF8),
              passphrase: String(cString: passphraseUTF8)
          ) else {
        return -1
    }
    return writeUTF8String(bundle.encode(), to: outBuf, cap: bufCap)
}
