//! Pure-Rust C11 ABI bridge exporting the exact `vitek_*` symbols declared in
//! `Sources/CVitekCoreHeaders/include/vitek_core.h` (`VITEK_CORE_ABI_VERSION = 1`).

use std::collections::HashSet;
use std::ffi::{c_char, CStr};
use std::ptr;

use crate::backup::VitekBackupBundle;
use crate::encrypted_backup;
use crate::engine::{ContextLanguageHint, VitekEngine};
use crate::options::{EngineOptions, InputMethod, ToneStyle};
use crate::prediction::{self, WordCandidate};
use crate::session::{HostCommand, HostEvent, InputSession};
use crate::shortcuts::Shortcuts;
use crate::smart_punctuation;
use crate::text_converter::{self, LegacyEncoding};
use crate::vietnamese_numbers;

include!(concat!(env!("OUT_DIR"), "/version.rs"));

pub const VITEK_CORE_ABI_VERSION: u32 = 1;

pub const VITEK_INPUT_TELEX: u32 = 0;
pub const VITEK_INPUT_VNI: u32 = 1;

pub const VITEK_TONE_MODERN: u32 = 0;
pub const VITEK_TONE_TRADITIONAL: u32 = 1;

pub const VITEK_EVENT_CHARACTER: u32 = 0;
pub const VITEK_EVENT_BACKSPACE: u32 = 1;
pub const VITEK_EVENT_BOUNDARY: u32 = 2;

pub const VITEK_CMD_NONE: u32 = 0;
pub const VITEK_CMD_MARK: u32 = 1;
pub const VITEK_CMD_INSERT: u32 = 2;
pub const VITEK_CMD_MOVE_CARET_LEFT: u32 = 3;

pub const VITEK_LANG_HINT_AUTOMATIC: u32 = 0;
pub const VITEK_LANG_HINT_VIETNAMESE: u32 = 1;
pub const VITEK_LANG_HINT_ENGLISH: u32 = 2;

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct VitekOptions {
    pub struct_size: u32,
    pub input_method: u32,
    pub tone_style: u32,
    pub automatically_detects_method: u8,
    pub spell_check: u8,
    pub restore_invalid_words: u8,
    pub standalone_w: u8,
    pub bracket_vowels: u8,
    pub quick_start_consonants: u8,
    pub quick_end_consonants: u8,
    pub keep_english_words: u8,
    pub quick_telex_w: u8,
    pub smart_typo_recovery: u8,
    pub shortcuts_in_english_mode: u8,
    pub auto_normalize_teencode: u8,
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct VitekCommand {
    pub kind: u32,
    pub text_utf8: *const c_char,
    pub text_len: u32,
    pub back_utf16: u32,
    pub back_chars: u32,
}

impl Default for VitekCommand {
    fn default() -> Self {
        Self {
            kind: VITEK_CMD_NONE,
            text_utf8: ptr::null(),
            text_len: 0,
            back_utf16: 0,
            back_chars: 0,
        }
    }
}

#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct VitekCandidate {
    pub text_utf8: *const c_char,
    pub text_len: u32,
    pub expected_suffix_utf8: *const c_char,
    pub expected_suffix_len: u32,
    pub source: u32,
    pub score: i32,
    pub replacement_utf16_len: i32,
    pub appends_space: u8,
}

impl Default for VitekCandidate {
    fn default() -> Self {
        Self {
            text_utf8: ptr::null(),
            text_len: 0,
            expected_suffix_utf8: ptr::null(),
            expected_suffix_len: 0,
            source: 0,
            score: 0,
            replacement_utf16_len: -1,
            appends_space: 0,
        }
    }
}

pub struct VitekSessionHandle {
    session: InputSession,
    arena: Vec<u8>,
    explicit_custom_english_words: HashSet<String>,
    enabled_packs_mask: u8,
}

impl VitekSessionHandle {
    fn sync_effective_english_words(&mut self) {
        let mut effective = self.explicit_custom_english_words.clone();
        for term in prediction::protected_english_terms_for_mask(self.enabled_packs_mask) {
            effective.insert(term.to_string());
        }
        let mut opts = self.session.engine.options().clone();
        opts.custom_english_words = effective;
        self.session.engine.set_options(opts);
    }
    /// Appends a NUL-terminated UTF-8 string into `self.arena` assuming sufficient reserved capacity.
    /// Callers MUST reserve the exact total required bytes before taking any pointers.
    #[inline]
    fn arena_push(&mut self, s: &str) -> (*const c_char, u32) {
        let start = self.arena.len();
        self.arena.extend_from_slice(s.as_bytes());
        self.arena.push(0);
        // SAFETY: `self.arena` was pre-reserved for the entire write batch before any pointers were taken.
        let ptr = unsafe { self.arena.as_ptr().add(start) as *const c_char };
        (ptr, s.len() as u32)
    }

    unsafe fn write_commands(
        &mut self,
        commands: &[HostCommand],
        out_cmds: *mut VitekCommand,
        cmd_cap: i32,
    ) -> i32 {
        let total = commands.len();
        if out_cmds.is_null() || cmd_cap <= 0 || total == 0 {
            return total as i32;
        }
        let count = total.min(cmd_cap as usize);
        let mut required = 0usize;
        for cmd in &commands[..count] {
            match cmd {
                HostCommand::Mark(s) | HostCommand::Insert(s) => required += s.len() + 1,
                HostCommand::MoveCaretLeft { .. } => {}
            }
        }
        self.arena.clear();
        self.arena.reserve(required);

        for (i, cmd) in commands[..count].iter().enumerate() {
            let out = match cmd {
                HostCommand::Mark(s) => {
                    let (p, len) = self.arena_push(s);
                    VitekCommand {
                        kind: VITEK_CMD_MARK,
                        text_utf8: p,
                        text_len: len,
                        back_utf16: 0,
                        back_chars: 0,
                    }
                }
                HostCommand::Insert(s) => {
                    let (p, len) = self.arena_push(s);
                    VitekCommand {
                        kind: VITEK_CMD_INSERT,
                        text_utf8: p,
                        text_len: len,
                        back_utf16: 0,
                        back_chars: 0,
                    }
                }
                HostCommand::MoveCaretLeft { utf16, characters } => VitekCommand {
                    kind: VITEK_CMD_MOVE_CARET_LEFT,
                    text_utf8: ptr::null(),
                    text_len: 0,
                    back_utf16: *utf16 as u32,
                    back_chars: *characters as u32,
                },
            };
            ptr::write(out_cmds.add(i), out);
        }
        total as i32
    }

    unsafe fn write_candidates(
        &mut self,
        candidates: &[WordCandidate],
        out_cands: *mut VitekCandidate,
        cand_cap: i32,
    ) -> i32 {
        let total = candidates.len();
        if out_cands.is_null() || cand_cap <= 0 || total == 0 {
            return total as i32;
        }
        let count = total.min(cand_cap as usize);
        let mut required = 0usize;
        for cand in &candidates[..count] {
            required += cand.text.len() + 1;
            if let Some(ref suf) = cand.expected_replaced_suffix {
                required += suf.len() + 1;
            }
        }
        self.arena.clear();
        self.arena.reserve(required);

        for (i, cand) in candidates[..count].iter().enumerate() {
            let (text_ptr, text_len) = self.arena_push(&cand.text);
            let (suf_ptr, suf_len) = match cand.expected_replaced_suffix {
                Some(ref suf) => self.arena_push(suf),
                None => (ptr::null(), 0),
            };
            let out = VitekCandidate {
                text_utf8: text_ptr,
                text_len,
                expected_suffix_utf8: suf_ptr,
                expected_suffix_len: suf_len,
                source: cand.source as u32,
                score: cand.score,
                replacement_utf16_len: cand.replacement_utf16_len.unwrap_or(-1),
                appends_space: u8::from(cand.appends_space),
            };
            ptr::write(out_cands.add(i), out);
        }
        total as i32
    }
}

unsafe fn decode_options(raw: *const VitekOptions) -> (EngineOptions, bool, bool) {
    if raw.is_null() {
        return (EngineOptions::default(), false, false);
    }
    let opts = &*raw;
    let engine_opts = EngineOptions {
        input_method: if opts.input_method == VITEK_INPUT_VNI {
            InputMethod::Vni
        } else {
            InputMethod::Telex
        },
        tone_style: if opts.tone_style == VITEK_TONE_TRADITIONAL {
            ToneStyle::Traditional
        } else {
            ToneStyle::Modern
        },
        automatically_detects_method: opts.automatically_detects_method != 0,
        spell_check: opts.spell_check != 0,
        restore_invalid_words: opts.restore_invalid_words != 0,
        standalone_w: opts.standalone_w != 0,
        bracket_vowels: opts.bracket_vowels != 0,
        quick_start_consonants: opts.quick_start_consonants != 0,
        quick_end_consonants: opts.quick_end_consonants != 0,
        keep_english_words: opts.keep_english_words != 0,
        quick_telex_w: opts.quick_telex_w != 0,
        smart_typo_recovery: opts.smart_typo_recovery != 0,
        custom_english_words: HashSet::new(),
    };
    (
        engine_opts,
        opts.shortcuts_in_english_mode != 0,
        opts.auto_normalize_teencode != 0,
    )
}

unsafe fn cstr_to_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    CStr::from_ptr(ptr).to_str().ok()
}

unsafe fn write_utf8_buf(text: &str, out_buf: *mut c_char, buf_cap: i32) -> i32 {
    let bytes = text.as_bytes();
    let total = bytes.len();
    if out_buf.is_null() || buf_cap <= 0 {
        return total as i32;
    }
    let max_write = (buf_cap as usize).saturating_sub(1);
    let mut written = total.min(max_write);
    // Avoid splitting a multi-byte UTF-8 sequence at buffer boundary.
    while written > 0 && !text.is_char_boundary(written) {
        written -= 1;
    }
    if written > 0 {
        ptr::copy_nonoverlapping(bytes.as_ptr(), out_buf as *mut u8, written);
    }
    *out_buf.add(written) = 0;
    total as i32
}

// MARK: - Version & Options

#[no_mangle]
pub extern "C" fn vitek_core_abi_version() -> u32 {
    VITEK_CORE_ABI_VERSION
}

#[no_mangle]
pub extern "C" fn vitek_core_version() -> *const c_char {
    CORE_VERSION_CSTR.as_ptr() as *const c_char
}

#[no_mangle]
pub extern "C" fn vitek_options_default() -> VitekOptions {
    let d = EngineOptions::default();
    VitekOptions {
        struct_size: std::mem::size_of::<VitekOptions>() as u32,
        input_method: if d.input_method == InputMethod::Vni {
            VITEK_INPUT_VNI
        } else {
            VITEK_INPUT_TELEX
        },
        tone_style: if d.tone_style == ToneStyle::Traditional {
            VITEK_TONE_TRADITIONAL
        } else {
            VITEK_TONE_MODERN
        },
        automatically_detects_method: u8::from(d.automatically_detects_method),
        spell_check: u8::from(d.spell_check),
        restore_invalid_words: u8::from(d.restore_invalid_words),
        standalone_w: u8::from(d.standalone_w),
        bracket_vowels: u8::from(d.bracket_vowels),
        quick_start_consonants: u8::from(d.quick_start_consonants),
        quick_end_consonants: u8::from(d.quick_end_consonants),
        keep_english_words: u8::from(d.keep_english_words),
        quick_telex_w: u8::from(d.quick_telex_w),
        smart_typo_recovery: u8::from(d.smart_typo_recovery),
        shortcuts_in_english_mode: 0,
        auto_normalize_teencode: 0,
    }
}

// MARK: - Session Lifecycle

#[no_mangle]
pub unsafe extern "C" fn vitek_session_create(
    options: *const VitekOptions,
) -> *mut VitekSessionHandle {
    let (engine_opts, shortcuts_in_en, teencode) = decode_options(options);
    let mut session = InputSession::new(VitekEngine::new(engine_opts));
    session.shortcuts_in_english_mode = shortcuts_in_en;
    session.auto_normalize_teencode = teencode;
    let boxed = Box::new(VitekSessionHandle {
        session,
        arena: Vec::with_capacity(256),
        explicit_custom_english_words: HashSet::new(),
        enabled_packs_mask: 0,
    });
    Box::into_raw(boxed)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_destroy(handle: *mut VitekSessionHandle) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_set_options(
    handle: *mut VitekSessionHandle,
    options: *const VitekOptions,
) {
    if handle.is_null() || options.is_null() {
        return;
    }
    let inst = &mut *handle;
    let (engine_opts, shortcuts_in_en, teencode) = decode_options(options);
    inst.session.engine.set_options(engine_opts);
    inst.sync_effective_english_words();
    inst.session.shortcuts_in_english_mode = shortcuts_in_en;
    inst.session.auto_normalize_teencode = teencode;
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_set_context_hint(
    handle: *mut VitekSessionHandle,
    hint: u32,
) {
    if handle.is_null() {
        return;
    }
    let inst = &mut *handle;
    inst.session.engine.context_hint = match hint {
        VITEK_LANG_HINT_VIETNAMESE => ContextLanguageHint::Vietnamese,
        VITEK_LANG_HINT_ENGLISH => ContextLanguageHint::English,
        _ => ContextLanguageHint::Automatic,
    };
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_set_vietnamese(
    handle: *mut VitekSessionHandle,
    enabled: bool,
    out_cmds: *mut VitekCommand,
    cmd_cap: i32,
) -> i32 {
    if handle.is_null() {
        return 0;
    }
    let inst = &mut *handle;
    let cmds = inst.session.set_vietnamese(enabled);
    inst.write_commands(&cmds, out_cmds, cmd_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_is_vietnamese(handle: *const VitekSessionHandle) -> bool {
    if handle.is_null() {
        return false;
    }
    (*handle).session.is_vietnamese()
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_is_composing(handle: *const VitekSessionHandle) -> bool {
    if handle.is_null() {
        return false;
    }
    (*handle).session.engine.is_composing()
}

// MARK: - Dictionaries & Shortcuts

#[no_mangle]
pub unsafe extern "C" fn vitek_session_set_shortcuts(
    handle: *mut VitekSessionHandle,
    abbrs: *const *const c_char,
    exps: *const *const c_char,
    count: i32,
) -> i32 {
    if handle.is_null() {
        return 0;
    }
    let inst = &mut *handle;
    if abbrs.is_null() || exps.is_null() || count <= 0 {
        inst.session.shortcuts = Shortcuts::new();
        return 0;
    }
    let mut entries = Vec::with_capacity(count as usize);
    for i in 0..(count as usize) {
        let Some(a) = cstr_to_str(*abbrs.add(i)) else {
            continue;
        };
        let Some(e) = cstr_to_str(*exps.add(i)) else {
            continue;
        };
        if !a.is_empty() && !e.is_empty() {
            entries.push((a.to_string(), e.to_string()));
        }
    }
    inst.session.shortcuts = Shortcuts::from_entries(entries);
    inst.session.shortcuts.len() as i32
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_set_custom_english_words(
    handle: *mut VitekSessionHandle,
    words: *const *const c_char,
    count: i32,
) -> i32 {
    if handle.is_null() {
        return 0;
    }
    let inst = &mut *handle;
    if words.is_null() || count <= 0 {
        inst.explicit_custom_english_words.clear();
        inst.sync_effective_english_words();
        return 0;
    }
    let mut set = HashSet::with_capacity(count as usize);
    for i in 0..(count as usize) {
        if let Some(w) = cstr_to_str(*words.add(i)) {
            let lower = text_converter::lowercase_vietnamese(w);
            if !lower.is_empty() {
                set.insert(lower);
            }
        }
    }
    let len = set.len() as i32;
    inst.explicit_custom_english_words = set;
    inst.sync_effective_english_words();
    len
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_set_vocabulary_packs(
    handle: *mut VitekSessionHandle,
    pack_ids_csv: *const c_char,
) -> u32 {
    if handle.is_null() {
        return 0;
    }
    let inst = &mut *handle;
    let csv = cstr_to_str(pack_ids_csv).unwrap_or("");
    inst.enabled_packs_mask = prediction::parse_pack_mask_csv(csv);
    inst.sync_effective_english_words();
    inst.enabled_packs_mask as u32
}

// MARK: - Keystroke & Editing Protocol

#[no_mangle]
pub unsafe extern "C" fn vitek_session_handle_key(
    handle: *mut VitekSessionHandle,
    unicode_scalar: u32,
    event_kind: u32,
    out_pass_through: *mut bool,
    out_cmds: *mut VitekCommand,
    cmd_cap: i32,
) -> i32 {
    if handle.is_null() {
        if !out_pass_through.is_null() {
            *out_pass_through = true;
        }
        return 0;
    }
    let event = match event_kind {
        VITEK_EVENT_BACKSPACE => HostEvent::Backspace,
        VITEK_EVENT_BOUNDARY => HostEvent::Boundary,
        _ => match char::from_u32(unicode_scalar) {
            Some(ch) => HostEvent::Character(ch),
            None => {
                if !out_pass_through.is_null() {
                    *out_pass_through = true;
                }
                return 0;
            }
        },
    };
    let inst = &mut *handle;
    let out = inst.session.handle(event);
    if !out_pass_through.is_null() {
        *out_pass_through = out.pass_through;
    }
    inst.write_commands(&out.commands, out_cmds, cmd_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_restore_raw_keys(
    handle: *mut VitekSessionHandle,
    out_cmds: *mut VitekCommand,
    cmd_cap: i32,
) -> i32 {
    if handle.is_null() {
        return 0;
    }
    let inst = &mut *handle;
    let cmds = inst.session.restore_raw_keys();
    inst.write_commands(&cmds, out_cmds, cmd_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_flush(
    handle: *mut VitekSessionHandle,
    out_cmds: *mut VitekCommand,
    cmd_cap: i32,
) -> i32 {
    if handle.is_null() {
        return 0;
    }
    let inst = &mut *handle;
    let cmds = inst.session.flush();
    inst.write_commands(&cmds, out_cmds, cmd_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_discard(handle: *mut VitekSessionHandle) {
    if !handle.is_null() {
        (*handle).session.discard();
    }
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_resume(
    handle: *mut VitekSessionHandle,
    word_utf8: *const c_char,
) -> bool {
    if handle.is_null() {
        return false;
    }
    let Some(word) = cstr_to_str(word_utf8) else {
        return false;
    };
    (*handle).session.resume(word)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_composition(
    handle: *const VitekSessionHandle,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    if handle.is_null() {
        return 0;
    }
    let comp = (*handle).session.engine.composition();
    write_utf8_buf(&comp, out_buf, buf_cap)
}

// MARK: - Suggestions & Utilities

#[no_mangle]
pub unsafe extern "C" fn vitek_session_suggest(
    handle: *mut VitekSessionHandle,
    context_utf8: *const c_char,
    prefix_utf8: *const c_char,
    limit: i32,
    out_candidates: *mut VitekCandidate,
    cand_cap: i32,
) -> i32 {
    vitek_session_suggest_ex(handle, context_utf8, prefix_utf8, limit, false, out_candidates, cand_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_session_suggest_ex(
    handle: *mut VitekSessionHandle,
    context_utf8: *const c_char,
    prefix_utf8: *const c_char,
    limit: i32,
    complete_phrases: bool,
    out_candidates: *mut VitekCandidate,
    cand_cap: i32,
) -> i32 {
    if handle.is_null() || limit <= 0 {
        return 0;
    }
    let Some(context) = cstr_to_str(context_utf8) else {
        return 0;
    };
    let prefix = cstr_to_str(prefix_utf8).unwrap_or("");
    let inst = &mut *handle;
    let raw_prefix = if inst.session.engine.is_composing() {
        Some(inst.session.engine.raw_keys())
    } else {
        None
    };
    let cands = prediction::suggest_with_packs(
        context,
        prefix,
        Some(&inst.session.shortcuts),
        raw_prefix.as_deref(),
        limit as usize,
        complete_phrases,
        inst.enabled_packs_mask,
    );
    inst.write_candidates(&cands, out_candidates, cand_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_convert_text(
    text_utf8: *const c_char,
    mode: u32,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let Some(text) = cstr_to_str(text_utf8) else {
        return -1;
    };
    let Some(encoding) = LegacyEncoding::from_u32(mode) else {
        return -1;
    };
    let converted = text_converter::convert(text, encoding);
    write_utf8_buf(&converted, out_buf, buf_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_smart_should_capitalize(before_utf8: *const c_char) -> bool {
    match cstr_to_str(before_utf8) {
        Some(s) => smart_punctuation::should_capitalize_next(s),
        None => true,
    }
}

#[no_mangle]
pub unsafe extern "C" fn vitek_smart_double_space_punctuation(
    clause_utf8: *const c_char,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let clause = cstr_to_str(clause_utf8).unwrap_or("");
    let punct = smart_punctuation::double_space_punctuation(clause);
    write_utf8_buf(punct, out_buf, buf_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_smart_should_snap_left(
    unicode_scalar: u32,
    before_utf8: *const c_char,
) -> bool {
    let Some(before) = cstr_to_str(before_utf8) else {
        return false;
    };
    let Some(ch) = char::from_u32(unicode_scalar) else {
        return false;
    };
    smart_punctuation::should_snap_punctuation_left(ch, before)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_inline_calculate(
    expr_utf8: *const c_char,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let Some(expr) = cstr_to_str(expr_utf8) else {
        return -1;
    };
    let Some(result) = vietnamese_numbers::inline_calculate(expr) else {
        return -1;
    };
    write_utf8_buf(&result, out_buf, buf_cap)
}

// MARK: - Cross-Platform `.vitekbackup` v1

#[no_mangle]
pub unsafe extern "C" fn vitek_backup_validate_and_normalize(
    json_utf8: *const c_char,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let Some(json) = cstr_to_str(json_utf8) else {
        return -1;
    };
    let Ok(bundle) = VitekBackupBundle::decode(json) else {
        return -1;
    };
    write_utf8_buf(&bundle.encode(), out_buf, buf_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_backup_merge(
    local_json_utf8: *const c_char,
    incoming_json_utf8: *const c_char,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let (Some(local_str), Some(incoming_str)) =
        (cstr_to_str(local_json_utf8), cstr_to_str(incoming_json_utf8))
    else {
        return -1;
    };
    let (Ok(local), Ok(incoming)) = (
        VitekBackupBundle::decode(local_str),
        VitekBackupBundle::decode(incoming_str),
    ) else {
        return -1;
    };
    let merged = VitekBackupBundle::merge(&local, &incoming);
    write_utf8_buf(&merged.encode(), out_buf, buf_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_backup_encrypt(
    backup_json_utf8: *const c_char,
    passphrase_utf8: *const c_char,
    iterations: u32,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let (Some(backup_str), Some(pass_str)) =
        (cstr_to_str(backup_json_utf8), cstr_to_str(passphrase_utf8))
    else {
        return -1;
    };
    let iter = if iterations == 0 {
        encrypted_backup::DEFAULT_ITERATIONS
    } else {
        iterations
    };
    let Ok(bundle) = VitekBackupBundle::decode(backup_str) else {
        return -1;
    };
    let Ok(envelope) = encrypted_backup::seal(&bundle, pass_str, iter) else {
        return -1;
    };
    write_utf8_buf(&envelope, out_buf, buf_cap)
}

#[no_mangle]
pub unsafe extern "C" fn vitek_backup_decrypt(
    envelope_json_utf8: *const c_char,
    passphrase_utf8: *const c_char,
    out_buf: *mut c_char,
    buf_cap: i32,
) -> i32 {
    let (Some(env_str), Some(pass_str)) =
        (cstr_to_str(envelope_json_utf8), cstr_to_str(passphrase_utf8))
    else {
        return -1;
    };
    let Ok(bundle) = encrypted_backup::open(env_str, pass_str) else {
        return -1;
    };
    write_utf8_buf(&bundle.encode(), out_buf, buf_cap)
}
