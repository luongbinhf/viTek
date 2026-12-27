//! Public single-field Vietnamese input engine matching `Sources/VitekEngine/VitekEngine.swift`.

use crate::composer::{Composer, ComposerMode, FinishedWord};
use crate::english_words::{EnglishWords, TypingEvidence, TypingHabits};
use crate::glyphs;
use crate::letter::ascii;
use crate::options::{EngineOptions, InputMethod};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum ContextLanguageHint {
    Automatic = 0,
    Vietnamese = 1,
    English = 2,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Language {
    English,
    Vietnamese,
}

#[derive(Debug, Clone)]
pub struct VitekEngine {
    options: EngineOptions,
    pub habits: TypingHabits,
    pub context_hint: ContextLanguageHint,
    evidence: Option<TypingEvidence>,
    previous_language: Option<Language>,
    composer: Composer,
}

impl Default for VitekEngine {
    fn default() -> Self {
        Self::new(EngineOptions::default())
    }
}

impl VitekEngine {
    pub fn new(options: EngineOptions) -> Self {
        let composer = Composer::new(options.clone());
        Self {
            options,
            habits: TypingHabits::default(),
            context_hint: ContextLanguageHint::Automatic,
            evidence: None,
            previous_language: None,
            composer,
        }
    }

    pub fn options(&self) -> &EngineOptions {
        &self.options
    }

    pub fn set_options(&mut self, options: EngineOptions) {
        self.composer.options = options.clone();
        self.options = options;
    }

    pub fn take_typing_evidence(&mut self) -> Option<TypingEvidence> {
        self.evidence.take()
    }

    pub fn composition(&self) -> String {
        if self.prefers_literal_reading() {
            self.composer.keys.iter().collect()
        } else {
            self.composer.display()
        }
    }

    pub fn raw_keys(&self) -> String {
        self.composer.keys.iter().collect()
    }

    pub fn restore_raw_keys(&mut self) -> Option<String> {
        if self.composer.is_empty() {
            return None;
        }
        let raw = self.raw_keys();
        self.reset();
        Some(raw)
    }

    fn prefers_quick_english_reading(&self) -> bool {
        self.options.quick_telex_w
            && self.options.keep_english_words
            && self.composer.options.input_method == InputMethod::Telex
            && self.composer.mode == ComposerMode::Vietnamese
            && self.composer.keys.len() == 4
            && ascii::lowercased_chars(&self.composer.keys, 4).as_deref() == Some("view")
    }

    fn prefers_literal_reading(&self) -> bool {
        if self.prefers_quick_english_reading() {
            return true;
        }
        if self.options.keep_english_words && !self.options.custom_english_words.is_empty() {
            let lower = ascii::lowercased_chars(&self.composer.keys, 64)
                .unwrap_or_else(|| self.raw_keys().to_lowercase());
            if self.options.custom_english_words.contains(&lower) {
                return true;
            }
        }
        let automatic = self.options.automatically_detects_method;
        if !(automatic
            || self.previous_language == Some(Language::English)
            || self.context_hint == ContextLanguageHint::English)
            || self.composer.keys.len() > 7
        {
            return false;
        }
        if automatic && TypingHabits::resembles_cell_reference(&self.composer.keys) {
            return self.habits.vni_score <= 0;
        }
        if !self.options.keep_english_words || self.composer.options.input_method != InputMethod::Telex {
            return false;
        }
        let Some(keys) = ascii::lowercased_chars(&self.composer.keys, 7) else {
            return false;
        };
        if automatic && TypingHabits::is_english_cue(&keys) {
            return true;
        }
        if TypingHabits::is_code_switch_ambiguous(&keys) {
            return match self.previous_language {
                Some(lang) => lang == Language::English,
                None => self.context_hint == ContextLanguageHint::English,
            };
        }
        if !TypingHabits::is_ambiguous(&keys) {
            return false;
        }
        if let Some(lang) = self.previous_language {
            return lang == Language::English;
        }
        if self.context_hint == ContextLanguageHint::English {
            return true;
        }
        if self.context_hint == ContextLanguageHint::Vietnamese {
            return false;
        }
        self.habits.telex_score <= 0 && !TypingHabits::needs_english_context(&keys)
    }

    pub fn follow_space(&mut self, text: &str, source: &FinishedWord) {
        if !self.options.keep_english_words {
            return;
        }
        if !text.bytes().all(ascii::is_letter) {
            if text.chars().all(|c| c.is_alphabetic())
                && text.chars().any(|c| !c.is_ascii() && glyphs::parse(c).is_some())
            {
                self.previous_language = Some(Language::Vietnamese);
            }
            return;
        }

        let lower = text.to_lowercase();
        if TypingHabits::is_vietnamese_cue(&lower) {
            self.previous_language = Some(Language::Vietnamese);
        } else if text == "I"
            || TypingHabits::is_english_cue(&lower)
            || TypingHabits::is_ambiguous(&lower)
            || EnglishWords::contains_static(&lower)
        {
            self.previous_language = Some(Language::English);
        } else if text == source.keys && text.len() > 1 && source.vietnamese.is_none() {
            self.previous_language = Some(Language::English);
        }
    }

    pub fn is_composing(&self) -> bool {
        !self.composer.is_empty()
    }

    pub fn type_char(&mut self, key: char) -> bool {
        if self.prefers_quick_english_reading()
            && key.is_alphabetic()
            && key.to_ascii_lowercase() != 'w'
        {
            self.composer.keep_literal();
        }
        if self.options.automatically_detects_method
            && key.is_ascii_digit()
            && !self.composer.is_empty()
        {
            if self.composer.options.input_method == InputMethod::Telex
                && matches!(
                    self.composer.mode,
                    ComposerMode::Vietnamese | ComposerMode::Literal
                )
                && self.composer.keys.len() <= 32
                && self.composer.keys.iter().all(|c| c.is_alphabetic())
            {
                let mut vni = self.options.clone();
                vni.input_method = InputMethod::Vni;
                let mut candidate = Composer::new(vni);
                for &letter in &self.composer.keys {
                    let _ = candidate.type_char(letter);
                }
                if candidate.type_char(key) {
                    self.composer = candidate;
                    return true;
                }
            } else if self.composer.options.input_method == InputMethod::Vni {
                let prev_is_tone = self
                    .composer
                    .keys
                    .last()
                    .map(|c| matches!(c, '1' | '2' | '3' | '4' | '5'))
                    .unwrap_or(false);
                let cur_is_tone = matches!(key, '1' | '2' | '3' | '4' | '5');
                if !(prev_is_tone && cur_is_tone) && self.composer.type_char(key) {
                    return true;
                }
            }
            self.composer.keep_literal_appending(key);
            return true;
        }
        self.composer.type_char(key)
    }

    pub fn delete_backward(&mut self) -> bool {
        if !self.is_composing() {
            self.previous_language = None;
        }
        if self.prefers_literal_reading() {
            let remaining: Vec<char> = self.composer.keys[..self.composer.keys.len() - 1].to_vec();
            self.composer = Composer::new(self.options.clone());
            for &key in &remaining {
                let _ = self.composer.type_char(key);
            }
            let remaining_str: String = remaining.into_iter().collect();
            if self.composition() != remaining_str {
                self.composer.keep_literal();
            }
            return true;
        }
        let deleted = self.composer.delete_backward();
        if self.composer.is_empty() {
            self.composer.options = self.options.clone();
        }
        deleted
    }

    pub fn finish(&mut self) -> Option<FinishedWord> {
        let method = self.composer.options.input_method;
        let keep_literal = self.prefers_literal_reading();
        self.previous_language = None;
        let cell_ref = self.options.automatically_detects_method
            && TypingHabits::resembles_cell_reference(&self.composer.keys);
        let mut word = self.composer.finish()?;
        self.composer.options = self.options.clone();
        if keep_literal {
            word.text = word.keys.clone();
        }
        if self.options.automatically_detects_method {
            let keys = word.keys.to_lowercase();
            self.evidence = None;
            if !cell_ref
                && !TypingHabits::is_ambiguous(&keys)
                && !TypingHabits::is_code_switch_ambiguous(&keys)
            {
                if EnglishWords::contains_static(&keys) || TypingHabits::is_english_cue(&keys) {
                    self.evidence = Some(TypingEvidence::English);
                } else if word.vietnamese.as_deref() == Some(word.text.as_str())
                    && word.text != word.keys
                    && word.keys.is_ascii()
                {
                    self.evidence = Some(if method == InputMethod::Telex {
                        TypingEvidence::Telex
                    } else {
                        TypingEvidence::Vni
                    });
                }
            }
            if let Some(ev) = self.evidence {
                self.habits.observe(ev);
            }
        }
        if word.text != word.keys {
            let lower = word.keys.to_lowercase();
            if EnglishWords::keeps_keys(&word.keys, &self.options)
                || (self.options.keep_english_words
                    && (self.options.custom_english_words.contains(&lower)
                        || Self::resembles_camel_case(&word.keys)))
            {
                word.text = word.keys.clone();
            }
        }
        Some(word)
    }

    fn resembles_camel_case(keys: &str) -> bool {
        let bytes = keys.as_bytes();
        if bytes.len() < 3 {
            return false;
        }
        let mut prev = bytes[0];
        for i in 1..bytes.len() {
            let curr = bytes[i];
            if prev.is_ascii_lowercase() && curr.is_ascii_uppercase() {
                let curr_lower = curr.wrapping_add(32);
                if prev != curr_lower {
                    let is_telex_modifier = matches!(
                        curr_lower,
                        b's' | b'f' | b'r' | b'x' | b'j' | b'z' | b'w' | b'a' | b'e' | b'o' | b'd'
                    );
                    if !is_telex_modifier || i + 1 < bytes.len() {
                        return true;
                    }
                }
            }
            prev = curr;
        }
        false
    }

    pub fn resume(&mut self, word: &str) -> bool {
        if !self.composer.resume(word) {
            return false;
        }
        self.previous_language = None;
        true
    }

    pub fn reset(&mut self) {
        self.previous_language = None;
        self.composer = Composer::new(self.options.clone());
    }
}
