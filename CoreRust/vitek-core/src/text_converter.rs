//! Vietnamese text converters matching `Sources/VitekSession/TextConverter.swift`.

use std::collections::HashMap;
use std::sync::LazyLock;

use crate::diacritic_restorer;
use crate::english_words::CommonEnglishWords;
use crate::engine::VitekEngine;
use crate::options::ToneStyle;
use crate::prediction;
use crate::session::{HostCommand, HostEvent, InputSession};
use crate::smart_punctuation;
use crate::spelling;
use crate::teencode;
use crate::vietnamese_numbers;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum LegacyEncoding {
    AutoToUnicode = 0,
    NfdToNfc = 1,
    StripAccents = 2,
    VniWindows = 3,
    Tcvn3 = 4,
    Uppercase = 5,
    Lowercase = 6,
    TitleCase = 7,
    NormalizeTeencode = 8,
    AutoPunctuate = 9,
    RestoreDiacriticsOffline = 10,
    RetroConvertTelexVni = 11,
    CleanFormatting = 12,
    ModernToneStyle = 13,
    TraditionalToneStyle = 14,
    UrlSlug = 15,
    NumberToVietnameseWords = 16,
    ProofreadSpelling = 17,
    PolishVietnameseSentence = 18,
}

impl LegacyEncoding {
    pub fn from_u32(val: u32) -> Option<Self> {
        match val {
            0 => Some(Self::AutoToUnicode),
            1 => Some(Self::NfdToNfc),
            2 => Some(Self::StripAccents),
            3 => Some(Self::VniWindows),
            4 => Some(Self::Tcvn3),
            5 => Some(Self::Uppercase),
            6 => Some(Self::Lowercase),
            7 => Some(Self::TitleCase),
            8 => Some(Self::NormalizeTeencode),
            9 => Some(Self::AutoPunctuate),
            10 => Some(Self::RestoreDiacriticsOffline),
            11 => Some(Self::RetroConvertTelexVni),
            12 => Some(Self::CleanFormatting),
            13 => Some(Self::ModernToneStyle),
            14 => Some(Self::TraditionalToneStyle),
            15 => Some(Self::UrlSlug),
            16 => Some(Self::NumberToVietnameseWords),
            17 => Some(Self::ProofreadSpelling),
            18 => Some(Self::PolishVietnameseSentence),
            _ => None,
        }
    }
}

pub fn convert(text: &str, mode: LegacyEncoding) -> String {
    match mode {
        LegacyEncoding::AutoToUnicode => auto_convert_to_unicode(text),
        LegacyEncoding::NfdToNfc => normalize_nfc(text),
        LegacyEncoding::StripAccents => strip_vietnamese_accents(text),
        LegacyEncoding::VniWindows => convert_vni_windows_to_unicode(text),
        LegacyEncoding::Tcvn3 => convert_tcvn3_to_unicode(text),
        LegacyEncoding::Uppercase => uppercase_vietnamese(text),
        LegacyEncoding::Lowercase => lowercase_vietnamese(text),
        LegacyEncoding::TitleCase => title_case_vietnamese(text),
        LegacyEncoding::NormalizeTeencode => teencode::normalize(text, teencode::TeencodeOptions::default()),
        LegacyEncoding::AutoPunctuate => smart_punctuation::auto_punctuate_passage(text),
        LegacyEncoding::RestoreDiacriticsOffline => diacritic_restorer::restore(text),
        LegacyEncoding::RetroConvertTelexVni => retro_convert_to_vietnamese(text),
        LegacyEncoding::CleanFormatting => clean_document_formatting(text),
        LegacyEncoding::ModernToneStyle => normalize_tone_style(text, ToneStyle::Modern),
        LegacyEncoding::TraditionalToneStyle => normalize_tone_style(text, ToneStyle::Traditional),
        LegacyEncoding::UrlSlug => make_url_slug(text),
        LegacyEncoding::NumberToVietnameseWords => vietnamese_numbers::convert_numbers_in_text(text),
        LegacyEncoding::ProofreadSpelling => prediction::proofread_homophones(&normalize_nfc(text)),
        LegacyEncoding::PolishVietnameseSentence => {
            let nfc = normalize_nfc(text);
            let norm = teencode::normalize(&nfc, teencode::TeencodeOptions::default());
            let fixed = prediction::proofread_homophones(&norm);
            let toned = normalize_tone_style(&fixed, ToneStyle::Modern);
            smart_punctuation::auto_punctuate_passage(&toned)
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum VowelShape {
    Plain = 0,
    Breve = 1,
    Circumflex = 2,
    Horn = 3,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct DecodedVowel {
    base: u8,
    is_upper: bool,
    shape: VowelShape,
    tone: usize,
}

struct VowelRow {
    base: u8,
    shape: VowelShape,
    lower: [char; 6],
    upper: [char; 6],
}

const ROWS: [VowelRow; 12] = [
    VowelRow { base: b'a', shape: VowelShape::Plain,      lower: ['a', 'à', 'á', 'ả', 'ã', 'ạ'], upper: ['A', 'À', 'Á', 'Ả', 'Ã', 'Ạ'] },
    VowelRow { base: b'a', shape: VowelShape::Breve,      lower: ['ă', 'ằ', 'ắ', 'ẳ', 'ẵ', 'ặ'], upper: ['Ă', 'Ằ', 'Ắ', 'Ẳ', 'Ẵ', 'Ặ'] },
    VowelRow { base: b'a', shape: VowelShape::Circumflex, lower: ['â', 'ầ', 'ấ', 'ẩ', 'ẫ', 'ậ'], upper: ['Â', 'Ầ', 'Ấ', 'Ẩ', 'Ẫ', 'Ậ'] },
    VowelRow { base: b'e', shape: VowelShape::Plain,      lower: ['e', 'è', 'é', 'ẻ', 'ẽ', 'ẹ'], upper: ['E', 'È', 'É', 'Ẻ', 'Ẽ', 'Ẹ'] },
    VowelRow { base: b'e', shape: VowelShape::Circumflex, lower: ['ê', 'ề', 'ế', 'ể', 'ễ', 'ệ'], upper: ['Ê', 'Ề', 'Ế', 'Ể', 'Ễ', 'Ệ'] },
    VowelRow { base: b'i', shape: VowelShape::Plain,      lower: ['i', 'ì', 'í', 'ỉ', 'ĩ', 'ị'], upper: ['I', 'Ì', 'Í', 'Ỉ', 'Ĩ', 'Ị'] },
    VowelRow { base: b'o', shape: VowelShape::Plain,      lower: ['o', 'ò', 'ó', 'ỏ', 'õ', 'ọ'], upper: ['O', 'Ò', 'Ó', 'Ỏ', 'Õ', 'Ọ'] },
    VowelRow { base: b'o', shape: VowelShape::Circumflex, lower: ['ô', 'ồ', 'ố', 'ổ', 'ỗ', 'ộ'], upper: ['Ô', 'Ồ', 'Ố', 'Ổ', 'Ỗ', 'Ộ'] },
    VowelRow { base: b'o', shape: VowelShape::Horn,       lower: ['ơ', 'ờ', 'ớ', 'ở', 'ỡ', 'ợ'], upper: ['Ơ', 'Ờ', 'Ớ', 'Ở', 'Ỡ', 'Ợ'] },
    VowelRow { base: b'u', shape: VowelShape::Plain,      lower: ['u', 'ù', 'ú', 'ủ', 'ũ', 'ụ'], upper: ['U', 'Ù', 'Ú', 'Ủ', 'Ũ', 'Ụ'] },
    VowelRow { base: b'u', shape: VowelShape::Horn,       lower: ['ư', 'ừ', 'ứ', 'ử', 'ữ', 'ự'], upper: ['Ư', 'Ừ', 'Ứ', 'Ử', 'Ữ', 'Ự'] },
    VowelRow { base: b'y', shape: VowelShape::Plain,      lower: ['y', 'ỳ', 'ý', 'ỷ', 'ỹ', 'ỵ'], upper: ['Y', 'Ỳ', 'Ý', 'Ỷ', 'Ỹ', 'Ỵ'] },
];

struct Tables {
    compose: HashMap<(u8, VowelShape), ([char; 6], [char; 6])>,
    decode: HashMap<char, DecodedVowel>,
}

static TABLES: LazyLock<Tables> = LazyLock::new(|| {
    let mut compose = HashMap::with_capacity(16);
    let mut decode = HashMap::with_capacity(160);
    for row in &ROWS {
        compose.insert((row.base, row.shape), (row.lower, row.upper));
        for tone in 0..6 {
            decode.insert(
                row.lower[tone],
                DecodedVowel {
                    base: row.base,
                    is_upper: false,
                    shape: row.shape,
                    tone,
                },
            );
            decode.insert(
                row.upper[tone],
                DecodedVowel {
                    base: row.base,
                    is_upper: true,
                    shape: row.shape,
                    tone,
                },
            );
        }
    }
    Tables { compose, decode }
});

#[inline]
fn combining_shape(ch: char) -> Option<VowelShape> {
    match ch {
        '\u{0306}' => Some(VowelShape::Breve),
        '\u{0302}' => Some(VowelShape::Circumflex),
        '\u{031B}' => Some(VowelShape::Horn),
        _ => None,
    }
}

#[inline]
fn combining_tone(ch: char) -> Option<usize> {
    match ch {
        '\u{0300}' => Some(1),
        '\u{0301}' => Some(2),
        '\u{0309}' => Some(3),
        '\u{0303}' => Some(4),
        '\u{0323}' => Some(5),
        _ => None,
    }
}

#[inline]
fn accepts_shape(base: u8, shape: VowelShape) -> bool {
    match shape {
        VowelShape::Plain => true,
        VowelShape::Breve => base == b'a',
        VowelShape::Circumflex => matches!(base, b'a' | b'e' | b'o'),
        VowelShape::Horn => matches!(base, b'o' | b'u'),
    }
}

pub fn normalize_nfc(text: &str) -> String {
    if text.is_empty() || text.is_ascii() {
        return text.to_string();
    }
    let tables = &*TABLES;
    let chars: Vec<char> = text.chars().collect();
    let mut out = String::with_capacity(text.len());
    let mut i = 0;
    while i < chars.len() {
        let ch = chars[i];
        i += 1;

        if (ch == 'd' || ch == 'D') && i < chars.len() && matches!(chars[i], '\u{0335}' | '\u{0336}') {
            out.push(if ch == 'D' { 'Đ' } else { 'đ' });
            i += 1;
            continue;
        }

        let Some(&mut mut vowel) = tables.decode.get(&ch).cloned().as_mut() else {
            out.push(ch);
            continue;
        };

        while i < chars.len() {
            let next = chars[i];
            if let Some(shape) = combining_shape(next) {
                if vowel.shape == VowelShape::Plain && accepts_shape(vowel.base, shape) {
                    vowel.shape = shape;
                    i += 1;
                    continue;
                }
            } else if let Some(tone) = combining_tone(next) {
                if vowel.tone == 0 {
                    vowel.tone = tone;
                    i += 1;
                    continue;
                }
            }
            break;
        }

        if let Some((lower, upper)) = tables.compose.get(&(vowel.base, vowel.shape)) {
            out.push(if vowel.is_upper { upper[vowel.tone] } else { lower[vowel.tone] });
        } else {
            out.push(ch);
        }
    }
    out
}

pub fn strip_vietnamese_accents(text: &str) -> String {
    if text.is_empty() || text.is_ascii() {
        return text.to_string();
    }
    let tables = &*TABLES;
    let normalized = normalize_nfc(text);
    let mut out = String::with_capacity(normalized.len());
    for ch in normalized.chars() {
        if let Some(vowel) = tables.decode.get(&ch) {
            let ascii = if vowel.is_upper {
                vowel.base.wrapping_sub(32)
            } else {
                vowel.base
            };
            out.push(ascii as char);
        } else if ch == 'đ' || ch == '\u{00F0}' {
            out.push('d');
        } else if ch == 'Đ' || ch == '\u{00D0}' {
            out.push('D');
        } else if combining_shape(ch).is_some() || combining_tone(ch).is_some() {
            continue;
        } else {
            out.push(ch);
        }
    }
    out
}

#[inline]
fn vni_standalone(code: u32) -> Option<char> {
    match code {
        0xC6 => Some('Ỉ'),
        0xE6 => Some('ỉ'),
        0xCC => Some('Ì'),
        0xEC => Some('ì'),
        0xCD => Some('Í'),
        0xED => Some('í'),
        0xCE => Some('Ỵ'),
        0xEE => Some('ỵ'),
        0xD1 => Some('Đ'),
        0xF1 => Some('đ'),
        0xD2 => Some('Ị'),
        0xF2 => Some('ị'),
        0xD3 => Some('Ĩ'),
        0xF3 => Some('ĩ'),
        0xD4 => Some('Ơ'),
        0xF4 => Some('ơ'),
        0xD6 => Some('Ư'),
        0xF6 => Some('ư'),
        _ => None,
    }
}

#[inline]
fn vni_combining(code: u32) -> Option<&'static [char]> {
    match code {
        0xC0 | 0xE0 => Some(&['\u{0302}', '\u{0300}']),
        0xC1 | 0xE1 => Some(&['\u{0302}', '\u{0301}']),
        0xC2 | 0xE2 => Some(&['\u{0302}']),
        0xC3 | 0xE3 => Some(&['\u{0302}', '\u{0303}']),
        0xC4 | 0xE4 => Some(&['\u{0302}', '\u{0323}']),
        0xC5 | 0xE5 => Some(&['\u{0302}', '\u{0309}']),
        0xC8 | 0xE8 => Some(&['\u{0306}', '\u{0300}']),
        0xC9 | 0xE9 => Some(&['\u{0306}', '\u{0301}']),
        0xCA | 0xEA => Some(&['\u{0306}']),
        0xCB | 0xEB => Some(&['\u{0306}', '\u{0323}']),
        0xCF | 0xEF => Some(&['\u{0323}']),
        0xD5 | 0xF5 => Some(&['\u{0303}']),
        0xD8 | 0xF8 => Some(&['\u{0300}']),
        0xD9 | 0xF9 => Some(&['\u{0301}']),
        0xDA | 0xFA => Some(&['\u{0306}', '\u{0309}']),
        0xDB | 0xFB => Some(&['\u{0309}']),
        0xDC | 0xFC => Some(&['\u{0306}', '\u{0303}']),
        _ => None,
    }
}

#[inline]
fn is_ascii_vowel_excluding_i(code: u32) -> bool {
    matches!(
        code,
        0x41 | 0x61 | 0x45 | 0x65 | 0x4F | 0x6F | 0x55 | 0x75 | 0x59 | 0x79
    )
}

pub fn convert_vni_windows_to_unicode(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let mut intermediate = String::with_capacity(text.len());
    let mut last_was_carrier = false;
    for ch in text.chars() {
        let code = ch as u32;
        if last_was_carrier {
            if let Some(marks) = vni_combining(code) {
                for &m in marks {
                    intermediate.push(m);
                }
                last_was_carrier = false;
                continue;
            }
        }
        if let Some(mapped) = vni_standalone(code) {
            intermediate.push(mapped);
            last_was_carrier = matches!(mapped, 'Ơ' | 'ơ' | 'Ư' | 'ư');
            continue;
        }
        intermediate.push(ch);
        last_was_carrier = is_ascii_vowel_excluding_i(code);
    }
    normalize_nfc(&intermediate)
}

#[inline]
fn tcvn3_map(code: u32) -> Option<char> {
    match code {
        0xA1 => Some('Ă'), 0xA2 => Some('Â'), 0xA3 => Some('Ê'), 0xA4 => Some('Ô'),
        0xA5 => Some('Ơ'), 0xA6 => Some('Ư'), 0xA7 => Some('Đ'),
        0xA8 => Some('ă'), 0xA9 => Some('â'), 0xAA => Some('ê'), 0xAB => Some('ô'),
        0xAC => Some('ơ'), 0xAD => Some('ư'), 0xAE => Some('đ'),
        0xB5 => Some('à'), 0xB6 => Some('ả'), 0xB7 => Some('ã'), 0xB8 => Some('á'), 0xB9 => Some('ạ'),
        0xBB => Some('ằ'), 0xBC => Some('ẳ'), 0xBD => Some('ẵ'), 0xBE => Some('ắ'), 0xC6 => Some('ặ'),
        0xC7 => Some('ầ'), 0xC8 => Some('ẩ'), 0xC9 => Some('ẫ'), 0xCA => Some('ấ'), 0xCB => Some('ậ'),
        0xCC => Some('è'), 0xCE => Some('ẻ'), 0xCF => Some('ẽ'), 0xD0 => Some('é'), 0xD1 => Some('ẹ'),
        0xD2 => Some('ề'), 0xD3 => Some('ể'), 0xD4 => Some('ễ'), 0xD5 => Some('ế'), 0xD6 => Some('ệ'),
        0xD7 => Some('ì'), 0xD8 => Some('ỉ'), 0xDC => Some('ĩ'), 0xDD => Some('í'), 0xDE => Some('ị'),
        0xDF => Some('ò'), 0xE1 => Some('ỏ'), 0xE2 => Some('õ'), 0xE3 => Some('ó'), 0xE4 => Some('ọ'),
        0xE5 => Some('ồ'), 0xE6 => Some('ổ'), 0xE7 => Some('ỗ'), 0xE8 => Some('ố'), 0xE9 => Some('ộ'),
        0xEA => Some('ờ'), 0xEB => Some('ở'), 0xEC => Some('ỡ'), 0xED => Some('ớ'), 0xEE => Some('ợ'),
        0xEF => Some('ù'), 0xF1 => Some('ủ'), 0xF2 => Some('ũ'), 0xF3 => Some('ú'), 0xF4 => Some('ụ'),
        0xF5 => Some('ừ'), 0xF6 => Some('ử'), 0xF7 => Some('ữ'), 0xF8 => Some('ứ'), 0xF9 => Some('ự'),
        0xFA => Some('ỳ'), 0xFB => Some('ỷ'), 0xFC => Some('ỹ'), 0xFD => Some('ý'), 0xFE => Some('ỵ'),
        _ => None,
    }
}

pub fn convert_tcvn3_to_unicode(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    text.chars()
        .map(|ch| tcvn3_map(ch as u32).unwrap_or(ch))
        .collect()
}

pub fn auto_convert_to_unicode(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let tables = &*TABLES;
    let has_unicode_vi = text.chars().any(|ch| {
        (ch as u32) > 0xFF
            && (tables.decode.contains_key(&ch)
                || ch == 'đ'
                || ch == 'Đ'
                || combining_shape(ch).is_some()
                || combining_tone(ch).is_some())
    });
    if has_unicode_vi {
        return convert_mixed_legacy_and_unicode(text);
    }
    let (vni, tcvn) = score_legacy_encodings(text);
    if vni > 0 && vni >= tcvn {
        return convert_vni_windows_to_unicode(text);
    }
    if tcvn > 0 {
        return convert_tcvn3_to_unicode(text);
    }
    normalize_nfc(text)
}

fn convert_mixed_legacy_and_unicode(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i].is_whitespace() {
            out.push(chars[i]);
            i += 1;
            continue;
        }
        let start = i;
        let mut has_high = false;
        while i < chars.len() && !chars[i].is_whitespace() {
            if (chars[i] as u32) > 0xFF {
                has_high = true;
            }
            i += 1;
        }
        let token: String = chars[start..i].iter().collect();
        if has_high || spelling::is_valid_vietnamese_syllable(&token) {
            out.push_str(&normalize_nfc(&token));
        } else {
            let (vni, tcvn) = score_legacy_encodings(&token);
            if vni >= 3 && vni >= tcvn {
                out.push_str(&convert_vni_windows_to_unicode(&token));
            } else if tcvn >= 3 {
                out.push_str(&convert_tcvn3_to_unicode(&token));
            } else {
                out.push_str(&normalize_nfc(&token));
            }
        }
    }
    out
}

fn score_legacy_encodings(text: &str) -> (i32, i32) {
    let mut vni = 0;
    let mut tcvn = 0;
    let mut prev = 0u32;
    for ch in text.chars() {
        let code = ch as u32;
        let prev_carrier = is_ascii_vowel_excluding_i(prev)
            || matches!(prev, 0xD4 | 0xF4 | 0xD6 | 0xF6);
        if prev_carrier && vni_combining(code).is_some() {
            vni += 3;
        } else if (code == 0xD1 || code == 0xF1) && matches!(prev, 0 | 0x20 | 0x0A) {
            vni += 2;
        } else if (0xA1..=0xBE).contains(&code) && tcvn3_map(code).is_some() {
            tcvn += 3;
        } else if tcvn3_map(code).is_some() && is_ascii_consonant(prev) {
            tcvn += 2;
        }
        prev = code;
    }
    (vni, tcvn)
}

#[inline]
fn is_ascii_consonant(code: u32) -> bool {
    let lower = if (0x41..=0x5A).contains(&code) {
        code | 0x20
    } else {
        code
    };
    (0x61..=0x7A).contains(&lower) && !is_ascii_vowel_excluding_i(lower) && lower != 0x69
}

#[inline]
fn upper_char(ch: char) -> char {
    if ch.is_ascii_lowercase() {
        return (ch as u8 - 32) as char;
    }
    if ch == 'đ' {
        return 'Đ';
    }
    let tables = &*TABLES;
    if let Some(vowel) = tables.decode.get(&ch) {
        if !vowel.is_upper {
            if let Some((_, upper)) = tables.compose.get(&(vowel.base, vowel.shape)) {
                return upper[vowel.tone];
            }
        }
    }
    ch
}

#[inline]
fn lower_char(ch: char) -> char {
    if ch.is_ascii_uppercase() {
        return (ch as u8 + 32) as char;
    }
    if ch == 'Đ' {
        return 'đ';
    }
    let tables = &*TABLES;
    if let Some(vowel) = tables.decode.get(&ch) {
        if vowel.is_upper {
            if let Some((lower, _)) = tables.compose.get(&(vowel.base, vowel.shape)) {
                return lower[vowel.tone];
            }
        }
    }
    ch
}

#[inline]
fn is_word_letter(ch: char) -> bool {
    ch.is_ascii_alphabetic() || ch == 'đ' || ch == 'Đ' || TABLES.decode.contains_key(&ch)
}

pub fn uppercase_vietnamese(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    if text.is_ascii() {
        return text.to_ascii_uppercase();
    }
    let normalized = normalize_nfc(text);
    normalized.chars().map(upper_char).collect()
}

pub fn lowercase_vietnamese(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    if text.is_ascii() {
        return text.to_ascii_lowercase();
    }
    let normalized = normalize_nfc(text);
    normalized.chars().map(lower_char).collect()
}

pub fn title_case_vietnamese(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = normalize_nfc(text);
    let mut out = String::with_capacity(normalized.len());
    let mut start_of_word = true;
    for ch in normalized.chars() {
        if is_word_letter(ch) {
            out.push(if start_of_word {
                upper_char(ch)
            } else {
                lower_char(ch)
            });
            start_of_word = false;
        } else {
            out.push(ch);
            if matches!(ch, ' ' | '\t' | '\n' | '\r' | '-' | '/') {
                start_of_word = true;
            }
        }
    }
    out
}

pub fn retro_convert_to_vietnamese(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = normalize_nfc(text);
    let mut opts = crate::options::EngineOptions::default();
    opts.automatically_detects_method = true;
    let mut session = InputSession::new(VitekEngine::new(opts.clone()));
    let mut out = String::with_capacity(normalized.len());

    let apply = |cmds: Vec<HostCommand>, out: &mut String| {
        for cmd in cmds {
            if let HostCommand::Insert(s) = cmd {
                out.push_str(&s);
            }
        }
    };

    let chars: Vec<char> = normalized.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        let ch = chars[i];
        if ch.is_whitespace() {
            let res = session.handle(HostEvent::Character(ch));
            apply(res.commands, &mut out);
            if res.pass_through {
                out.push(ch);
            }
            i += 1;
            continue;
        }
        let start = i;
        let mut has_non_ascii = false;
        while i < chars.len() && !chars[i].is_whitespace() {
            if !chars[i].is_ascii() {
                has_non_ascii = true;
            }
            i += 1;
        }
        let token: String = chars[start..i].iter().collect();
        if has_non_ascii {
            apply(session.flush(), &mut out);
            out.push_str(&token);
        } else {
            let tchars: Vec<char> = token.chars().collect();
            let lead_end = tchars
                .iter()
                .position(|c| c.is_alphabetic() || c.is_numeric())
                .unwrap_or(tchars.len());
            let mut core_end = tchars.len();
            while core_end > lead_end && !tchars[core_end - 1].is_alphabetic() && !tchars[core_end - 1].is_numeric() {
                core_end -= 1;
            }
            let leading: String = tchars[..lead_end].iter().collect();
            let core: String = tchars[lead_end..core_end].iter().collect();
            let trailing: String = tchars[core_end..].iter().collect();
            let pure_alpha = !core.is_empty() && core.chars().all(|c| c.is_alphabetic());

            if pure_alpha && CommonEnglishWords::contains(&core.to_lowercase()) {
                apply(session.flush(), &mut out);
                out.push_str(&token);
            } else if pure_alpha {
                apply(session.flush(), &mut out);
                let mut probe = InputSession::new(VitekEngine::new(opts.clone()));
                let mut converted = String::new();
                let mut had_early_flush = false;
                for c in core.chars() {
                    let res = probe.handle(HostEvent::Character(c));
                    for cmd in res.commands {
                        if let HostCommand::Insert(s) = cmd {
                            converted.push_str(&s);
                            had_early_flush = true;
                        }
                    }
                    if res.pass_through {
                        converted.push(c);
                        had_early_flush = true;
                    }
                }
                for cmd in probe.flush() {
                    if let HostCommand::Insert(s) = cmd {
                        converted.push_str(&s);
                    }
                }
                let accept = !had_early_flush
                    && (converted == core || spelling::is_valid_vietnamese_syllable(&converted));
                out.push_str(&leading);
                out.push_str(if accept { &converted } else { &core });
                out.push_str(&trailing);
            } else {
                for c in token.chars() {
                    let res = session.handle(HostEvent::Character(c));
                    apply(res.commands, &mut out);
                    if res.pass_through {
                        out.push(c);
                    }
                }
            }
        }
    }
    apply(session.flush(), &mut out);
    out
}

pub fn normalize_tone_style(text: &str, style: ToneStyle) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = normalize_nfc(text);
    let mut out = String::with_capacity(normalized.len());
    let mut word = String::new();
    for ch in normalized.chars() {
        if ch.is_alphabetic() {
            word.push(ch);
        } else {
            if !word.is_empty() {
                out.push_str(&spelling::normalize_tone_style(&word, style));
                word.clear();
            }
            out.push(ch);
        }
    }
    if !word.is_empty() {
        out.push_str(&spelling::normalize_tone_style(&word, style));
    }
    out
}

pub fn clean_document_formatting(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = auto_convert_to_unicode(text)
        .replace("\r\n", "\n")
        .replace('\r', "\n");

    let mut blocks: Vec<(String, bool)> = Vec::new();
    let mut current = String::new();
    let mut current_is_list = false;

    let flush = |current: &mut String, is_list: &mut bool, blocks: &mut Vec<(String, bool)>| {
        if !current.is_empty() {
            blocks.push((clean_punctuation_spacing(current), *is_list));
            current.clear();
            *is_list = false;
        }
    };

    for line in normalized.split('\n') {
        let trimmed = line.trim_matches(|c| c == ' ' || c == '\t');
        if trimmed.is_empty() {
            flush(&mut current, &mut current_is_list, &mut blocks);
            continue;
        }
        let line_is_list = is_list_line(trimmed);
        if current.is_empty() {
            current.push_str(trimmed);
            current_is_list = line_is_list;
        } else if line_is_list || ends_with_sentence_break(&current) {
            flush(&mut current, &mut current_is_list, &mut blocks);
            current.push_str(trimmed);
            current_is_list = line_is_list;
        } else {
            current.push(' ');
            current.push_str(trimmed);
        }
    }
    flush(&mut current, &mut current_is_list, &mut blocks);

    if blocks.is_empty() {
        return String::new();
    }
    let mut result = blocks[0].0.clone();
    for idx in 1..blocks.len() {
        let sep = if blocks[idx - 1].1 && blocks[idx].1 {
            "\n"
        } else {
            "\n\n"
        };
        result.push_str(sep);
        result.push_str(&blocks[idx].0);
    }
    result
}

pub fn make_url_slug(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let stripped = strip_vietnamese_accents(text).to_lowercase();
    let mut out = String::with_capacity(stripped.len());
    let mut last_was_hyphen = true;
    for ch in stripped.chars() {
        if ch.is_ascii_lowercase() || ch.is_ascii_digit() {
            out.push(ch);
            last_was_hyphen = false;
        } else if !last_was_hyphen {
            out.push('-');
            last_was_hyphen = true;
        }
    }
    if out.ends_with('-') {
        out.pop();
    }
    out
}

fn is_list_line(trimmed: &str) -> bool {
    if trimmed.starts_with("- ")
        || trimmed.starts_with("* ")
        || trimmed.starts_with("• ")
        || trimmed.starts_with("– ")
    {
        return true;
    }
    let bytes = trimmed.as_bytes();
    let mut idx = 0;
    while idx < bytes.len() && bytes[idx].is_ascii_digit() {
        idx += 1;
    }
    idx > 0
        && idx <= 3
        && idx + 1 < bytes.len()
        && matches!(bytes[idx], b'.' | b')')
        && bytes[idx + 1] == b' '
}

fn ends_with_sentence_break(line: &str) -> bool {
    matches!(line.chars().last(), Some('.' | '!' | '?' | ':' | '…'))
}

fn clean_punctuation_spacing(line: &str) -> String {
    let mut protected: Vec<String> = Vec::new();
    let mut chunk = String::new();
    for token in line.split(|c| c == ' ' || c == '\t').filter(|s| !s.is_empty()) {
        if token.contains("://") || token.contains('@') || token.to_lowercase().starts_with("www.") {
            if !chunk.is_empty() {
                protected.push(clean_prose_punctuation_spacing(&chunk));
                chunk.clear();
            }
            protected.push(token.to_string());
        } else {
            if !chunk.is_empty() {
                chunk.push(' ');
            }
            chunk.push_str(token);
        }
    }
    if !chunk.is_empty() {
        protected.push(clean_prose_punctuation_spacing(&chunk));
    }
    protected.join(" ")
}

fn clean_prose_punctuation_spacing(line: &str) -> String {
    let chars: Vec<char> = line.chars().collect();
    let mut out: Vec<char> = Vec::with_capacity(chars.len());
    let mut i = 0;
    while i < chars.len() {
        let ch = chars[i];
        if ch == ' ' || ch == '\t' {
            if let Some(&last) = out.last() {
                if last != ' ' && !matches!(last, '(' | '[' | '{' | '“' | '‘') {
                    out.push(' ');
                }
            }
            i += 1;
            continue;
        }
        if matches!(ch, ',' | '.' | '!' | '?' | ';' | ':' | ')' | ']' | '}' | '”' | '’') {
            while out.last() == Some(&' ') {
                out.pop();
            }
            out.push(ch);
            if matches!(ch, ',' | ';' | '!' | '?') && i + 1 < chars.len() && chars[i + 1].is_alphabetic() {
                out.push(' ');
            }
            i += 1;
            continue;
        }
        out.push(ch);
        i += 1;
    }
    if out.last() == Some(&' ') {
        out.pop();
    }
    out.into_iter().collect()
}
