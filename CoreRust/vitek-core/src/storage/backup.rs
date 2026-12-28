//! Pure-Rust, zero-dependency `.vitekbackup` v1 serializer, strict RFC 8259 parser,
//! secret/OTP filter, and deterministic merger mirroring
//! `Sources/VitekSession/Storage/VitekBackup.swift` byte-for-byte.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::text_converter;

pub const CURRENT_FORMAT_VERSION: i32 = 1;
pub const MAX_BUNDLE_UTF8_BYTES: usize = 2 * 1024 * 1024;
pub const MAX_PINNED: usize = 25;
pub const MAX_ITEM_UTF8_BYTES: usize = 8192;
pub const MAX_CLOUD_ITEM_UTF8_BYTES: usize = 2048;
pub const MAX_ALIAS_CHARS: usize = 60;
pub const MAX_TOMBSTONES: usize = 200;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BackupError {
    OversizedInput(usize),
    MalformedJson(&'static str),
    UnsupportedVersion(i32),
    MissingField(&'static str),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClipboardSnippet {
    pub text: String,
    pub alias: String,
    pub timestamp: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VitekBackupBundle {
    pub format_version: i32,
    pub exported_at: i64,
    pub settings: BTreeMap<String, String>,
    pub shortcuts: BTreeMap<String, String>,
    pub custom_english_words: Vec<String>,
    pub pinned_clipboard: Vec<ClipboardSnippet>,
    pub deleted_shortcuts: BTreeMap<String, i64>,
    pub deleted_custom_english_words: BTreeMap<String, i64>,
    pub deleted_pinned_clipboard: BTreeMap<String, i64>,
}

impl VitekBackupBundle {
    pub fn new(
        format_version: i32,
        exported_at: i64,
        settings: BTreeMap<String, String>,
        shortcuts: BTreeMap<String, String>,
        custom_english_words: Vec<String>,
        pinned_clipboard: Vec<ClipboardSnippet>,
    ) -> Self {
        Self::with_tombstones(
            format_version,
            exported_at,
            settings,
            shortcuts,
            custom_english_words,
            pinned_clipboard,
            BTreeMap::new(),
            BTreeMap::new(),
            BTreeMap::new(),
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub fn with_tombstones(
        format_version: i32,
        exported_at: i64,
        settings: BTreeMap<String, String>,
        shortcuts: BTreeMap<String, String>,
        custom_english_words: Vec<String>,
        pinned_clipboard: Vec<ClipboardSnippet>,
        deleted_shortcuts: BTreeMap<String, i64>,
        deleted_custom_english_words: BTreeMap<String, i64>,
        deleted_pinned_clipboard: BTreeMap<String, i64>,
    ) -> Self {
        Self {
            format_version,
            exported_at: exported_at.max(0),
            settings,
            shortcuts,
            custom_english_words: normalize_words(custom_english_words),
            pinned_clipboard: sanitize_pinned(pinned_clipboard),
            deleted_shortcuts: sanitize_tombstones(deleted_shortcuts, false, false),
            deleted_custom_english_words: sanitize_tombstones(deleted_custom_english_words, true, false),
            deleted_pinned_clipboard: sanitize_tombstones(deleted_pinned_clipboard, false, true),
        }
    }

    pub fn merge(local: &Self, incoming: &Self) -> Self {
        let incoming_wins = incoming.exported_at >= local.exported_at;

        let mut merged_settings = local.settings.clone();
        for (k, v) in &incoming.settings {
            if incoming_wins || !merged_settings.contains_key(k) {
                merged_settings.insert(k.clone(), v.clone());
            }
        }

        let mut del_shortcuts = union_tombstones(&local.deleted_shortcuts, &incoming.deleted_shortcuts);
        let mut merged_shortcuts = BTreeMap::new();
        for (k, v) in &local.shortcuts {
            let del_ts = del_shortcuts.get(k).copied().unwrap_or(-1);
            if local.exported_at > del_ts {
                merged_shortcuts.insert(k.clone(), v.clone());
            }
        }
        for (k, v) in &incoming.shortcuts {
            let del_ts = del_shortcuts.get(k).copied().unwrap_or(-1);
            if incoming.exported_at > del_ts && (incoming_wins || !merged_shortcuts.contains_key(k)) {
                merged_shortcuts.insert(k.clone(), v.clone());
            }
        }
        for k in merged_shortcuts.keys() {
            del_shortcuts.remove(k);
        }

        let mut del_words =
            union_tombstones(&local.deleted_custom_english_words, &incoming.deleted_custom_english_words);
        let mut surviving_words = BTreeSet::new();
        for w in &local.custom_english_words {
            let del_ts = del_words.get(w).copied().unwrap_or(-1);
            if local.exported_at > del_ts {
                surviving_words.insert(w.clone());
            }
        }
        for w in &incoming.custom_english_words {
            let del_ts = del_words.get(w).copied().unwrap_or(-1);
            if incoming.exported_at > del_ts {
                surviving_words.insert(w.clone());
            }
        }
        for w in &surviving_words {
            del_words.remove(w);
        }
        let merged_words: Vec<String> = surviving_words.into_iter().collect();

        let mut del_pinned =
            union_tombstones(&local.deleted_pinned_clipboard, &incoming.deleted_pinned_clipboard);
        let mut by_text: HashMap<String, ClipboardSnippet> = HashMap::new();
        for item in sanitize_pinned(local.pinned_clipboard.clone()) {
            let eff_ts = if item.timestamp > 0 { item.timestamp } else { local.exported_at };
            let del_ts = del_pinned.get(&item.text).copied().unwrap_or(-1);
            if eff_ts > del_ts {
                by_text.insert(item.text.clone(), item);
            }
        }
        for item in sanitize_pinned(incoming.pinned_clipboard.clone()) {
            let eff_ts = if item.timestamp > 0 { item.timestamp } else { incoming.exported_at };
            let del_ts = del_pinned.get(&item.text).copied().unwrap_or(-1);
            if eff_ts <= del_ts {
                continue;
            }
            match by_text.get(&item.text) {
                Some(existing) => {
                    if item.timestamp > existing.timestamp
                        || (item.timestamp == existing.timestamp && incoming_wins)
                    {
                        by_text.insert(item.text.clone(), item);
                    }
                }
                None => {
                    by_text.insert(item.text.clone(), item);
                }
            }
        }
        for text in by_text.keys() {
            del_pinned.remove(text);
        }
        let mut merged_pinned: Vec<ClipboardSnippet> = by_text.into_values().collect();
        merged_pinned.sort_by(|a, b| b.timestamp.cmp(&a.timestamp).then_with(|| a.text.cmp(&b.text)));
        merged_pinned.truncate(MAX_PINNED);

        Self::with_tombstones(
            CURRENT_FORMAT_VERSION,
            local.exported_at.max(incoming.exported_at),
            merged_settings,
            merged_shortcuts,
            merged_words,
            merged_pinned,
            del_shortcuts,
            del_words,
            del_pinned,
        )
    }

    pub fn encode(&self) -> String {
        let mut out = String::from("{\n");
        out.push_str(&format!("  \"formatVersion\": {},\n", self.format_version));
        out.push_str(&format!("  \"exportedAt\": {},\n", self.exported_at));

        out.push_str("  \"settings\": ");
        append_string_map(&self.settings, &mut out);
        out.push_str(",\n");

        out.push_str("  \"shortcuts\": ");
        append_string_map(&self.shortcuts, &mut out);
        out.push_str(",\n");

        let words = normalize_words(self.custom_english_words.clone());
        out.push_str("  \"customEnglishWords\": ");
        if words.is_empty() {
            out.push_str("[]");
        } else {
            out.push_str("[\n");
            for (idx, word) in words.iter().enumerate() {
                out.push_str("    \"");
                append_escaped(word, &mut out);
                if idx + 1 < words.len() {
                    out.push_str("\",\n");
                } else {
                    out.push_str("\"\n");
                }
            }
            out.push_str("  ]");
        }
        out.push_str(",\n");

        let pinned = sanitize_pinned(self.pinned_clipboard.clone());
        out.push_str("  \"pinnedClipboard\": ");
        if pinned.is_empty() {
            out.push_str("[]");
        } else {
            out.push_str("[\n");
            for (idx, item) in pinned.iter().enumerate() {
                out.push_str("    {\"text\": \"");
                append_escaped(&item.text, &mut out);
                out.push_str("\", \"alias\": \"");
                append_escaped(&item.alias, &mut out);
                out.push_str(&format!("\", \"ts\": {}}}", item.timestamp));
                if idx + 1 < pinned.len() {
                    out.push_str(",\n");
                } else {
                    out.push('\n');
                }
            }
            out.push_str("  ]");
        }
        let del_shortcuts = sanitize_tombstones(self.deleted_shortcuts.clone(), false, false);
        if !del_shortcuts.is_empty() {
            out.push_str(",\n  \"deletedShortcuts\": ");
            append_int_map(&del_shortcuts, &mut out);
        }
        let del_words = sanitize_tombstones(self.deleted_custom_english_words.clone(), true, false);
        if !del_words.is_empty() {
            out.push_str(",\n  \"deletedCustomEnglishWords\": ");
            append_int_map(&del_words, &mut out);
        }
        let del_pinned = sanitize_tombstones(self.deleted_pinned_clipboard.clone(), false, true);
        if !del_pinned.is_empty() {
            out.push_str(",\n  \"deletedPinnedClipboard\": ");
            append_int_map(&del_pinned, &mut out);
        }
        out.push_str("\n}\n");
        out
    }

    pub fn decode(json: &str) -> Result<Self, BackupError> {
        if json.len() > MAX_BUNDLE_UTF8_BYTES {
            return Err(BackupError::OversizedInput(json.len()));
        }
        let mut reader = JsonReader::new(json);
        let root = reader.parse_value()?;
        reader.skip_ws();
        if !reader.is_at_end() {
            return Err(BackupError::MalformedJson("trailing characters"));
        }
        let JsonVal::Object(map) = root else {
            return Err(BackupError::MalformedJson("expected root object"));
        };

        let Some(version_val) = map.get("formatVersion") else {
            return Err(BackupError::MissingField("formatVersion"));
        };
        let JsonVal::Int(version_i64) = version_val else {
            return Err(BackupError::MalformedJson("formatVersion must be integer"));
        };
        if *version_i64 < 1 || *version_i64 > CURRENT_FORMAT_VERSION as i64 {
            let v = (*version_i64).clamp(i32::MIN as i64, i32::MAX as i64) as i32;
            return Err(BackupError::UnsupportedVersion(v));
        }
        let format_version = *version_i64 as i32;

        let exported_at = match map.get("exportedAt") {
            Some(JsonVal::Int(ts)) => (*ts).max(0),
            Some(_) => return Err(BackupError::MalformedJson("exportedAt must be integer")),
            None => 0,
        };

        let settings = decode_string_map(map.get("settings"))?;
        let shortcuts = decode_string_map(map.get("shortcuts"))?;

        let mut words = Vec::new();
        if let Some(words_val) = map.get("customEnglishWords") {
            let JsonVal::Array(arr) = words_val else {
                return Err(BackupError::MalformedJson("customEnglishWords must be array"));
            };
            words.reserve(arr.len());
            for elem in arr {
                let JsonVal::Str(s) = elem else {
                    return Err(BackupError::MalformedJson("customEnglishWords entries must be strings"));
                };
                words.push(s.clone());
            }
        }

        let mut pinned = Vec::new();
        if let Some(clip_val) = map.get("pinnedClipboard") {
            let JsonVal::Array(arr) = clip_val else {
                return Err(BackupError::MalformedJson("pinnedClipboard must be array"));
            };
            pinned.reserve(arr.len());
            for elem in arr {
                let JsonVal::Object(obj) = elem else {
                    return Err(BackupError::MalformedJson("pinnedClipboard entry must be object"));
                };
                let Some(JsonVal::Str(text)) = obj.get("text") else {
                    return Err(BackupError::MalformedJson("pinnedClipboard entry missing text"));
                };
                let alias = match obj.get("alias") {
                    Some(JsonVal::Str(a)) => a.clone(),
                    Some(_) => return Err(BackupError::MalformedJson("pinnedClipboard alias must be string")),
                    None => String::new(),
                };
                let ts = match obj.get("ts") {
                    Some(JsonVal::Int(t)) => *t,
                    Some(_) => return Err(BackupError::MalformedJson("pinnedClipboard ts must be integer")),
                    None => 0,
                };
                pinned.push(ClipboardSnippet {
                    text: text.clone(),
                    alias,
                    timestamp: ts,
                });
            }
        }

        let del_shortcuts = decode_int_map(map.get("deletedShortcuts"))?;
        let del_words = decode_int_map(map.get("deletedCustomEnglishWords"))?;
        let del_pinned = decode_int_map(map.get("deletedPinnedClipboard"))?;

        Ok(Self::with_tombstones(
            format_version,
            exported_at,
            settings,
            shortcuts,
            words,
            pinned,
            del_shortcuts,
            del_words,
            del_pinned,
        ))
    }
}

fn normalize_words(words: Vec<String>) -> Vec<String> {
    let mut set = BTreeSet::new();
    for raw in words {
        let trimmed = raw.trim();
        let lower = text_converter::lowercase_vietnamese(trimmed);
        if lower.is_empty() || lower.len() > 80 {
            continue;
        }
        set.insert(lower);
    }
    set.into_iter().collect()
}

fn sanitize_alias(raw: &str) -> String {
    let collapsed = raw
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ");
    if collapsed.chars().count() <= MAX_ALIAS_CHARS {
        collapsed
    } else {
        collapsed.chars().take(MAX_ALIAS_CHARS).collect()
    }
}

fn is_valid_text(text: &str) -> bool {
    !text.is_empty()
        && text.len() <= MAX_ITEM_UTF8_BYTES
        && text.chars().any(|c| !c.is_whitespace())
}

fn looks_like_otp(s: &str) -> bool {
    let trimmed = s.trim();
    let len = trimmed.len();
    (4..=8).contains(&len) && trimmed.bytes().all(|b| b.is_ascii_digit())
}

/// Pure-Rust mirror of `ClipboardHistory.looksLikeSecret(_:)`.
pub fn looks_like_secret(text: &str) -> bool {
    let trimmed = text.trim();
    if trimmed.is_empty() || trimmed.chars().count() > 8192 {
        return false;
    }
    if trimmed.contains("-----BEGIN ") && trimmed.contains("PRIVATE KEY") {
        return true;
    }
    const SECRET_PREFIXES: &[&str] = &[
        "sk-", "sk_live_", "sk_test_", "rk_live_", "rk_test_",
        "ghp_", "gho_", "ghu_", "ghs_", "github_pat_",
        "AIza", "AKIA", "ASIA", "xoxb-", "xoxp-", "xoxa-", "xoxr-",
        "glpat-", "npm_", "pypi-", "hf_",
    ];
    for tok in trimmed.split(|c: char| {
        c.is_whitespace() || matches!(c, '"' | '\'' | '=' | ':' | ',' | ';' | '{' | '}')
    }) {
        if tok.chars().count() >= 20 && SECRET_PREFIXES.iter().any(|p| tok.starts_with(p)) {
            return true;
        }
        if tok.starts_with("eyJ") && tok.chars().count() >= 40 {
            let parts: Vec<&str> = tok.split('.').collect();
            if parts.len() == 3
                && parts[0].chars().count() >= 8
                && parts[1].chars().count() >= 8
                && parts[2].chars().count() >= 8
            {
                return true;
            }
        }
    }
    let lower = trimmed.to_lowercase();
    if let Some(pos) = lower.find("bearer ") {
        let rest_start = pos + "bearer ".len();
        if let Some(slice) = trimmed.get(rest_start..) {
            let token_len = slice
                .chars()
                .take_while(|c| !c.is_whitespace() && !matches!(c, '"' | '\''))
                .count();
            if token_len >= 16 {
                return true;
            }
        }
    }
    if !trimmed.contains('\n') && !trimmed.contains('\r') {
        let upper = trimmed.to_uppercase();
        const KEY_MARKERS: &[&str] = &[
            "_SECRET", "_TOKEN", "_PASSWORD", "_API_KEY", "SECRETKEY",
            "API_SECRET", "ACCESS_TOKEN", "PRIVATE_KEY",
        ];
        if !trimmed.contains(' ') {
            if KEY_MARKERS.iter().any(|m| upper.contains(m)) {
                return true;
            }
        } else if (trimmed.contains('=') || trimmed.contains(':'))
            && KEY_MARKERS.iter().any(|m| upper.contains(m))
        {
            return true;
        }
    }
    false
}

fn sanitize_pinned(items: Vec<ClipboardSnippet>) -> Vec<ClipboardSnippet> {
    let mut seen = BTreeSet::new();
    let mut out = Vec::new();
    for item in items {
        if !is_valid_text(&item.text)
            || item.text.len() > MAX_CLOUD_ITEM_UTF8_BYTES
            || looks_like_secret(&item.text)
            || looks_like_otp(&item.text)
        {
            continue;
        }
        if !seen.insert(item.text.clone()) {
            continue;
        }
        out.push(ClipboardSnippet {
            text: item.text,
            alias: sanitize_alias(&item.alias),
            timestamp: item.timestamp.max(0),
        });
        if out.len() >= MAX_PINNED {
            break;
        }
    }
    out
}

fn union_tombstones(a: &BTreeMap<String, i64>, b: &BTreeMap<String, i64>) -> BTreeMap<String, i64> {
    let mut out = a.clone();
    for (k, &v) in b {
        let clamped = v.max(0);
        let entry = out.entry(k.clone()).or_insert(0);
        if clamped > *entry {
            *entry = clamped;
        }
    }
    out
}

fn sanitize_tombstones(
    raw: BTreeMap<String, i64>,
    lowercased: bool,
    filter_secrets: bool,
) -> BTreeMap<String, i64> {
    let mut cleaned: BTreeMap<String, i64> = BTreeMap::new();
    for (raw_key, ts) in raw {
        let trimmed = raw_key.trim();
        let key = if lowercased {
            text_converter::lowercase_vietnamese(trimmed)
        } else {
            trimmed.to_string()
        };
        if key.is_empty() || key.len() > MAX_CLOUD_ITEM_UTF8_BYTES {
            continue;
        }
        if filter_secrets && (looks_like_secret(&key) || looks_like_otp(&key)) {
            continue;
        }
        let clamped = ts.max(0);
        let entry = cleaned.entry(key).or_insert(0);
        if clamped > *entry {
            *entry = clamped;
        }
    }
    if cleaned.len() <= MAX_TOMBSTONES {
        return cleaned;
    }
    let mut entries: Vec<(String, i64)> = cleaned.into_iter().collect();
    entries.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    entries.truncate(MAX_TOMBSTONES);
    entries.into_iter().collect()
}

fn decode_int_map(val: Option<&JsonVal>) -> Result<BTreeMap<String, i64>, BackupError> {
    let Some(v) = val else {
        return Ok(BTreeMap::new());
    };
    let JsonVal::Object(obj) = v else {
        return Err(BackupError::MalformedJson("expected object map"));
    };
    let mut out = BTreeMap::new();
    for (k, val) in obj {
        let JsonVal::Int(n) = val else {
            return Err(BackupError::MalformedJson("map value must be integer"));
        };
        out.insert(k.clone(), (*n).max(0));
    }
    Ok(out)
}

fn append_int_map(map: &BTreeMap<String, i64>, out: &mut String) {
    out.push_str("{\n");
    let total = map.len();
    for (idx, (k, v)) in map.iter().enumerate() {
        out.push_str("    \"");
        append_escaped(k, out);
        out.push_str(&format!("\": {v}"));
        if idx + 1 < total {
            out.push_str(",\n");
        } else {
            out.push('\n');
        }
    }
    out.push_str("  }");
}

fn decode_string_map(val: Option<&JsonVal>) -> Result<BTreeMap<String, String>, BackupError> {
    let Some(v) = val else {
        return Ok(BTreeMap::new());
    };
    let JsonVal::Object(obj) = v else {
        return Err(BackupError::MalformedJson("expected object map"));
    };
    let mut out = BTreeMap::new();
    for (k, val) in obj {
        let JsonVal::Str(s) = val else {
            return Err(BackupError::MalformedJson("map value must be string"));
        };
        out.insert(k.clone(), s.clone());
    }
    Ok(out)
}

fn append_string_map(map: &BTreeMap<String, String>, out: &mut String) {
    if map.is_empty() {
        out.push_str("{}");
        return;
    }
    out.push_str("{\n");
    let total = map.len();
    for (idx, (k, v)) in map.iter().enumerate() {
        out.push_str("    \"");
        append_escaped(k, out);
        out.push_str("\": \"");
        append_escaped(v, out);
        if idx + 1 < total {
            out.push_str("\",\n");
        } else {
            out.push_str("\"\n");
        }
    }
    out.push_str("  }");
}

fn append_escaped(value: &str, out: &mut String) {
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\u{0008}' => out.push_str("\\b"),
            '\u{000C}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) <= 0x1F => {
                out.push_str(&format!("\\u{:04x}", c as u32));
            }
            c => out.push(c),
        }
    }
}

// MARK: - Minimal Strict RFC 8259 JSON Reader

enum JsonVal {
    Null,
    Bool,
    Int(i64),
    Str(String),
    Array(Vec<JsonVal>),
    Object(HashMap<String, JsonVal>),
}

struct JsonReader {
    chars: Vec<char>,
    pos: usize,
}

impl JsonReader {
    fn new(text: &str) -> Self {
        Self {
            chars: text.chars().collect(),
            pos: 0,
        }
    }

    fn is_at_end(&self) -> bool {
        self.pos >= self.chars.len()
    }

    fn skip_ws(&mut self) {
        while self.pos < self.chars.len() {
            match self.chars[self.pos] {
                ' ' | '\t' | '\n' | '\r' => self.pos += 1,
                _ => break,
            }
        }
    }

    fn parse_value(&mut self) -> Result<JsonVal, BackupError> {
        self.skip_ws();
        if self.pos >= self.chars.len() {
            return Err(BackupError::MalformedJson("unexpected end of input"));
        }
        match self.chars[self.pos] {
            '{' => self.parse_object(),
            '[' => self.parse_array(),
            '"' => Ok(JsonVal::Str(self.parse_string()?)),
            't' => {
                self.expect_literal("true")?;
                Ok(JsonVal::Bool)
            }
            'f' => {
                self.expect_literal("false")?;
                Ok(JsonVal::Bool)
            }
            'n' => {
                self.expect_literal("null")?;
                Ok(JsonVal::Null)
            }
            '-' | '0'..='9' => Ok(JsonVal::Int(self.parse_int()?)),
            _ => Err(BackupError::MalformedJson("unexpected token")),
        }
    }

    fn expect_literal(&mut self, lit: &str) -> Result<(), BackupError> {
        for expected in lit.chars() {
            if self.pos >= self.chars.len() || self.chars[self.pos] != expected {
                return Err(BackupError::MalformedJson("invalid literal"));
            }
            self.pos += 1;
        }
        Ok(())
    }

    fn parse_int(&mut self) -> Result<i64, BackupError> {
        let start = self.pos;
        if self.pos < self.chars.len() && self.chars[self.pos] == '-' {
            self.pos += 1;
        }
        let digits_start = self.pos;
        while self.pos < self.chars.len() && self.chars[self.pos].is_ascii_digit() {
            self.pos += 1;
        }
        if self.pos == digits_start {
            return Err(BackupError::MalformedJson("invalid number"));
        }
        let s: String = self.chars[start..self.pos].iter().collect();
        s.parse::<i64>()
            .map_err(|_| BackupError::MalformedJson("integer overflow"))
    }

    fn parse_hex4(&mut self) -> Result<u32, BackupError> {
        if self.pos + 4 > self.chars.len() {
            return Err(BackupError::MalformedJson("truncated unicode escape"));
        }
        let mut acc = 0u32;
        for _ in 0..4 {
            let c = self.chars[self.pos];
            self.pos += 1;
            let digit = c
                .to_digit(16)
                .ok_or(BackupError::MalformedJson("invalid hex digit"))?;
            acc = (acc << 4) | digit;
        }
        Ok(acc)
    }

    fn parse_string(&mut self) -> Result<String, BackupError> {
        if self.pos >= self.chars.len() || self.chars[self.pos] != '"' {
            return Err(BackupError::MalformedJson("expected '\"'"));
        }
        self.pos += 1;
        let mut out = String::new();
        while self.pos < self.chars.len() {
            let ch = self.chars[self.pos];
            self.pos += 1;
            if ch == '"' {
                return Ok(out);
            }
            if ch == '\\' {
                if self.pos >= self.chars.len() {
                    return Err(BackupError::MalformedJson("unterminated escape"));
                }
                let esc = self.chars[self.pos];
                self.pos += 1;
                match esc {
                    '"' => out.push('"'),
                    '\\' => out.push('\\'),
                    '/' => out.push('/'),
                    'b' => out.push('\u{0008}'),
                    'f' => out.push('\u{000C}'),
                    'n' => out.push('\n'),
                    'r' => out.push('\r'),
                    't' => out.push('\t'),
                    'u' => {
                        let high = self.parse_hex4()?;
                        if (0xD800..=0xDBFF).contains(&high) {
                            if self.pos + 2 > self.chars.len()
                                || self.chars[self.pos] != '\\'
                                || self.chars[self.pos + 1] != 'u'
                            {
                                return Err(BackupError::MalformedJson("missing low surrogate"));
                            }
                            self.pos += 2;
                            let low = self.parse_hex4()?;
                            if !(0xDC00..=0xDFFF).contains(&low) {
                                return Err(BackupError::MalformedJson("invalid low surrogate"));
                            }
                            let combined = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00);
                            let decoded = char::from_u32(combined)
                                .ok_or(BackupError::MalformedJson("invalid scalar"))?;
                            out.push(decoded);
                        } else {
                            let decoded = char::from_u32(high)
                                .ok_or(BackupError::MalformedJson("invalid unicode scalar"))?;
                            out.push(decoded);
                        }
                    }
                    _ => return Err(BackupError::MalformedJson("unknown escape sequence")),
                }
            } else if (ch as u32) < 0x20 {
                return Err(BackupError::MalformedJson("unescaped control character"));
            } else {
                out.push(ch);
            }
        }
        Err(BackupError::MalformedJson("unterminated string"))
    }

    fn parse_array(&mut self) -> Result<JsonVal, BackupError> {
        self.pos += 1;
        let mut arr = Vec::new();
        self.skip_ws();
        if self.pos < self.chars.len() && self.chars[self.pos] == ']' {
            self.pos += 1;
            return Ok(JsonVal::Array(arr));
        }
        loop {
            arr.push(self.parse_value()?);
            self.skip_ws();
            if self.pos >= self.chars.len() {
                return Err(BackupError::MalformedJson("unterminated array"));
            }
            match self.chars[self.pos] {
                ',' => self.pos += 1,
                ']' => {
                    self.pos += 1;
                    return Ok(JsonVal::Array(arr));
                }
                _ => return Err(BackupError::MalformedJson("expected ',' or ']'")),
            }
        }
    }

    fn parse_object(&mut self) -> Result<JsonVal, BackupError> {
        self.pos += 1;
        let mut map = HashMap::new();
        self.skip_ws();
        if self.pos < self.chars.len() && self.chars[self.pos] == '}' {
            self.pos += 1;
            return Ok(JsonVal::Object(map));
        }
        loop {
            self.skip_ws();
            let key = self.parse_string()?;
            self.skip_ws();
            if self.pos >= self.chars.len() || self.chars[self.pos] != ':' {
                return Err(BackupError::MalformedJson("expected ':'"));
            }
            self.pos += 1;
            let val = self.parse_value()?;
            map.insert(key, val);
            self.skip_ws();
            if self.pos >= self.chars.len() {
                return Err(BackupError::MalformedJson("unterminated object"));
            }
            match self.chars[self.pos] {
                ',' => self.pos += 1,
                '}' => {
                    self.pos += 1;
                    return Ok(JsonVal::Object(map));
                }
                _ => return Err(BackupError::MalformedJson("expected ',' or '}'")),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_and_secret_otp_filtering() {
        let raw = r#"{
  "formatVersion": 1,
  "exportedAt": 500,
  "settings": {"toneStyle": "modern"},
  "shortcuts": {"md": "[{{cursor}}](url)"},
  "customEnglishWords": ["TypeScript", "vitek", "VITEK"],
  "pinnedClipboard": [
    {"text": "ghp_1234567890abcdefghijklmnopqrstuvwx", "alias": "tok", "ts": 10},
    {"text": "482910", "alias": "otp", "ts": 15},
    {"text": "Xin chào \uD83D\uDE00", "alias": "ok", "ts": 20}
  ]
}"#;
        let decoded = VitekBackupBundle::decode(raw).unwrap();
        assert_eq!(decoded.custom_english_words, vec!["typescript", "vitek"]);
        assert_eq!(decoded.pinned_clipboard.len(), 1);
        assert_eq!(decoded.pinned_clipboard[0].text, "Xin chào 😀");
        let encoded = decoded.encode();
        assert_eq!(VitekBackupBundle::decode(&encoded).unwrap().encode(), encoded);
    }

    #[test]
    fn rejects_future_version_and_trailing() {
        assert_eq!(
            VitekBackupBundle::decode("{\"formatVersion\": 99}"),
            Err(BackupError::UnsupportedVersion(99))
        );
        assert_eq!(
            VitekBackupBundle::decode("{\"formatVersion\": 1} junk"),
            Err(BackupError::MalformedJson("trailing characters"))
        );
    }

    #[test]
    fn deterministic_merge_precedence() {
        let a = VitekBackupBundle::decode(r#"{"formatVersion":1,"exportedAt":100,"settings":{"toneStyle":"traditional","keep":"1"},"shortcuts":{"ko":"không"},"customEnglishWords":["swift"],"pinnedClipboard":[{"text":"A","alias":"old","ts":10}]}"#).unwrap();
        let b = VitekBackupBundle::decode(r#"{"formatVersion":1,"exportedAt":200,"settings":{"toneStyle":"modern"},"shortcuts":{"ko":"không nhé","brb":"be right back"},"customEnglishWords":["rust"],"pinnedClipboard":[{"text":"A","alias":"new","ts":50},{"text":"B","alias":"b","ts":40}]}"#).unwrap();
        let merged = VitekBackupBundle::merge(&a, &b);
        assert_eq!(merged.exported_at, 200);
        assert_eq!(merged.settings.get("toneStyle").map(String::as_str), Some("modern"));
        assert_eq!(merged.settings.get("keep").map(String::as_str), Some("1"));
        assert_eq!(merged.shortcuts.get("ko").map(String::as_str), Some("không nhé"));
        assert_eq!(merged.custom_english_words, vec!["rust", "swift"]);
        assert_eq!(merged.pinned_clipboard.len(), 2);
        assert_eq!(merged.pinned_clipboard[0].alias, "new");
    }

    #[test]
    fn tombstones_prevent_resurrection_and_clear_on_newer_recreation() {
        let older = VitekBackupBundle::decode(
            r#"{"formatVersion":1,"exportedAt":100,"shortcuts":{"old":"giá trị cũ","keep":"ok"},"customEnglishWords":["legacy","vitek"],"pinnedClipboard":[{"text":"Snippet cũ","alias":"cũ","ts":90}]}"#,
        )
        .unwrap();
        let deleter = VitekBackupBundle::decode(
            r#"{"formatVersion":1,"exportedAt":150,"deletedShortcuts":{"old":150},"deletedCustomEnglishWords":{"Legacy":150},"deletedPinnedClipboard":{"Snippet cũ":150}}"#,
        )
        .unwrap();
        let merged = VitekBackupBundle::merge(&older, &deleter);
        assert!(!merged.shortcuts.contains_key("old"));
        assert_eq!(merged.shortcuts.get("keep").map(String::as_str), Some("ok"));
        assert_eq!(merged.custom_english_words, vec!["vitek"]);
        assert!(merged.pinned_clipboard.is_empty());
        assert!(merged.encode().contains("\"deletedShortcuts\""));

        let recreated = VitekBackupBundle::decode(
            r#"{"formatVersion":1,"exportedAt":250,"shortcuts":{"old":"giá trị mới"},"customEnglishWords":["legacy"],"pinnedClipboard":[{"text":"Snippet cũ","alias":"mới","ts":250}]}"#,
        )
        .unwrap();
        let after = VitekBackupBundle::merge(&merged, &recreated);
        assert_eq!(after.shortcuts.get("old").map(String::as_str), Some("giá trị mới"));
        assert_eq!(after.custom_english_words, vec!["legacy", "vitek"]);
        assert_eq!(after.pinned_clipboard.len(), 1);
        assert!(!after.encode().contains("deletedShortcuts"));
    }
}
