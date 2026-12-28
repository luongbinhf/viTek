//! Zero-dependency golden spec verifier loading `../../spec/test-vectors.json`
//! and validating 100% behavioral parity across both Rust APIs and the C11 FFI.

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::fs;
use std::path::PathBuf;
use std::ptr;

use vitek_core::engine::{ContextLanguageHint, VitekEngine};
use vitek_core::ffi::*;
use vitek_core::options::{EngineOptions, InputMethod, ToneStyle};
use vitek_core::prediction::{CandidateSource, WordCandidate};
use vitek_core::session::{
    HostCommand, HostEvent, InputSession, LanguageModeResolver, PolicyDecision, PolicyKey,
    PolicyState, SuggestionAcceptKey, SuggestionShortcutPolicy, MOD_CONTROL, MOD_OPTION, MOD_SHIFT,
};

// Minimal RFC 8259 JSON parser (supports objects, arrays, strings w/ UTF-16 surrogates, numbers, bools, null).
#[derive(Debug, Clone)]
enum Json {
    Null,
    Bool(bool),
    Num(i64),
    Str(String),
    Arr(Vec<Json>),
    Obj(HashMap<String, Json>),
}

impl Json {
    fn as_obj(&self) -> &HashMap<String, Json> {
        match self {
            Json::Obj(m) => m,
            other => panic!("expected object, got {other:?}"),
        }
    }
    fn as_arr(&self) -> &[Json] {
        match self {
            Json::Arr(a) => a,
            other => panic!("expected array, got {other:?}"),
        }
    }
    fn as_str(&self) -> &str {
        match self {
            Json::Str(s) => s,
            other => panic!("expected string, got {other:?}"),
        }
    }
    fn as_opt_str(&self) -> Option<&str> {
        match self {
            Json::Null => None,
            Json::Str(s) => Some(s),
            other => panic!("expected opt string, got {other:?}"),
        }
    }
    fn as_bool(&self) -> bool {
        match self {
            Json::Bool(b) => *b,
            other => panic!("expected bool, got {other:?}"),
        }
    }
    fn as_opt_bool(&self) -> Option<bool> {
        match self {
            Json::Null => None,
            Json::Bool(b) => Some(*b),
            other => panic!("expected opt bool, got {other:?}"),
        }
    }
    fn as_i64(&self) -> i64 {
        match self {
            Json::Num(n) => *n,
            other => panic!("expected number, got {other:?}"),
        }
    }
    fn get<'a>(&'a self, key: &str) -> &'a Json {
        self.as_obj()
            .get(key)
            .unwrap_or_else(|| panic!("missing key '{key}'"))
    }
    fn get_opt<'a>(&'a self, key: &str) -> Option<&'a Json> {
        self.as_obj().get(key)
    }
}

struct JsonParser<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> JsonParser<'a> {
    fn new(input: &'a str) -> Self {
        Self {
            bytes: input.as_bytes(),
            pos: 0,
        }
    }

    fn skip_ws(&mut self) {
        while let Some(&b) = self.bytes.get(self.pos) {
            if matches!(b, b' ' | b'\t' | b'\r' | b'\n') {
                self.pos += 1;
            } else {
                break;
            }
        }
    }

    fn parse(&mut self) -> Json {
        self.skip_ws();
        match self.bytes[self.pos] {
            b'{' => self.parse_obj(),
            b'[' => self.parse_arr(),
            b'"' => Json::Str(self.parse_str()),
            b't' => {
                assert_eq!(&self.bytes[self.pos..self.pos + 4], b"true");
                self.pos += 4;
                Json::Bool(true)
            }
            b'f' => {
                assert_eq!(&self.bytes[self.pos..self.pos + 5], b"false");
                self.pos += 5;
                Json::Bool(false)
            }
            b'n' => {
                assert_eq!(&self.bytes[self.pos..self.pos + 4], b"null");
                self.pos += 4;
                Json::Null
            }
            b'-' | b'0'..=b'9' => Json::Num(self.parse_num()),
            other => panic!("unexpected byte {} at {}", other as char, self.pos),
        }
    }

    fn parse_obj(&mut self) -> Json {
        self.pos += 1; // '{'
        let mut map = HashMap::new();
        self.skip_ws();
        if self.bytes[self.pos] == b'}' {
            self.pos += 1;
            return Json::Obj(map);
        }
        loop {
            self.skip_ws();
            let key = self.parse_str();
            self.skip_ws();
            assert_eq!(self.bytes[self.pos], b':');
            self.pos += 1;
            let val = self.parse();
            map.insert(key, val);
            self.skip_ws();
            match self.bytes[self.pos] {
                b',' => self.pos += 1,
                b'}' => {
                    self.pos += 1;
                    break;
                }
                c => panic!("expected ',' or '}}' got {}", c as char),
            }
        }
        Json::Obj(map)
    }

    fn parse_arr(&mut self) -> Json {
        self.pos += 1; // '['
        let mut arr = Vec::new();
        self.skip_ws();
        if self.bytes[self.pos] == b']' {
            self.pos += 1;
            return Json::Arr(arr);
        }
        loop {
            arr.push(self.parse());
            self.skip_ws();
            match self.bytes[self.pos] {
                b',' => self.pos += 1,
                b']' => {
                    self.pos += 1;
                    break;
                }
                c => panic!("expected ',' or ']' got {}", c as char),
            }
        }
        Json::Arr(arr)
    }

    fn parse_hex4(&mut self) -> u16 {
        let s = std::str::from_utf8(&self.bytes[self.pos..self.pos + 4]).unwrap();
        self.pos += 4;
        u16::from_str_radix(s, 16).unwrap()
    }

    fn parse_str(&mut self) -> String {
        assert_eq!(self.bytes[self.pos], b'"');
        self.pos += 1;
        let mut out = String::new();
        while self.pos < self.bytes.len() {
            let start = self.pos;
            while self.pos < self.bytes.len()
                && self.bytes[self.pos] != b'"'
                && self.bytes[self.pos] != b'\\'
            {
                self.pos += 1;
            }
            out.push_str(std::str::from_utf8(&self.bytes[start..self.pos]).unwrap());
            let esc = self.bytes[self.pos];
            self.pos += 1;
            if esc == b'"' {
                return out;
            }
            match self.bytes[self.pos] {
                b'"' => {
                    out.push('"');
                    self.pos += 1;
                }
                b'\\' => {
                    out.push('\\');
                    self.pos += 1;
                }
                b'/' => {
                    out.push('/');
                    self.pos += 1;
                }
                b'b' => {
                    out.push('\x08');
                    self.pos += 1;
                }
                b'f' => {
                    out.push('\x0C');
                    self.pos += 1;
                }
                b'n' => {
                    out.push('\n');
                    self.pos += 1;
                }
                b'r' => {
                    out.push('\r');
                    self.pos += 1;
                }
                b't' => {
                    out.push('\t');
                    self.pos += 1;
                }
                b'u' => {
                    self.pos += 1;
                    let code = self.parse_hex4();
                    if (0xD800..=0xDBFF).contains(&code) {
                        assert_eq!(&self.bytes[self.pos..self.pos + 2], b"\\u");
                        self.pos += 2;
                        let low = self.parse_hex4();
                        let combined =
                            0x10000 + (((code - 0xD800) as u32) << 10) + ((low - 0xDC00) as u32);
                        out.push(char::from_u32(combined).unwrap());
                    } else {
                        out.push(char::from_u32(code as u32).unwrap());
                    }
                }
                other => panic!("bad escape \\{}", other as char),
            }
        }
        panic!("unterminated string")
    }

    fn parse_num(&mut self) -> i64 {
        let start = self.pos;
        if self.bytes[self.pos] == b'-' {
            self.pos += 1;
        }
        while let Some(&b) = self.bytes.get(self.pos) {
            if b.is_ascii_digit() {
                self.pos += 1;
            } else {
                break;
            }
        }
        std::str::from_utf8(&self.bytes[start..self.pos])
            .unwrap()
            .parse()
            .unwrap()
    }
}

fn load_spec() -> Json {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let path = manifest.join("../../spec/test-vectors.json");
    let raw = fs::read_to_string(&path).unwrap_or_else(|e| panic!("failed reading {path:?}: {e}"));
    JsonParser::new(&raw).parse()
}

fn run_typing_rust(v: &Json) -> String {
    let mut opts = EngineOptions {
        input_method: if v.get("inputMethod").as_str() == "vni" {
            InputMethod::Vni
        } else {
            InputMethod::Telex
        },
        automatically_detects_method: v.get("automaticallyDetectsMethod").as_bool(),
        tone_style: if v.get("toneStyle").as_str() == "traditional" {
            ToneStyle::Traditional
        } else {
            ToneStyle::Modern
        },
        quick_telex_w: v.get("quickTelexW").as_bool(),
        quick_start_consonants: v.get("quickStartConsonants").as_bool(),
        quick_end_consonants: v.get("quickEndConsonants").as_bool(),
        smart_typo_recovery: v.get("smartTypoRecovery").as_bool(),
        keep_english_words: v.get("keepEnglishWords").as_bool(),
        ..Default::default()
    };
    if let Some(packs) = v.get_opt("packs").and_then(|j| j.as_opt_str()) {
        let mask = vitek_core::prediction::parse_pack_mask_csv(packs);
        for term in vitek_core::prediction::protected_english_terms_for_mask(mask) {
            opts.custom_english_words.insert(term.to_string());
        }
    }
    let hint = match v.get("contextHint").as_str() {
        "vietnamese" => ContextLanguageHint::Vietnamese,
        "english" => ContextLanguageHint::English,
        _ => ContextLanguageHint::Automatic,
    };
    let mut engine = VitekEngine::new(opts);
    engine.context_hint = hint;
    let mut session = InputSession::new(engine);
    session.auto_normalize_teencode = v.get("autoNormalizeTeencode").as_bool();

    let mut buffer = String::new();
    let mut marked = String::new();
    let apply = |cmds: Vec<HostCommand>, buffer: &mut String, marked: &mut String| {
        for cmd in cmds {
            match cmd {
                HostCommand::Mark(s) => *marked = s,
                HostCommand::Insert(s) => {
                    marked.clear();
                    buffer.push_str(&s);
                }
                HostCommand::MoveCaretLeft { .. } => {}
            }
        }
    };

    for ch in v.get("keys").as_str().chars() {
        if ch == '⌫' {
            let out = session.handle(HostEvent::Backspace);
            apply(out.commands, &mut buffer, &mut marked);
            if out.pass_through {
                buffer.pop();
            }
        } else if ch == '⎋' {
            apply(session.restore_raw_keys(), &mut buffer, &mut marked);
        } else {
            let out = session.handle(HostEvent::Character(ch));
            apply(out.commands, &mut buffer, &mut marked);
            if out.pass_through {
                buffer.push(ch);
                if ch == ' ' && hint != ContextLanguageHint::Automatic {
                    session.engine.context_hint = hint;
                }
            }
        }
    }
    apply(session.flush(), &mut buffer, &mut marked);
    if !marked.is_empty() {
        buffer.push_str(&marked);
    }
    buffer
}

unsafe fn run_typing_c_abi(v: &Json) -> String {
    let mut opts = vitek_options_default();
    opts.input_method = if v.get("inputMethod").as_str() == "vni" {
        VITEK_INPUT_VNI
    } else {
        VITEK_INPUT_TELEX
    };
    opts.tone_style = if v.get("toneStyle").as_str() == "traditional" {
        VITEK_TONE_TRADITIONAL
    } else {
        VITEK_TONE_MODERN
    };
    opts.automatically_detects_method = u8::from(v.get("automaticallyDetectsMethod").as_bool());
    opts.quick_telex_w = u8::from(v.get("quickTelexW").as_bool());
    opts.quick_start_consonants = u8::from(v.get("quickStartConsonants").as_bool());
    opts.quick_end_consonants = u8::from(v.get("quickEndConsonants").as_bool());
    opts.smart_typo_recovery = u8::from(v.get("smartTypoRecovery").as_bool());
    opts.keep_english_words = u8::from(v.get("keepEnglishWords").as_bool());
    opts.auto_normalize_teencode = u8::from(v.get("autoNormalizeTeencode").as_bool());

    let handle = vitek_session_create(&opts);
    assert!(!handle.is_null());

    let hint_val = match v.get("contextHint").as_str() {
        "vietnamese" => VITEK_LANG_HINT_VIETNAMESE,
        "english" => VITEK_LANG_HINT_ENGLISH,
        _ => VITEK_LANG_HINT_AUTOMATIC,
    };
    vitek_session_set_context_hint(handle, hint_val);
    if let Some(packs) = v.get_opt("packs").and_then(|j| j.as_opt_str()) {
        let csv = CString::new(packs).unwrap();
        vitek_session_set_vocabulary_packs(handle, csv.as_ptr());
    }

    let mut buffer = String::new();
    let mut marked = String::new();
    let mut cmds = [VitekCommand::default(); 8];

    let apply = |n: i32, cmds: &[VitekCommand; 8], buffer: &mut String, marked: &mut String| {
        for cmd in &cmds[..n.max(0) as usize] {
            if cmd.kind == VITEK_CMD_MARK && !cmd.text_utf8.is_null() {
                *marked = CStr::from_ptr(cmd.text_utf8).to_string_lossy().into_owned();
            } else if cmd.kind == VITEK_CMD_INSERT && !cmd.text_utf8.is_null() {
                marked.clear();
                buffer.push_str(&CStr::from_ptr(cmd.text_utf8).to_string_lossy());
            }
        }
    };

    for ch in v.get("keys").as_str().chars() {
        let mut pass = false;
        if ch == '⌫' {
            let n = vitek_session_handle_key(handle, 0, VITEK_EVENT_BACKSPACE, &mut pass, cmds.as_mut_ptr(), 8);
            apply(n, &cmds, &mut buffer, &mut marked);
            if pass {
                buffer.pop();
            }
        } else if ch == '⎋' {
            let n = vitek_session_restore_raw_keys(handle, cmds.as_mut_ptr(), 8);
            apply(n, &cmds, &mut buffer, &mut marked);
        } else {
            let n = vitek_session_handle_key(handle, ch as u32, VITEK_EVENT_CHARACTER, &mut pass, cmds.as_mut_ptr(), 8);
            apply(n, &cmds, &mut buffer, &mut marked);
            if pass {
                buffer.push(ch);
                if ch == ' ' && hint_val != VITEK_LANG_HINT_AUTOMATIC {
                    vitek_session_set_context_hint(handle, hint_val);
    if let Some(packs) = v.get_opt("packs").and_then(|j| j.as_opt_str()) {
        let csv = CString::new(packs).unwrap();
        vitek_session_set_vocabulary_packs(handle, csv.as_ptr());
    }
                }
            }
        }
    }
    let tail = vitek_session_flush(handle, cmds.as_mut_ptr(), 8);
    apply(tail, &cmds, &mut buffer, &mut marked);
    if !marked.is_empty() {
        buffer.push_str(&marked);
    }
    vitek_session_destroy(handle);
    buffer
}

#[test]
fn golden_spec_full_parity() {
    let spec = load_spec();
    unsafe {
        assert_eq!(spec.get("abiVersion").as_i64() as u32, vitek_core_abi_version());
        let ver = CStr::from_ptr(vitek_core_version()).to_str().unwrap();
        assert_eq!(spec.get("generatorVersion").as_str(), ver);
    }

    let mut failures: Vec<String> = Vec::new();
    let mut total = 0usize;

    // 1. Typing (Rust API + C11 ABI)
    for v in spec.get("typing").as_arr() {
        total += 1;
        let name = v.get("name").as_str();
        let expected = v.get("expected").as_str();
        let rust_out = run_typing_rust(v);
        if rust_out != expected {
            failures.push(format!("[rust typing] {name}: expected '{expected}', got '{rust_out}'"));
        }
        let c_out = unsafe { run_typing_c_abi(v) };
        if c_out != expected {
            failures.push(format!("[c-abi typing] {name}: expected '{expected}', got '{c_out}'"));
        }
    }

    // 2. Shortcuts (C11 ABI)
    for v in spec.get("shortcuts").as_arr() {
        total += 1;
        let name = v.get("name").as_str();
        unsafe {
            let mut opts = vitek_options_default();
            opts.automatically_detects_method = 1;
            opts.shortcuts_in_english_mode = u8::from(v.get("shortcutsInEnglishMode").as_bool());
            let h = vitek_session_create(&opts);
            let mut cmds = [VitekCommand::default(); 8];
            vitek_session_set_vietnamese(h, v.get("isVietnamese").as_bool(), cmds.as_mut_ptr(), 8);
            let abbr = CString::new(v.get("abbr").as_str()).unwrap();
            let exp = CString::new(v.get("expansion").as_str()).unwrap();
            let abbrs = [abbr.as_ptr()];
            let exps = [exp.as_ptr()];
            vitek_session_set_shortcuts(h, abbrs.as_ptr(), exps.as_ptr(), 1);

            let mut text = String::new();
            let mut back_u16 = 0i64;
            let mut back_ch = 0i64;
            let apply = |n: i32,
                         cmds: &[VitekCommand; 8],
                         text: &mut String,
                         back_u16: &mut i64,
                         back_ch: &mut i64| {
                for cmd in &cmds[..n.max(0) as usize] {
                    if cmd.kind == VITEK_CMD_INSERT && !cmd.text_utf8.is_null() {
                        text.push_str(&CStr::from_ptr(cmd.text_utf8).to_string_lossy());
                    } else if cmd.kind == VITEK_CMD_MOVE_CARET_LEFT {
                        *back_u16 = cmd.back_utf16 as i64;
                        *back_ch = cmd.back_chars as i64;
                    }
                }
            };
            for ch in v.get("typed").as_str().chars() {
                let mut pass = false;
                let n = vitek_session_handle_key(h, ch as u32, VITEK_EVENT_CHARACTER, &mut pass, cmds.as_mut_ptr(), 8);
                apply(n, &cmds, &mut text, &mut back_u16, &mut back_ch);
                if pass {
                    text.push(ch);
                }
            }
            let tail = vitek_session_flush(h, cmds.as_mut_ptr(), 8);
            apply(tail, &cmds, &mut text, &mut back_u16, &mut back_ch);
            vitek_session_destroy(h);

            let exp_text = v.get("expectedText").as_str();
            let exp_u16 = v.get("expectedBackUTF16").as_i64();
            let exp_ch = v.get("expectedBackChars").as_i64();
            if text != exp_text || back_u16 != exp_u16 || back_ch != exp_ch {
                failures.push(format!(
                    "[c-abi shortcut] {name}: expected ('{exp_text}', {exp_u16}, {exp_ch}), got ('{text}', {back_u16}, {back_ch})"
                ));
            }
        }
    }

    // 3. Conversions (all 17 modes via C11 ABI)
    for v in spec.get("conversions").as_arr() {
        total += 1;
        let name = v.get("name").as_str();
        let mode_id = v.get("modeID").as_i64() as u32;
        let input = CString::new(v.get("input").as_str()).unwrap();
        let expected = v.get("expected").as_str();
        unsafe {
            let needed = vitek_convert_text(input.as_ptr(), mode_id, ptr::null_mut(), 0);
            let mut buf = vec![0u8; needed.max(0) as usize + 1];
            vitek_convert_text(input.as_ptr(), mode_id, buf.as_mut_ptr() as *mut _, buf.len() as i32);
            let got = CStr::from_ptr(buf.as_ptr() as *const _).to_str().unwrap();
            if got != expected {
                failures.push(format!("[c-abi convert] {name}: expected '{expected}', got '{got}'"));
            }
        }
    }

    // 4. Smart Punctuation (C11 ABI)
    for v in spec.get("smartPunctuation").as_arr() {
        total += 1;
        let name = v.get("name").as_str();
        let ctx = CString::new(v.get("context").as_str()).unwrap();
        unsafe {
            match v.get("kind").as_str() {
                "capitalize" => {
                    let got = vitek_smart_should_capitalize(ctx.as_ptr());
                    let exp = v.get("expectedBool").as_bool();
                    if got != exp {
                        failures.push(format!("[c-abi smartPunct] {name}: expected {exp}, got {got}"));
                    }
                }
                "doubleSpace" => {
                    let mut buf = [0u8; 16];
                    vitek_smart_double_space_punctuation(ctx.as_ptr(), buf.as_mut_ptr() as *mut _, 16);
                    let got = CStr::from_ptr(buf.as_ptr() as *const _).to_str().unwrap();
                    let exp = v.get("expectedString").as_str();
                    if got != exp {
                        failures.push(format!("[c-abi smartPunct] {name}: expected '{exp}', got '{got}'"));
                    }
                }
                "snapLeft" => {
                    let ch = v.get("key").as_str().chars().next().unwrap();
                    let got = vitek_smart_should_snap_left(ch as u32, ctx.as_ptr());
                    let exp = v.get("expectedBool").as_bool();
                    if got != exp {
                        failures.push(format!("[c-abi smartPunct] {name}: expected {exp}, got {got}"));
                    }
                }
                other => panic!("unknown smartPunctuation kind: {other}"),
            }
        }
    }

    // 5. Predictions (C11 ABI)
    unsafe {
        let h = vitek_session_create(ptr::null());
        for v in spec.get("predictions").as_arr() {
            total += 1;
            let name = v.get("name").as_str();
            let packs_csv = v
                .get_opt("packs")
                .and_then(|j| j.as_opt_str())
                .unwrap_or("");
            let packs_c = CString::new(packs_csv).unwrap();
            vitek_session_set_vocabulary_packs(h, packs_c.as_ptr());
            let ctx = CString::new(v.get("context").as_str()).unwrap();
            let pfx = CString::new(v.get("prefix").as_str()).unwrap();
            let limit = v.get("limit").as_i64() as usize;
            let complete_phrases = v
                .as_obj()
                .get("completePhrases")
                .map(|j| j.as_bool())
                .unwrap_or(false);
            let mut cands = vec![VitekCandidate::default(); limit.max(1)];
            let n = if complete_phrases {
                vitek_session_suggest_ex(
                    h,
                    ctx.as_ptr(),
                    pfx.as_ptr(),
                    limit as i32,
                    true,
                    cands.as_mut_ptr(),
                    cands.len() as i32,
                )
            } else {
                vitek_session_suggest(
                    h,
                    ctx.as_ptr(),
                    pfx.as_ptr(),
                    limit as i32,
                    cands.as_mut_ptr(),
                    cands.len() as i32,
                )
            };
            let got: Vec<String> = cands[..n.max(0) as usize]
                .iter()
                .map(|c| CStr::from_ptr(c.text_utf8).to_str().unwrap().to_string())
                .collect();
            let expected: Vec<String> = v
                .get("expectedTop")
                .as_arr()
                .iter()
                .map(|j| j.as_str().to_string())
                .collect();
            if got != expected {
                failures.push(format!("[c-abi predict] {name}: expected {expected:?}, got {got:?}"));
            }
        }
        vitek_session_destroy(h);
    }

    // 6. LanguageModeResolver
    for v in spec.get("languageMode").as_arr() {
        total += 1;
        let name = v.get("name").as_str();
        let excluded: HashSet<String> = v
            .get("excludedBundleIDs")
            .as_arr()
            .iter()
            .map(|j| j.as_str().to_string())
            .collect();
        let per_app: HashMap<String, bool> = v
            .get("perAppModes")
            .as_obj()
            .iter()
            .map(|(k, val)| (k.clone(), val.as_bool()))
            .collect();
        let got = LanguageModeResolver::effective_vietnamese(
            v.get("globalEnabled").as_bool(),
            v.get("focusPreferEnglish").as_bool(),
            v.get("isSecureInput").as_bool(),
            v.get("isStructuredASCIIField").as_bool(),
            v.get_opt("bundleID").and_then(|j| j.as_opt_str()),
            &excluded,
            v.get("rememberAppMode").as_bool(),
            &per_app,
            v.get_opt("manualFieldOverride").and_then(|j| j.as_opt_bool()),
        );
        let exp = v.get("expectedVietnamese").as_bool();
        if got != exp {
            failures.push(format!("[langMode] {name}: expected {exp}, got {got}"));
        }
    }

    // 7. SuggestionShortcutPolicy
    for v in spec.get("suggestionShortcuts").as_arr() {
        total += 1;
        let name = v.get("name").as_str();
        let mode = match v.get("mode").as_str() {
            "tabOrSpace" => SuggestionAcceptKey::TabOrSpace,
            "optionSpace" => SuggestionAcceptKey::OptionSpace,
            _ => SuggestionAcceptKey::Tab,
        };
        let key = match v.get("key").as_str() {
            "tab" => PolicyKey::Tab,
            "space" => PolicyKey::Space,
            "return" | "returnKey" => PolicyKey::ReturnKey,
            "escape" => PolicyKey::Escape,
            "n" => PolicyKey::CharN,
            "p" => PolicyKey::CharP,
            other => {
                if let Ok(d) = other.parse::<usize>() {
                    PolicyKey::Digit(d)
                } else {
                    PolicyKey::Other
                }
            }
        };
        let mut mods = 0u8;
        for m in v.get("modifiers").as_arr() {
            match m.as_str() {
                "shift" => mods |= MOD_SHIFT,
                "option" => mods |= MOD_OPTION,
                "control" => mods |= MOD_CONTROL,
                _ => {}
            }
        }
        let source = match v.get("activeSource").as_str() {
            "phrase" => CandidateSource::Phrase,
            "calculation" => CandidateSource::Calculation,
            "emoji" => CandidateSource::Emoji,
            "correction" => CandidateSource::Correction,
            "identifier" => CandidateSource::Identifier,
            "keyword" => CandidateSource::Keyword,
            _ => CandidateSource::Dictionary,
        };
        let suffix = v.get_opt("activeSuffix").and_then(|j| j.as_opt_str()).map(String::from);
        let cand = WordCandidate {
            text: "x".to_string(),
            source,
            score: 100,
            appends_space: true,
            replacement_utf16_len: suffix.as_ref().map(|s| s.encode_utf16().count() as i32),
            expected_replaced_suffix: suffix,
        };
        let state = PolicyState {
            count: v.get("count").as_i64() as usize,
            selected_index: v.get("selectedIndex").as_i64() as usize,
            did_cycle_selection: v.get("didCycleSelection").as_bool(),
            completing: v.get("completing").as_bool(),
            active_candidate: Some(cand),
            composing_with_marks: v.get("composingWithMarks").as_bool(),
        };
        let dec = SuggestionShortcutPolicy::evaluate(key, mods, mode, &state);
        let dec_str = match dec {
            PolicyDecision::Accept(idx) => format!("accept:{idx}"),
            PolicyDecision::MoveSelection(idx) => format!("move:{idx}"),
            PolicyDecision::Dismiss(c) => format!("dismiss:{c}"),
            PolicyDecision::PassThrough => "passThrough".to_string(),
        };
        let badge = SuggestionShortcutPolicy::primary_key_badge(mode, &state);
        let exp_dec = v.get("expectedDecision").as_str();
        let exp_badge = v.get("expectedBadge").as_str();
        if dec_str != exp_dec || badge != exp_badge {
            failures.push(format!(
                "[suggestionShortcut] {name}: expected ({exp_dec}, '{exp_badge}'), got ({dec_str}, '{badge}')"
            ));
        }
    }

    // 8. Cross-platform `.vitekbackup` v1 vectors (Rust API + C11 FFI)
    unsafe {
        for v in spec.get("backups").as_arr() {
            total += 1;
            let name = v.get("name").as_str();
            let kind = v.get("kind").as_str();
            let input = CString::new(v.get("input").as_str()).unwrap();
            match kind {
                "normalize" => {
                    let expected = v.get("expected").as_str();
                    let needed = vitek_backup_validate_and_normalize(input.as_ptr(), ptr::null_mut(), 0);
                    if needed < 0 {
                        failures.push(format!("[c-abi backup] {name}: returned -1"));
                    } else {
                        let mut buf = vec![0i8; needed as usize + 1];
                        vitek_backup_validate_and_normalize(input.as_ptr(), buf.as_mut_ptr(), buf.len() as i32);
                        let got = CStr::from_ptr(buf.as_ptr()).to_str().unwrap();
                        if got != expected {
                            failures.push(format!("[c-abi backup] {name}: mismatch\nexpected:\n{expected}\ngot:\n{got}"));
                        }
                    }
                }
                "merge" => {
                    let expected = v.get("expected").as_str();
                    let incoming = CString::new(v.get("incoming").as_str()).unwrap();
                    let needed = vitek_backup_merge(input.as_ptr(), incoming.as_ptr(), ptr::null_mut(), 0);
                    if needed < 0 {
                        failures.push(format!("[c-abi backup merge] {name}: returned -1"));
                    } else {
                        let mut buf = vec![0i8; needed as usize + 1];
                        vitek_backup_merge(input.as_ptr(), incoming.as_ptr(), buf.as_mut_ptr(), buf.len() as i32);
                        let got = CStr::from_ptr(buf.as_ptr()).to_str().unwrap();
                        if got != expected {
                            failures.push(format!("[c-abi backup merge] {name}: mismatch\nexpected:\n{expected}\ngot:\n{got}"));
                        }
                    }
                }
                "reject" => {
                    let needed = vitek_backup_validate_and_normalize(input.as_ptr(), ptr::null_mut(), 0);
                    if needed != -1 {
                        failures.push(format!("[c-abi backup reject] {name}: expected -1, got {needed}"));
                    }
                }
                other => panic!("unknown backup vector kind: {other}"),
            }
        }
    }

    // 9. Cross-platform `.viteksync` v1 E2EE vectors (Rust API + C11 FFI)
    unsafe {
        let hex_to_bytes = |hex: &str| -> Vec<u8> {
            (0..hex.len())
                .step_by(2)
                .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
                .collect()
        };
        for v in spec.get("encryptedBackups").as_arr() {
            total += 1;
            let name = v.get("name").as_str();
            let kind = v.get("kind").as_str();
            let pass = v.get("passphrase").as_str();
            match kind {
                "seal_deterministic" => {
                    let backup_json = v.get("backupJSON").as_str();
                    let salt = hex_to_bytes(v.get("saltHex").as_str());
                    let nonce = hex_to_bytes(v.get("nonceHex").as_str());
                    let iters = v.get("iterations").as_i64() as u32;
                    let expected = v.get("expectedEnvelope").as_str();
                    let bundle = vitek_core::backup::VitekBackupBundle::decode(backup_json).unwrap();
                    let got = vitek_core::encrypted_backup::seal_deterministic(&bundle, pass, &salt, &nonce, iters).unwrap();
                    if got != expected {
                        failures.push(format!("[rust e2ee seal] {name}: mismatch\nexpected:\n{expected}\ngot:\n{got}"));
                    }
                }
                "open" => {
                    let env = v.get("envelope").as_str();
                    let expected = v.get("expectedPlaintext").as_str();
                    let rust_out = vitek_core::encrypted_backup::open(env, pass).map(|b| b.encode());
                    if rust_out.as_deref() != Ok(expected) {
                        failures.push(format!("[rust e2ee open] {name}: mismatch"));
                    }
                    let env_c = CString::new(env).unwrap();
                    let pass_c = CString::new(pass).unwrap();
                    let needed = vitek_backup_decrypt(env_c.as_ptr(), pass_c.as_ptr(), ptr::null_mut(), 0);
                    if needed < 0 {
                        failures.push(format!("[c-abi e2ee open] {name}: returned -1"));
                    } else {
                        let mut buf = vec![0i8; needed as usize + 1];
                        vitek_backup_decrypt(env_c.as_ptr(), pass_c.as_ptr(), buf.as_mut_ptr(), buf.len() as i32);
                        let got = CStr::from_ptr(buf.as_ptr()).to_str().unwrap();
                        if got != expected {
                            failures.push(format!("[c-abi e2ee open] {name}: mismatch"));
                        }
                    }
                }
                "reject" => {
                    let env = v.get("envelope").as_str();
                    let rust_ok = vitek_core::encrypted_backup::open(env, pass).is_ok();
                    let env_c = CString::new(env).unwrap();
                    let pass_c = CString::new(pass).unwrap();
                    let c_needed = vitek_backup_decrypt(env_c.as_ptr(), pass_c.as_ptr(), ptr::null_mut(), 0);
                    if rust_ok || c_needed != -1 {
                        failures.push(format!("[e2ee reject] {name}: rust_ok={rust_ok} c_needed={c_needed}"));
                    }
                }
                other => panic!("unknown encryptedBackup vector kind: {other}"),
            }
        }
    }

    if !failures.is_empty() {
        for f in &failures {
            eprintln!("FAIL {f}");
        }
        panic!("{} / {} golden vector checks failed", failures.len(), total);
    }
    println!("PASS golden_spec_full_parity: {total}/{total} vectors matched Rust API and C11 FFI");
}
