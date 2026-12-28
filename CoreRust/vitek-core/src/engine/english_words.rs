//! English protection wordlists and bounded per-app typing habits.

use std::collections::HashSet;
use std::sync::LazyLock;

use crate::generated_data;
use crate::letter::ascii;
use crate::options::{EngineOptions, InputMethod};

pub struct EnglishWords;

static REPEATED_WORDS: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::REPEATED_TONE_KEY_WORDS
        .iter()
        .copied()
        .collect()
});

static LONGEST_REPEATED: LazyLock<usize> = LazyLock::new(|| {
    generated_data::REPEATED_TONE_KEY_WORDS
        .iter()
        .map(|s| s.len())
        .max()
        .unwrap_or(0)
});

static ALL_WORDS: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    let mut set: HashSet<&'static str> = generated_data::ENGLISH_WORD_LIST.iter().copied().collect();
    for &w in generated_data::REPEATED_TONE_KEY_WORDS {
        set.insert(w);
    }
    set
});

impl EnglishWords {
    pub fn contains_static(lower: &str) -> bool {
        ALL_WORDS.contains(lower)
    }

    pub fn contains(word: &str) -> bool {
        ALL_WORDS.contains(word.to_lowercase().as_str())
    }

    pub fn keeps_repeated_tone_key(keys: &[char]) -> bool {
        let Some(lower) = ascii::lowercased_chars(keys, *LONGEST_REPEATED) else {
            return false;
        };
        REPEATED_WORDS.contains(lower.as_str())
    }

    pub fn keeps_keys(keys: &str, options: &EngineOptions) -> bool {
        if !options.keep_english_words || options.input_method != InputMethod::Telex {
            return false;
        }
        let Some(&last) = keys.as_bytes().last() else {
            return false;
        };
        if options.input_method.action(last, options).is_some() {
            return false;
        }
        ALL_WORDS.contains(keys.to_lowercase().as_str())
    }
}

pub struct CommonEnglishWords;

static COMMON_WORDS: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::COMMON_ENGLISH_WORDS.iter().copied().collect()
});

impl CommonEnglishWords {
    pub fn contains(lowercased_word: &str) -> bool {
        if EnglishWords::contains_static(lowercased_word) || COMMON_WORDS.contains(lowercased_word) {
            return true;
        }
        let len = lowercased_word.chars().count();
        if len < 4 {
            return false;
        }
        if let Some(stem) = lowercased_word.strip_suffix('s') {
            if EnglishWords::contains_static(stem) || COMMON_WORDS.contains(stem) {
                return true;
            }
        }
        if len >= 5 {
            if let Some(stem) = lowercased_word.strip_suffix("es") {
                if EnglishWords::contains_static(stem) || COMMON_WORDS.contains(stem) {
                    return true;
                }
            }
            if let Some(stem1) = lowercased_word.strip_suffix("ed") {
                let stem2 = &lowercased_word[..lowercased_word.len() - 1];
                if COMMON_WORDS.contains(stem1)
                    || COMMON_WORDS.contains(stem2)
                    || EnglishWords::contains_static(stem1)
                    || EnglishWords::contains_static(stem2)
                {
                    return true;
                }
            }
        }
        if len >= 6 {
            if let Some(stem1) = lowercased_word.strip_suffix("ing") {
                let stem2 = format!("{stem1}e");
                if COMMON_WORDS.contains(stem1)
                    || COMMON_WORDS.contains(stem2.as_str())
                    || EnglishWords::contains_static(stem1)
                    || EnglishWords::contains_static(stem2.as_str())
                {
                    return true;
                }
            }
        }
        false
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TypingEvidence {
    Telex,
    Vni,
    English,
}

static NEEDS_ENGLISH_CONTEXT: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::NEEDS_ENGLISH_CONTEXT.iter().copied().collect()
});
static VIETNAMESE_CUES: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::VIETNAMESE_CUES.iter().copied().collect()
});
static AMBIGUOUS: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::AMBIGUOUS.iter().copied().collect()
});
static CODE_SWITCH_AMBIGUOUS: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::CODE_SWITCH_AMBIGUOUS.iter().copied().collect()
});
static ENGLISH_CUES: LazyLock<HashSet<&'static str>> = LazyLock::new(|| {
    generated_data::ENGLISH_CUES.iter().copied().collect()
});

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct TypingHabits {
    pub telex_score: i32,
    pub vni_score: i32,
}

impl TypingHabits {
    pub fn observe(&mut self, evidence: TypingEvidence) {
        self.telex_score = (self.telex_score + if evidence == TypingEvidence::Telex { 1 } else { -1 }).clamp(-3, 3);
        self.vni_score = (self.vni_score + if evidence == TypingEvidence::Vni { 1 } else { -1 }).clamp(-3, 3);
    }

    pub fn needs_english_context(key: &str) -> bool {
        NEEDS_ENGLISH_CONTEXT.contains(key)
    }

    pub fn is_vietnamese_cue(key: &str) -> bool {
        VIETNAMESE_CUES.contains(key)
    }

    pub fn is_ambiguous(key: &str) -> bool {
        AMBIGUOUS.contains(key)
    }

    pub fn is_code_switch_ambiguous(key: &str) -> bool {
        CODE_SWITCH_AMBIGUOUS.contains(key)
    }

    pub fn is_english_cue(key: &str) -> bool {
        ENGLISH_CUES.contains(key)
    }

    pub fn resembles_cell_reference(keys: &[char]) -> bool {
        if !(2..=4).contains(&keys.len()) {
            return false;
        }
        let Some(&last) = keys.last() else {
            return false;
        };
        if !matches!(last, '1' | '2' | '3' | '4' | '5') {
            return false;
        }
        keys[..keys.len() - 1].iter().all(|c| c.is_ascii_uppercase())
    }
}
