//! Accent-folding prefix comparison, syllable validation, and tone-style normalization.

use crate::engine::VitekEngine;
use crate::glyphs;
use crate::letter::{ascii, Form, Letter, Mark, Tone};
use crate::options::{EngineOptions, ToneStyle};
use crate::orthography;

#[inline]
fn parse_char(ch: char) -> Option<(Form, Tone)> {
    if ch.is_ascii() {
        let b = ch as u8;
        if ascii::is_letter(b) {
            return Some((Form::plain(ascii::lowercased(b)), Tone::Level));
        }
        return None;
    }
    glyphs::parse(ch).map(|(l, t)| (l.form, t))
}

pub fn lookup_key(text: &str) -> String {
    if text.is_ascii() {
        if !text.bytes().any(|b| b.is_ascii_uppercase()) {
            return text.to_string();
        }
        return text.to_ascii_lowercase();
    }
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        if let Some((form, _)) = parse_char(ch) {
            out.push(form.base as char);
        } else if ch.is_ascii() {
            out.push(ascii::lowercased(ch as u8) as char);
        } else {
            for lc in ch.to_lowercase() {
                out.push(lc);
            }
        }
    }
    out
}

pub fn word_continues(word: &str, prefix: &str) -> bool {
    let mut w_iter = word.chars();
    for t in prefix.chars() {
        let Some(c) = w_iter.next() else {
            return false;
        };
        if t.is_ascii() && c.is_ascii() {
            if ascii::lowercased(t as u8) != ascii::lowercased(c as u8) {
                return false;
            }
        } else if let (Some(tl), Some(cl)) = (parse_char(t), parse_char(c)) {
            if tl.0.base != cl.0.base {
                return false;
            }
            if tl.0.mark != Mark::None && tl.0.mark != cl.0.mark {
                return false;
            }
            if tl.1 != Tone::Level && tl.1 != cl.1 {
                return false;
            }
        } else if t.to_lowercase().ne(c.to_lowercase()) {
            return false;
        }
    }
    true
}

pub fn is_valid_vietnamese_syllable(word: &str) -> bool {
    if word.is_empty() || word.len() > 28 {
        return false;
    }
    let mut forms_buf = Vec::with_capacity(7);
    let mut tone = Tone::Level;
    for ch in word.chars() {
        if forms_buf.len() >= 7 {
            return false;
        }
        let Some((form, ch_tone)) = parse_char(ch) else {
            return false;
        };
        if ch_tone != Tone::Level {
            if tone != Tone::Level {
                return false;
            }
            tone = ch_tone;
        }
        forms_buf.push(form);
    }
    orthography::is_complete_forms(&forms_buf, tone)
}

pub fn normalize_tone_style(word: &str, style: ToneStyle) -> String {
    if word.is_empty() {
        return String::new();
    }
    let mut letters = Vec::with_capacity(word.len());
    let mut tone = Tone::Level;
    for ch in word.chars() {
        if ch.is_ascii() && ascii::is_letter(ch as u8) {
            let b = ch as u8;
            letters.push(Letter {
                form: Form::plain(ascii::lowercased(b)),
                is_uppercase: ascii::is_uppercase(b),
            });
        } else if let Some((letter, ch_tone)) = glyphs::parse(ch) {
            if ch_tone != Tone::Level {
                if tone != Tone::Level {
                    return word.to_string();
                }
                tone = ch_tone;
            }
            letters.push(letter);
        } else {
            return word.to_string();
        }
    }
    if tone == Tone::Level || !orthography::is_complete_letters(&letters, tone) {
        return word.to_string();
    }
    let Some(tone_idx) = orthography::tone_index_letters(&letters, style) else {
        return word.to_string();
    };
    let mut result = String::with_capacity(word.len());
    for (idx, &letter) in letters.iter().enumerate() {
        result.push(glyphs::character(
            letter,
            if idx == tone_idx { tone } else { Tone::Level },
        ));
    }
    result
}

#[allow(dead_code)]
pub fn is_collision_prone_abbreviation(ascii_word: &str) -> bool {
    if ascii_word.is_empty() {
        return true;
    }
    let mut forms_buf = Vec::with_capacity(ascii_word.len());
    for &b in ascii_word.as_bytes() {
        if !ascii::is_letter(b) {
            return true;
        }
        forms_buf.push(Form::plain(ascii::lowercased(b)));
    }
    if orthography::is_complete_forms(&forms_buf, Tone::Level) {
        return true;
    }
    let lower = ascii_word.to_ascii_lowercase();
    let mut engine = VitekEngine::new(EngineOptions::default());
    for ch in lower.chars() {
        let _ = engine.type_char(ch);
    }
    let committed = engine.finish().map(|w| w.text).unwrap_or_else(|| lower.clone());
    committed != lower
}
