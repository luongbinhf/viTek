//! Single-word Vietnamese syllable composer matching `Sources/VitekEngine/Composer.swift`.

use std::collections::HashSet;
use std::sync::LazyLock;

use crate::english_words::EnglishWords;
use crate::generated_data;
use crate::glyphs;
use crate::letter::{ascii, Form, Letter, Mark, Tone};
use crate::options::{EngineOptions, InputMethod, KeyAction};
use crate::orthography;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ComposerMode {
    Vietnamese,
    Literal,
    Restored,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FinishedWord {
    pub text: String,
    pub keys: String,
    pub vietnamese: Option<String>,
}

static TRANSPOSITION_PROTECTED: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::TRANSPOSITION_PROTECTED_ENGLISH
        .iter()
        .copied()
        .collect()
});

#[derive(Debug, Clone)]
pub struct Composer {
    pub options: EngineOptions,
    pub mode: ComposerMode,
    pub letters: Vec<Letter>,
    pub tone: Tone,
    pub keys: Vec<char>,
    text: Vec<char>,
    standalone_w: Option<usize>,
    quick_w_insertion: Option<usize>,
    quick_start_base: Option<u8>,
    did_explicit_undo: bool,
}

impl Composer {
    pub fn new(options: EngineOptions) -> Self {
        Self {
            options,
            mode: ComposerMode::Vietnamese,
            letters: Vec::new(),
            tone: Tone::Level,
            keys: Vec::new(),
            text: Vec::new(),
            standalone_w: None,
            quick_w_insertion: None,
            quick_start_base: None,
            did_explicit_undo: false,
        }
    }

    #[inline]
    pub fn is_empty(&self) -> bool {
        match self.mode {
            ComposerMode::Vietnamese => self.letters.is_empty(),
            ComposerMode::Literal => self.text.is_empty(),
            ComposerMode::Restored => self.keys.is_empty(),
        }
    }

    pub fn display(&self) -> String {
        match self.mode {
            ComposerMode::Vietnamese => self.render(&self.letters, self.tone),
            ComposerMode::Literal => self.text.iter().collect(),
            ComposerMode::Restored => self.keys.iter().collect(),
        }
    }

    pub fn type_char(&mut self, key: char) -> bool {
        match self.mode {
            ComposerMode::Restored => {
                if !Self::is_letter(key) {
                    return false;
                }
                self.keys.push(key);
                let _ = self.recover_transposition_if_needed();
                true
            }
            ComposerMode::Literal => {
                if !Self::is_letter(key) {
                    return false;
                }
                self.append_literal(key);
                let _ = self.recover_transposition_if_needed();
                true
            }
            ComposerMode::Vietnamese => self.type_vietnamese(key),
        }
    }

    pub fn keep_literal_appending(&mut self, key: char) {
        self.keys.push(key);
        self.keep_literal();
    }

    pub fn keep_literal(&mut self) {
        self.text = self.keys.clone();
        self.mode = ComposerMode::Literal;
    }

    #[inline]
    fn is_letter(key: char) -> bool {
        if key.is_ascii() {
            ascii::is_letter(key as u8)
        } else {
            glyphs::parse(key).is_some()
        }
    }

    fn type_vietnamese(&mut self, key: char) -> bool {
        if !key.is_ascii() {
            let Some((letter, tone)) = glyphs::parse(key) else {
                return false;
            };
            self.append(letter, key, tone);
            return true;
        }
        let byte = key as u8;
        if self.options.input_method == InputMethod::Telex {
            if self.options.quick_start_consonants && self.apply_quick_start_consonant(byte, key) {
                return true;
            }
            if self.options.quick_end_consonants && self.apply_quick_end_consonant(byte, key) {
                return true;
            }
        }
        if let Some(action) = self.options.input_method.action(byte, &self.options) {
            if self.apply(action, key) {
                return true;
            }
        }
        if !ascii::is_letter(byte) {
            return false;
        }
        self.append(
            Letter {
                form: Form::plain(ascii::lowercased(byte)),
                is_uppercase: ascii::is_uppercase(byte),
            },
            key,
            Tone::Level,
        );
        true
    }

    fn apply_quick_start_consonant(&mut self, byte: u8, key: char) -> bool {
        let lower = ascii::lowercased(byte);
        if let Some(base) = self.quick_start_base {
            if self.letters.len() == 2 && self.tone == Tone::Level && lower == base {
                self.letters.pop();
                self.quick_start_base = None;
                self.undo(key);
                return true;
            }
        }
        if self.letters.len() != 1
            || self.tone != Tone::Level
            || self.letters[0].form.mark != Mark::None
            || self.letters[0].form.base != lower
        {
            return false;
        }
        let second_base = match lower {
            b'c' | b'k' | b'p' | b't' => b'h',
            b'g' => b'i',
            b'n' => b'g',
            b'q' => b'u',
            _ => return false,
        };
        let second = Letter {
            form: Form::plain(second_base),
            is_uppercase: ascii::is_uppercase(byte),
        };
        let candidate = vec![self.letters[0], second];
        if !self.accept(candidate, self.tone, key) {
            return false;
        }
        self.quick_start_base = Some(lower);
        true
    }

    fn apply_quick_end_consonant(&mut self, byte: u8, key: char) -> bool {
        let run = self.vowels();
        if run.is_empty() || run.end != self.letters.len() {
            return false;
        }
        let pair = match ascii::lowercased(byte) {
            b'g' => (b'n', b'g'),
            b'h' => (b'n', b'h'),
            b'k' => (b'c', b'h'),
            _ => return false,
        };
        let upper = ascii::is_uppercase(byte);
        let mut candidate = self.letters.clone();
        candidate.push(Letter {
            form: Form::plain(pair.0),
            is_uppercase: upper,
        });
        candidate.push(Letter {
            form: Form::plain(pair.1),
            is_uppercase: upper,
        });
        if !orthography::is_plausible_prefix_letters(&candidate, self.tone) {
            return false;
        }
        self.letters = candidate;
        self.keys.push(key);
        true
    }

    fn apply(&mut self, action: KeyAction, key: char) -> bool {
        match action {
            KeyAction::Tone(new_tone) => self.apply_tone(new_tone, key),
            KeyAction::ClearTone => {
                if self.tone == Tone::Level {
                    return false;
                }
                self.tone = Tone::Level;
                self.keys.push(key);
                true
            }
            KeyAction::Circumflex(vowel) => self.apply_circumflex(vowel, key),
            KeyAction::Horn => self.apply_horn_or_breve(true, false, key),
            KeyAction::Breve => self.apply_horn_or_breve(false, true, key),
            KeyAction::HornOrBreve => {
                if self.options.quick_telex_w && self.apply_quick_telex_w(key) {
                    return true;
                }
                self.apply_horn_or_breve(true, true, key)
            }
            KeyAction::Stroke => self.apply_stroke(key),
            KeyAction::Insert(letter) => {
                let mut candidate = self.letters.clone();
                candidate.push(letter);
                self.accept(candidate, self.tone, key)
            }
        }
    }

    fn vowels(&self) -> std::ops::Range<usize> {
        orthography::segments_letters(&self.letters).vowels()
    }

    fn apply_tone(&mut self, new_tone: Tone, key: char) -> bool {
        if self.vowels().is_empty() {
            return false;
        }
        if self.tone == new_tone {
            self.tone = Tone::Level;
            self.undo(key);
            return true;
        }
        let candidate = self.letters.clone();
        self.accept(candidate, new_tone, key)
    }

    fn apply_circumflex(&mut self, vowel: Option<u8>, key: char) -> bool {
        let run = self.vowels();
        let targets = |form: Form| form.accepts(Mark::Circumflex) && (vowel.is_none() || Some(form.base) == vowel);

        for index in run.clone().rev() {
            if targets(self.letters[index].form) && self.letters[index].form.mark != Mark::Circumflex {
                let mut candidate = self.letters.clone();
                candidate[index].form.mark = Mark::Circumflex;
                // Transitioning `ươ` + `o`/`6` -> `uô` (`tương` + `o` -> `tuông`).
                if candidate[index].form.base == ascii::O
                    && index > run.start
                    && candidate[index - 1].form == Form::new(ascii::U, Mark::Horn)
                {
                    candidate[index - 1].form.mark = Mark::None;
                }
                if self.accept(candidate, self.tone, key) {
                    return true;
                }
            }
        }
        if let Some(index) = run
            .rev()
            .find(|&i| targets(self.letters[i].form) && self.letters[i].form.mark == Mark::Circumflex)
        {
            self.letters[index].form.mark = Mark::None;
            self.undo(key);
            return true;
        }
        false
    }

    fn apply_quick_telex_w(&mut self, key: char) -> bool {
        let run = self.vowels();
        if run.is_empty() {
            return false;
        }
        let first = run.start;
        let base_index = if self.letters[first].form == Form::plain(ascii::I)
            || self.letters[first].form == Form::plain(ascii::Y)
        {
            first
        } else if run.len() >= 2
            && self.letters[first].form == Form::plain(ascii::U)
            && self.letters[first + 1].form == Form::plain(ascii::Y)
        {
            first + 1
        } else {
            return false;
        };
        let tail_count = run.end - base_index;
        if tail_count == 1 {
            let index = run.end;
            let mut candidate = self.letters.clone();
            candidate.insert(
                index,
                Letter {
                    form: Form::new(ascii::E, Mark::Circumflex),
                    is_uppercase: self.letters[base_index].is_uppercase,
                },
            );
            if !self.accept(candidate, self.tone, key) {
                return false;
            }
            self.quick_w_insertion = Some(index);
            return true;
        }
        if tail_count != 2 || self.letters[base_index + 1].form.base != ascii::E {
            return false;
        }
        let index = base_index + 1;
        if self.letters[index].form.mark == Mark::Circumflex {
            if self.quick_w_insertion == Some(index) {
                self.letters.remove(index);
            } else {
                self.letters[index].form.mark = Mark::None;
            }
            self.undo(key);
            return true;
        }
        if self.letters[index].form.mark != Mark::None {
            return false;
        }
        let mut candidate = self.letters.clone();
        candidate[index].form.mark = Mark::Circumflex;
        self.accept(candidate, self.tone, key)
    }

    fn apply_horn_or_breve(&mut self, horn: bool, breve: bool, key: char) -> bool {
        let run = self.vowels();
        if horn && run.len() >= 2 {
            if let Some(u) = (run.start..run.end - 1)
                .find(|&i| self.letters[i].form.base == ascii::U && self.letters[i + 1].form.base == ascii::O)
            {
                let m0 = self.letters[u].form.mark;
                let m1 = self.letters[u + 1].form.mark;
                if matches!(m0, Mark::None | Mark::Horn)
                    && matches!(m1, Mark::None | Mark::Horn | Mark::Circumflex)
                    && (m0, m1) != (Mark::Horn, Mark::Horn)
                {
                    let mut candidate = self.letters.clone();
                    candidate[u].form.mark = Mark::Horn;
                    candidate[u + 1].form.mark = Mark::Horn;
                    if self.accept(candidate, self.tone, key) {
                        return true;
                    }
                }
            }
        }
        for index in run.clone().rev() {
            let form = self.letters[index].form;
            let mark = match form.base {
                ascii::A if breve => Mark::Breve,
                ascii::O | ascii::U if horn => Mark::Horn,
                _ => continue,
            };
            if form.mark == mark {
                continue;
            }
            let mut candidate = self.letters.clone();
            candidate[index].form.mark = mark;
            if self.accept(candidate, self.tone, key) {
                return true;
            }
        }

        if let Some(inserted) = self.standalone_w {
            if inserted < self.letters.len()
                && self.letters[inserted].form == Form::new(ascii::U, Mark::Horn)
            {
                self.letters.remove(inserted);
                self.undo(key);
                return true;
            }
        }
        let undoable = |m: Mark| (horn && m == Mark::Horn) || (breve && m == Mark::Breve);
        if run.clone().any(|i| undoable(self.letters[i].form.mark)) {
            for index in run {
                if undoable(self.letters[index].form.mark) {
                    self.letters[index].form.mark = Mark::None;
                }
            }
            self.undo(key);
            return true;
        }
        if horn && breve && self.options.standalone_w {
            let mut candidate = self.letters.clone();
            candidate.push(Letter {
                form: Form::new(ascii::U, Mark::Horn),
                is_uppercase: key.is_uppercase(),
            });
            if self.accept(candidate, self.tone, key) {
                self.standalone_w = Some(self.letters.len() - 1);
                return true;
            }
        }
        false
    }

    fn apply_stroke(&mut self, key: char) -> bool {
        let Some(first) = self.letters.first() else {
            return false;
        };
        if first.form.base != ascii::D {
            return false;
        }
        if first.form.mark == Mark::Stroke {
            self.letters[0].form.mark = Mark::None;
            self.undo(key);
            return true;
        }
        let mut candidate = self.letters.clone();
        candidate[0].form.mark = Mark::Stroke;
        self.accept(candidate, self.tone, key)
    }

    fn accept(&mut self, candidate: Vec<Letter>, candidate_tone: Tone, key: char) -> bool {
        if self.options.spell_check && !orthography::is_plausible_prefix_letters(&candidate, candidate_tone) {
            return false;
        }
        self.letters = candidate;
        self.tone = candidate_tone;
        self.keys.push(key);
        true
    }

    fn undo(&mut self, key: char) {
        self.text = self.render(&self.letters, self.tone).chars().collect();
        self.mode = ComposerMode::Literal;
        self.did_explicit_undo = true;
        self.standalone_w = None;
        self.quick_w_insertion = None;
        self.quick_start_base = None;
        self.append_literal(key);
    }

    fn append_literal(&mut self, key: char) {
        self.keys.push(key);
        self.text.push(key);
        if self.text.len() < self.keys.len()
            && self.options.keep_english_words
            && self.options.input_method == InputMethod::Telex
            && EnglishWords::keeps_repeated_tone_key(&self.keys)
        {
            self.text = self.keys.clone();
        }
    }

    fn append(&mut self, letter: Letter, key: char, glyph_tone: Tone) {
        self.letters.push(letter);
        if glyph_tone != Tone::Level && self.tone == Tone::Level {
            self.tone = glyph_tone;
        }
        self.keys.push(key);
        if !self.options.spell_check || orthography::is_plausible_prefix_letters(&self.letters, self.tone) {
            return;
        }
        let shown = self.render(&self.letters, self.tone);
        let raw: String = self.keys.iter().collect();
        if self.options.restore_invalid_words && shown != raw && self.letters.iter().any(|l| l.is_vowel()) {
            self.mode = ComposerMode::Restored;
        } else {
            self.text = shown.chars().collect();
            self.mode = ComposerMode::Literal;
        }
        self.standalone_w = None;
        self.quick_w_insertion = None;
        self.quick_start_base = None;
        let _ = self.recover_transposition_if_needed();
    }

    fn recover_transposition_if_needed(&mut self) -> bool {
        if !self.options.spell_check
            || !self.options.smart_typo_recovery
            || self.options.input_method != InputMethod::Telex
            || self.did_explicit_undo
            || !(4..=10).contains(&self.keys.len())
        {
            return false;
        }
        let Some(raw_lower) = ascii::lowercased_chars(&self.keys, 10) else {
            return false;
        };
        if TRANSPOSITION_PROTECTED.contains(raw_lower.as_str())
            || EnglishWords::contains_static(raw_lower.as_str())
        {
            return false;
        }

        let mut candidates: Vec<Vec<char>> = Vec::new();
        let count = self.keys.len();
        for i in 1..(count - 1) {
            let c0 = self.keys[i];
            let c1 = self.keys[i + 1];
            if !c0.is_ascii() || !c1.is_ascii() {
                return false;
            }
            let a = ascii::lowercased(c0 as u8);
            let b = ascii::lowercased(c1 as u8);

            let is_coda_swap = (a == b'g' && b == b'n')
                || (a == b'h' && b == b'n')
                || (a == b'h' && b == b'c');
            if is_coda_swap {
                let mut swapped = self.keys.clone();
                swapped.swap(i, i + 1);
                candidates.push(swapped);
            }

            if a == b'i' && b == b'o' && self.keys[i - 1].is_ascii() {
                let prev = ascii::lowercased(self.keys[i - 1] as u8);
                if prev == b'u' {
                    let mut swapped = self.keys.clone();
                    swapped.swap(i, i + 1);
                    candidates.push(swapped);
                } else if prev == b'w' && i >= 2 && self.keys[i - 2].is_ascii() {
                    let prev2 = ascii::lowercased(self.keys[i - 2] as u8);
                    if prev2 == b'u' {
                        let mut reordered = self.keys.clone();
                        let w_char = self.keys[i - 1];
                        reordered[i - 1] = self.keys[i + 1];
                        reordered[i] = self.keys[i];
                        reordered[i + 1] = w_char;
                        candidates.push(reordered);
                    }
                }
            }
        }

        if candidates.is_empty() {
            return false;
        }
        let mut probe_options = self.options.clone();
        probe_options.smart_typo_recovery = false;
        let original_keys = self.keys.clone();

        for seq in candidates {
            let mut probe = Composer::new(probe_options.clone());
            let mut all_accepted = true;
            for ch in seq {
                if !probe.type_char(ch) {
                    all_accepted = false;
                    break;
                }
            }
            if !all_accepted || probe.mode != ComposerMode::Vietnamese {
                continue;
            }
            let has_diacritic = probe.tone != Tone::Level
                || probe.letters.iter().any(|l| l.form.mark != Mark::None);
            if !has_diacritic {
                continue;
            }
            let mut check_letters = probe.letters.clone();
            Self::write_open_uo(&mut check_letters);
            if !orthography::is_complete_letters(&check_letters, probe.tone) {
                continue;
            }

            self.mode = ComposerMode::Vietnamese;
            self.letters = probe.letters;
            self.tone = probe.tone;
            self.standalone_w = probe.standalone_w;
            self.quick_w_insertion = probe.quick_w_insertion;
            self.quick_start_base = probe.quick_start_base;
            self.keys = original_keys;
            self.text.clear();
            return true;
        }
        false
    }

    pub fn resume(&mut self, word: &str) -> bool {
        if !self.is_empty() || word.is_empty() {
            return false;
        }
        for ch in word.chars() {
            if ch.is_ascii() && ascii::is_letter(ch as u8) {
                let b = ch as u8;
                self.append(
                    Letter {
                        form: Form::plain(ascii::lowercased(b)),
                        is_uppercase: ascii::is_uppercase(b),
                    },
                    ch,
                    Tone::Level,
                );
            } else if let Some((letter, tone)) = glyphs::parse(ch) {
                self.append(letter, ch, tone);
            } else {
                *self = Composer::new(self.options.clone());
                return false;
            }
        }
        if self.mode != ComposerMode::Vietnamese || self.display() != word {
            *self = Composer::new(self.options.clone());
            return false;
        }
        true
    }

    pub fn delete_backward(&mut self) -> bool {
        match self.mode {
            ComposerMode::Restored => {
                if self.keys.is_empty() {
                    return false;
                }
                let remaining: Vec<char> = self.keys[..self.keys.len() - 1].to_vec();
                *self = Composer::new(self.options.clone());
                for key in remaining {
                    let _ = self.type_char(key);
                }
                true
            }
            ComposerMode::Literal => {
                if self.text.is_empty() {
                    return false;
                }
                self.text.pop();
                self.keys = self.text.clone();
                if self.text.is_empty() {
                    *self = Composer::new(self.options.clone());
                }
                true
            }
            ComposerMode::Vietnamese => {
                if self.letters.is_empty() {
                    return false;
                }
                let tone_idx = if self.tone == Tone::Level {
                    None
                } else {
                    orthography::tone_index_letters(&self.letters, self.options.tone_style)
                };
                self.letters.pop();
                if tone_idx == Some(self.letters.len())
                    || !self.letters.iter().any(|l| l.is_vowel())
                {
                    self.tone = Tone::Level;
                }
                if let Some(inserted) = self.standalone_w {
                    if inserted >= self.letters.len() {
                        self.standalone_w = None;
                    }
                }
                if let Some(inserted) = self.quick_w_insertion {
                    if inserted >= self.letters.len() {
                        self.quick_w_insertion = None;
                    }
                }
                if self.letters.len() < 2 {
                    self.quick_start_base = None;
                }
                self.keys = self.render(&self.letters, self.tone).chars().collect();
                if self.letters.is_empty() {
                    *self = Composer::new(self.options.clone());
                }
                true
            }
        }
    }

    pub fn finish(&mut self) -> Option<FinishedWord> {
        let old = std::mem::replace(self, Composer::new(self.options.clone()));
        match old.mode {
            ComposerMode::Restored => {
                let typed: String = old.keys.into_iter().collect();
                Some(FinishedWord {
                    text: typed.clone(),
                    keys: typed,
                    vietnamese: None,
                })
            }
            ComposerMode::Literal => Some(FinishedWord {
                text: old.text.into_iter().collect(),
                keys: old.keys.into_iter().collect(),
                vietnamese: None,
            }),
            ComposerMode::Vietnamese => {
                if old.letters.is_empty() {
                    return None;
                }
                let mut final_letters = old.letters.clone();
                Self::write_open_uo(&mut final_letters);
                let rendered = old.render(&final_letters, old.tone);
                let typed: String = old.keys.iter().collect();
                let is_word = orthography::is_complete_letters(&final_letters, old.tone);
                let keep = is_word
                    || rendered == typed
                    || !final_letters.iter().any(|l| l.is_vowel());
                let restore = old.options.spell_check && old.options.restore_invalid_words && !keep;
                Some(FinishedWord {
                    text: if restore { typed.clone() } else { rendered.clone() },
                    keys: typed,
                    vietnamese: if is_word { Some(rendered) } else { None },
                })
            }
        }
    }

    fn write_open_uo(letters: &mut [Letter]) {
        let parts = orthography::segments_letters(letters);
        let run = parts.vowels();
        if run.len() == 2
            && parts.vowel_end == letters.len()
            && letters[run.start].form == Form::new(ascii::U, Mark::Horn)
            && letters[run.start + 1].form == Form::new(ascii::O, Mark::Horn)
        {
            letters[run.start].form.mark = Mark::None;
        }
    }

    fn render(&self, letters: &[Letter], tone: Tone) -> String {
        let tone_idx = if tone == Tone::Level {
            None
        } else {
            orthography::tone_index_letters(letters, self.options.tone_style)
        };
        let mut result = String::with_capacity(letters.len() * 2);
        for (idx, &letter) in letters.iter().enumerate() {
            let t = if Some(idx) == tone_idx {
                tone
            } else {
                Tone::Level
            };
            result.push(glyphs::character(letter, t));
        }
        result
    }
}
