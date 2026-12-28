//! Vietnamese teencode normalizer matching `Sources/VitekSession/TeencodeNormalizer.swift`.

use std::collections::{HashMap, HashSet};
use std::sync::LazyLock;

use crate::english_words::EnglishWords;
use crate::generated_data;
use crate::spelling;
use crate::text_converter;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TeencodeOptions {
    pub expand_time_shorthands: bool,
    pub collapse_elongations: bool,
    pub apply_morphological_rules: bool,
    pub expand_contextual_pronouns: bool,
    pub allow_ambiguous_contextual: bool,
}

impl Default for TeencodeOptions {
    fn default() -> Self {
        Self {
            expand_time_shorthands: true,
            collapse_elongations: true,
            apply_morphological_rules: true,
            expand_contextual_pronouns: true,
            allow_ambiguous_contextual: true,
        }
    }
}

impl TeencodeOptions {
    pub const LIVE: Self = Self {
        expand_time_shorthands: false,
        collapse_elongations: true,
        apply_morphological_rules: true,
        expand_contextual_pronouns: false,
        allow_ambiguous_contextual: false,
    };
}

static DIRECT_MAP: LazyLock<HashMap<&'static str, &'static str>> = LazyLock::new(|| {
    generated_data::TEENCODE_DIRECT_MAP.iter().copied().collect()
});

static CURATED_SUGGESTIONS: LazyLock<HashMap<&'static str, &'static [&'static str]>> =
    LazyLock::new(|| {
        generated_data::TEENCODE_CURATED_SUGGESTIONS
            .iter()
            .copied()
            .collect()
    });

static COMMON_VI_CONTEXT: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::TEENCODE_COMMON_VI_CONTEXT
        .iter()
        .copied()
        .collect()
});

static COMMON_EN_KEEP: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::TEENCODE_COMMON_EN_KEEP
        .iter()
        .copied()
        .collect()
});

const CONTEXT_AMBIGUOUS_KEYS: &[&str] = &[
    "đk", "dk", "bt", "bh", "dc", "ck", "bn", "kh", "tr", "h", "e", "a", "c", "vs", "v", "s", "r",
    "j", "z", "mk", "nv", "cn", "t2", "t3", "t4", "t5", "t6", "t7",
];

struct Piece {
    text: String,
    is_word: bool,
}

pub fn normalize(text: &str, options: TeencodeOptions) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = text_converter::normalize_nfc(text);
    let pieces = tokenize(&normalized);
    if pieces.is_empty() {
        return normalized;
    }

    let word_indices: Vec<usize> = pieces
        .iter()
        .enumerate()
        .filter_map(|(idx, p)| if p.is_word { Some(idx) } else { None })
        .collect();

    let mut out: Vec<String> = pieces.iter().map(|p| p.text.clone()).collect();
    for (pos, &piece_idx) in word_indices.iter().enumerate() {
        let raw = &pieces[piece_idx].text;
        let prev_word = if pos > 0 {
            Some(pieces[word_indices[pos - 1]].text.as_str())
        } else {
            None
        };
        let next_word = if pos + 1 < word_indices.len() {
            Some(pieces[word_indices[pos + 1]].text.as_str())
        } else {
            None
        };
        let prev_sep = if piece_idx > 0 {
            pieces[piece_idx - 1].text.as_str()
        } else {
            ""
        };
        let next_sep = if piece_idx + 1 < pieces.len() {
            pieces[piece_idx + 1].text.as_str()
        } else {
            ""
        };
        if is_adjacent_to_technical_boundary(prev_sep, next_sep) {
            continue;
        }
        if let Some(rep) = normalize_word(raw, prev_word, next_word, options) {
            out[piece_idx] = rep;
        }
    }
    out.concat()
}

pub fn normalize_word(
    word: &str,
    previous_word: Option<&str>,
    next_word: Option<&str>,
    options: TeencodeOptions,
) -> Option<String> {
    if word.is_empty() || word.chars().count() > 32 || is_protected_technical_word(word) {
        return None;
    }

    if options.expand_time_shorthands {
        if let Some(time_exp) = expand_time_shorthand(word) {
            return Some(time_exp);
        }
    }

    let lower = text_converter::lowercase_vietnamese(word);
    if EnglishWords::contains_static(&lower) && !CONTEXT_AMBIGUOUS_KEYS.contains(&lower.as_str()) {
        return None;
    }

    if options.allow_ambiguous_contextual {
        if let Some(ctx) = resolve_contextual(&lower, previous_word, next_word, options) {
            return Some(apply_case(&ctx, word));
        }
    }

    let mut valid_cache: Option<bool> = None;
    let mut is_valid = |tok: &str| -> bool {
        if tok == lower {
            if let Some(v) = valid_cache {
                return v;
            }
            let v = spelling::is_valid_vietnamese_syllable(tok);
            valid_cache = Some(v);
            v
        } else {
            spelling::is_valid_vietnamese_syllable(tok)
        }
    };

    if let Some(&direct) = DIRECT_MAP.get(lower.as_str()) {
        if direct != lower && (options.allow_ambiguous_contextual || !is_valid(&lower)) {
            return Some(apply_case(direct, word));
        }
    }

    let mut working = lower.clone();
    let mut collapsed_changed = false;
    if options.collapse_elongations {
        if let Some(collapsed) = collapse_elongation(&lower) {
            working = collapsed;
            collapsed_changed = true;
            if let Some(&direct) = DIRECT_MAP.get(working.as_str()) {
                return Some(apply_case(direct, word));
            }
        }
    }

    if options.apply_morphological_rules
        && has_morphological_trigger(&working)
        && !is_valid(&working)
        && !COMMON_EN_KEEP.contains(working.as_str())
    {
        if let Some(decoded) = decode_morphology(&working) {
            return Some(apply_case(&decoded, word));
        }
    }

    if collapsed_changed && is_valid(&working) {
        return Some(apply_case(&working, word));
    }
    None
}

pub fn suggestions(prefix: &str, limit: usize) -> Vec<String> {
    if limit == 0
        || !prefix.is_ascii()
        || !(2..=12).contains(&prefix.len())
        || !prefix.bytes().all(|b| b.is_ascii_alphabetic())
        || is_protected_technical_word(prefix)
    {
        return Vec::new();
    }
    let lower = prefix.to_ascii_lowercase();
    if spelling::is_valid_vietnamese_syllable(&lower) {
        return Vec::new();
    }
    let raw: Vec<&str> = if let Some(&list) = CURATED_SUGGESTIONS.get(lower.as_str()) {
        list.to_vec()
    } else if let Some(&direct) = DIRECT_MAP.get(lower.as_str()) {
        if direct != lower {
            vec![direct]
        } else {
            return Vec::new();
        }
    } else {
        return Vec::new();
    };

    let cap = prefix.chars().next().map(|c| c.is_uppercase()).unwrap_or(false);
    let mut results = Vec::new();
    for val in raw {
        let fmt = if cap {
            let mut chars = val.chars();
            if let Some(h) = chars.next() {
                let mut s = text_converter::uppercase_vietnamese(&h.to_string());
                s.push_str(chars.as_str());
                s
            } else {
                val.to_string()
            }
        } else {
            val.to_string()
        };
        if !results.iter().any(|r: &String| r.to_lowercase() == fmt.to_lowercase()) {
            results.push(fmt);
            if results.len() == limit {
                break;
            }
        }
    }
    results
}

fn has_morphological_trigger(working: &str) -> bool {
    let bytes = working.as_bytes();
    if !(2..=10).contains(&bytes.len()) {
        return false;
    }
    let first = bytes[0];
    let last = bytes[bytes.len() - 1];
    matches!(first, b'f' | b'w' | b'k') || matches!(last, b'h' | b'k' | b'g') || bytes.contains(&b'j')
}

fn tokenize(text: &str) -> Vec<Piece> {
    let mut result = Vec::new();
    let mut current = String::new();
    let mut current_is_word: Option<bool> = None;
    for ch in text.chars() {
        let is_word = ch.is_alphabetic() || ch.is_numeric();
        if current_is_word == Some(is_word) {
            current.push(ch);
        } else {
            if let Some(active) = current_is_word {
                result.push(Piece {
                    text: std::mem::take(&mut current),
                    is_word: active,
                });
            }
            current.push(ch);
            current_is_word = Some(is_word);
        }
    }
    if let Some(active) = current_is_word {
        result.push(Piece {
            text: current,
            is_word: active,
        });
    }
    result
}

fn is_adjacent_to_technical_boundary(prev_sep: &str, next_sep: &str) -> bool {
    if matches!(prev_sep.chars().last(), Some('/' | '\\' | '@' | '_' | '$' | '#')) {
        return true;
    }
    if matches!(next_sep.chars().next(), Some('@' | '_' | '\\')) {
        return true;
    }
    if prev_sep.contains('=')
        || next_sep.contains('=')
        || prev_sep.contains('+')
        || next_sep.contains('+')
        || prev_sep.contains('<')
        || next_sep.contains('<')
        || prev_sep.contains('>')
        || next_sep.contains('>')
    {
        return true;
    }
    if next_sep.starts_with("://") || prev_sep.ends_with("://") {
        return true;
    }
    prev_sep == "." || next_sep == "."
}

fn is_protected_technical_word(word: &str) -> bool {
    let mut has_lower = false;
    let mut has_internal_upper = false;
    for (idx, ch) in word.chars().enumerate() {
        if ch.is_lowercase() {
            has_lower = true;
        } else if ch.is_uppercase() && idx > 0 {
            has_internal_upper = true;
        }
    }
    has_lower && has_internal_upper
}

fn expand_time_shorthand(word: &str) -> Option<String> {
    let bytes = word.as_bytes();
    if !(2..=6).contains(&bytes.len()) {
        return None;
    }
    let h_idx = bytes.iter().position(|&b| b == b'h' || b == b'H')?;
    if !(1..=2).contains(&h_idx) {
        return None;
    }
    if !bytes[..h_idx].iter().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let hour_str = std::str::from_utf8(&bytes[..h_idx]).ok()?;
    let hour: u32 = hour_str.parse().ok()?;
    if hour > 24 {
        return None;
    }
    let tail = &bytes[h_idx + 1..];
    if tail.is_empty() {
        return Some(format!("{hour_str} giờ"));
    }
    if tail.len() != 2 || !tail.iter().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let min_str = std::str::from_utf8(tail).ok()?;
    let min: u32 = min_str.parse().ok()?;
    if min > 59 {
        return None;
    }
    Some(format!("{hour_str} giờ {min_str}"))
}

fn has_word(opt: &Option<String>, list: &[&str]) -> bool {
    opt.as_deref().map(|s| list.contains(&s)).unwrap_or(false)
}

fn resolve_contextual(
    lower: &str,
    previous_word: Option<&str>,
    next_word: Option<&str>,
    options: TeencodeOptions,
) -> Option<String> {
    if !CONTEXT_AMBIGUOUS_KEYS.contains(&lower) {
        return None;
    }
    let prev = previous_word.map(text_converter::lowercase_vietnamese);
    let next = next_word.map(text_converter::lowercase_vietnamese);
    let prev_f = prev.as_deref().map(text_converter::strip_vietnamese_accents);
    let next_f = next.as_deref().map(text_converter::strip_vietnamese_accents);
    let has_vi = is_vi_cue(prev.as_deref()) || is_vi_cue(next.as_deref());

    let res: &str = match lower {
        "đk" | "dk" => {
            if has_word(&prev_f, &["du", "co", "theo", "dap", "thoa", "dat", "yeu", "coi", "xem"])
                && has_word(&next_f, &["gi", "nao", "can", "de", "la", "tot", "khong", "chua", "kinh", "song"])
            {
                "điều kiện"
            } else if matches!(prev_f.as_deref(), Some("du" | "thoa"))
                || matches!(next_f.as_deref(), Some("kinh" | "song"))
            {
                "điều kiện"
            } else if has_word(
                &next_f,
                &["tai", "lop", "hoc", "thi", "tham", "mon", "the", "kenh", "goi", "dich", "lich", "su", "thanh", "khoa", "ngay", "som"],
            ) {
                "đăng ký"
            } else if has_word(&prev_f, &["di", "vua", "da", "muon", "can", "phai", "form", "link", "don"])
                && next_f.is_some()
                && !matches!(next_f.as_deref(), Some("khong" | "ko" | "k" | "chua" | "roi"))
            {
                "đăng ký"
            } else {
                "được"
            }
        }
        "bt" => {
            if has_word(&prev_f, &["k", "ko", "kh", "khong", "chua", "co", "dau", "ai", "sao", "cha", "chang", "moi", "tu", "de", "cho", "biet"]) {
                "biết"
            } else if has_word(&prev_f, &["lam", "nop", "chua", "giai", "giao", "nhieu", "xong", "bai", "on", "hoc"])
                || has_word(&next_f, &["toan", "ly", "hoa", "van", "anh", "ve", "nha", "nhom", "lon"])
            {
                "bài tập"
            } else {
                "bình thường"
            }
        }
        "bh" => {
            if has_word(&prev_f, &["mua", "dong", "the", "so", "tien", "goi", "ben", "co", "phi"])
                || has_word(&next_f, &["y", "xa", "nhan", "xe", "suc", "that"])
            {
                "bảo hiểm"
            } else if has_word(&next_f, &["moi", "thi", "ve", "xong", "di", "co", "het", "nua", "ra", "den", "toi"])
                || has_word(&prev_f, &["den", "toi", "khi", "tu", "khong", "ko", "k", "chua"])
            {
                "bao giờ"
            } else {
                "bây giờ"
            }
        }
        "dc" => {
            if has_word(&prev_f, &["gui", "xin", "cho", "nhap", "ghi", "dung", "sai", "tim", "xem", "cap", "doi"])
                && has_word(&next_f, &["nha", "cong", "van", "giao", "nhan", "mail", "email", "ip", "moi", "cu", "nay"])
            {
                "địa chỉ"
            } else if matches!(next_f.as_deref(), Some("nha" | "giao" | "email" | "mail")) {
                "địa chỉ"
            } else {
                "được"
            }
        }
        "ck" => {
            if has_word(&prev_f, &["vo", "vk", "hai", "ong", "nha", "lay", "yeu", "nho", "cua", "con"])
                || has_word(&next_f, &["vo", "vk", "hai", "ong", "nha", "lay", "yeu", "nho", "cua", "con"])
            {
                "chồng"
            } else {
                "chuyển khoản"
            }
        }
        "bn" => {
            if has_word(&prev_f, &["het", "gia", "mat", "la", "tam", "khoang", "con", "co", "duoc", "dc", "bao", "tong"])
                || has_word(&next_f, &["tien", "lau", "nguoi", "ngay", "phut", "gio", "tuoi", "cai", "chiec", "phan", "tram", "vay", "nhi", "a"])
            {
                "bao nhiêu"
            } else {
                "bạn"
            }
        }
        "kh" => {
            if has_word(&prev_f, &["ben", "gui", "cho", "cua", "voi", "gap", "goi", "cham", "ho", "tu", "nhieu", "cac", "mot"])
                || has_word(&next_f, &["hang", "moi", "cu", "vip", "yeu", "hoi", "mua", "dat", "phan", "bao"])
            {
                "khách hàng"
            } else {
                "không"
            }
        }
        "mk" => {
            if has_word(&prev_f, &["nhap", "doi", "quen", "gui", "cho", "sai", "dung", "wifi", "tai", "may", "khoa"])
                || has_word(&next_f, &["wifi", "la", "moi", "cu", "sai", "dung", "nhe", "nha"])
            {
                "mật khẩu"
            } else {
                "mình"
            }
        }
        "nv" => {
            if has_word(&prev_f, &["cac", "mot", "doi", "ban", "tuyen", "lam", "cua", "cho", "anh", "chi", "em"])
                || has_word(&next_f, &["moi", "cu", "van", "kinh", "ban", "ky", "cong", "ty"])
            {
                "nhân viên"
            } else {
                "như vậy"
            }
        }
        "tr" => {
            if has_word(&next_f, &["nha", "mat", "kia", "do", "khi", "ngay", "sau", "het", "tien", "nhe", "di"]) {
                "trước"
            } else {
                return None;
            }
        }
        "h" if has_vi => "giờ",
        "e" if options.expand_contextual_pronouns && has_vi => "em",
        "a" if options.expand_contextual_pronouns && has_vi => "anh",
        "c" if options.expand_contextual_pronouns && has_vi => "chị",
        "vs" if has_vi => "với",
        "v" if has_vi => "vậy",
        "s" if has_vi => {
            if has_word(&prev_f, &["lam", "tai", "vi", "co", "ra", "the", "khong", "ko", "k", "chang"])
                || has_word(&next_f, &["the", "vay", "zay", "z", "roi", "khong", "ko", "k", "ma", "lai", "duoc", "dc", "nhi", "ta"])
            {
                "sao"
            } else {
                return None;
            }
        }
        "r" if has_vi => "rồi",
        "j" if has_vi || prev_f.is_none() => "gì",
        "z" if has_vi => "vậy",
        "cn" => {
            let cues = ["thu", "ngay", "tuan", "sang", "chieu", "toi", "cuoi", "hen", "hop", "di", "nghi", "nay", "sau", "truoc"];
            if has_word(&prev_f, &cues) || has_word(&next_f, &cues) {
                "chủ nhật"
            } else {
                return None;
            }
        }
        "t2" | "t3" | "t4" | "t5" | "t6" | "t7" => {
            if prev_f.as_deref() == Some("thu") {
                return None;
            }
            let cues = ["ngay", "tuan", "sang", "chieu", "toi", "hen", "hop", "di", "lam", "hoc", "nay", "sau", "truoc", "den", "tu", "vao", "luc"];
            if has_word(&prev_f, &cues) || has_word(&next_f, &cues) {
                return Some(format!("thứ {}", &lower[1..]));
            }
            return None;
        }
        _ => return None,
    };
    Some(res.to_string())
}

fn is_vi_cue(word: Option<&str>) -> bool {
    let Some(w) = word else {
        return false;
    };
    if w.is_empty() {
        return false;
    }
    if !w.is_ascii() {
        return true;
    }
    let folded = text_converter::strip_vietnamese_accents(w);
    DIRECT_MAP.contains_key(folded.as_str()) || COMMON_VI_CONTEXT.contains(folded.as_str())
}

fn collapse_elongation(lower: &str) -> Option<String> {
    if lower.len() < 3 {
        return None;
    }
    let chars: Vec<char> = lower.chars().collect();
    if chars.len() < 3 {
        return None;
    }
    let mut may_have = false;
    for i in 1..chars.len() {
        if chars[i] == chars[i - 1] || (!chars[i - 1].is_ascii() && chars[i].is_ascii()) {
            may_have = true;
            break;
        }
    }
    if !may_have {
        return None;
    }

    let mut collapsed = String::with_capacity(lower.len());
    let mut changed = false;
    let mut idx = 0;
    while idx < chars.len() {
        let ch = chars[idx];
        let mut run_end = idx + 1;
        while run_end < chars.len() && chars[run_end] == ch {
            run_end += 1;
        }
        if run_end == idx + 1 && !ch.is_ascii() {
            let base = spelling::lookup_key(&ch.to_string());
            if base.chars().count() == 1 {
                let base_ch = base.chars().next().unwrap();
                let mut plain_end = run_end;
                while plain_end < chars.len() && chars[plain_end] == base_ch {
                    plain_end += 1;
                }
                if plain_end - run_end >= 2 {
                    collapsed.push(ch);
                    changed = true;
                    idx = plain_end;
                    continue;
                }
            }
        }
        let run_len = run_end - idx;
        if run_len >= 3 {
            collapsed.push(ch);
            changed = true;
        } else if run_len == 2 {
            if ch == 'o' && idx > 0 && run_end < chars.len() {
                collapsed.push(ch);
                collapsed.push(ch);
            } else if !spelling::is_valid_vietnamese_syllable(lower) && run_end == chars.len() {
                collapsed.push(ch);
                changed = true;
            } else {
                collapsed.push(ch);
                collapsed.push(ch);
            }
        } else {
            collapsed.push(ch);
        }
        idx = run_end;
    }
    if changed {
        Some(collapsed)
    } else {
        None
    }
}

fn decode_morphology(lower: &str) -> Option<String> {
    let char_len = lower.chars().count();
    if !(2..=10).contains(&char_len) {
        return None;
    }
    let mut candidates = Vec::new();
    if let Some(rest) = lower.strip_prefix('f') {
        candidates.push(format!("ph{rest}"));
    }
    if let Some(rest) = lower.strip_prefix('w') {
        candidates.push(format!("qu{rest}"));
    }
    if lower.contains('j') {
        candidates.push(lower.chars().map(|c| if c == 'j' { 'i' } else { c }).collect());
    }
    if let Some(stem) = lower.strip_suffix('h') {
        if !lower.ends_with("nh")
            && !lower.ends_with("ch")
            && !lower.ends_with("th")
            && !lower.ends_with("kh")
            && !lower.ends_with("gh")
            && !lower.ends_with("ph")
        {
            candidates.push(format!("{stem}nh"));
        }
    }
    if let Some(stem) = lower.strip_suffix('k') {
        candidates.push(format!("{stem}ch"));
    }
    if let Some(stem) = lower.strip_suffix('g') {
        if !lower.ends_with("ng") {
            candidates.push(format!("{stem}ng"));
        }
    }
    if let Some(rest) = lower.strip_prefix('k') {
        if let Some(second) = rest.chars().next() {
            let folded = text_converter::strip_vietnamese_accents(&second.to_string());
            if !matches!(folded.as_str(), "e" | "i" | "y" | "h") {
                candidates.push(format!("c{rest}"));
            }
        }
    }

    for cand in candidates {
        if spelling::is_valid_vietnamese_syllable(&cand) {
            let has_accent = !cand.is_ascii();
            if has_accent || (lower.starts_with('f') && cand.starts_with("ph") && char_len <= 5) {
                return Some(cand);
            }
            if lower.ends_with('h') && cand.ends_with("nh") && !COMMON_EN_KEEP.contains(lower) {
                return Some(cand);
            }
        }
    }
    None
}

fn apply_case(replacement: &str, source: &str) -> String {
    if source.is_empty() {
        return replacement.to_string();
    }
    let has_proper_case = replacement.chars().next().map(|c| c.is_uppercase()).unwrap_or(false);
    let is_all_upper = source.chars().count() > 1
        && source == text_converter::uppercase_vietnamese(source)
        && source != text_converter::lowercase_vietnamese(source);
    if is_all_upper {
        return text_converter::uppercase_vietnamese(replacement);
    }
    if has_proper_case {
        return replacement.to_string();
    }
    if let Some(first) = source.chars().next() {
        if first.is_uppercase() {
            let mut chars = replacement.chars();
            if let Some(head) = chars.next() {
                let mut out = text_converter::uppercase_vietnamese(&head.to_string());
                out.push_str(chars.as_str());
                return out;
            }
        }
    }
    replacement.to_string()
}
