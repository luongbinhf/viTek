//! Input methods, tone styles, and engine options.

use std::collections::HashSet;

use crate::letter::{ascii, Form, Letter, Mark, Tone};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum InputMethod {
    Telex = 0,
    Vni = 1,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum ToneStyle {
    Modern = 0,
    Traditional = 1,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EngineOptions {
    pub automatically_detects_method: bool,
    pub input_method: InputMethod,
    pub tone_style: ToneStyle,
    pub spell_check: bool,
    pub restore_invalid_words: bool,
    pub standalone_w: bool,
    pub quick_telex_w: bool,
    pub bracket_vowels: bool,
    pub quick_start_consonants: bool,
    pub quick_end_consonants: bool,
    pub keep_english_words: bool,
    pub smart_typo_recovery: bool,
    pub custom_english_words: HashSet<String>,
}

impl Default for EngineOptions {
    fn default() -> Self {
        Self {
            automatically_detects_method: false,
            input_method: InputMethod::Telex,
            tone_style: ToneStyle::Modern,
            spell_check: true,
            restore_invalid_words: true,
            standalone_w: true,
            quick_telex_w: true,
            bracket_vowels: false,
            quick_start_consonants: false,
            quick_end_consonants: false,
            keep_english_words: true,
            smart_typo_recovery: true,
            custom_english_words: HashSet::new(),
        }
    }
}

impl EngineOptions {
    pub fn is_mark_key(&self, key: char) -> bool {
        if !key.is_ascii() {
            return false;
        }
        let byte = key as u8;
        self.input_method.action(byte, self).is_some()
            || (self.automatically_detects_method && InputMethod::Vni.action(byte, self).is_some())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyAction {
    Tone(Tone),
    ClearTone,
    Circumflex(Option<u8>),
    Horn,
    Breve,
    HornOrBreve,
    Stroke,
    Insert(Letter),
}

impl InputMethod {
    pub fn action(self, byte: u8, options: &EngineOptions) -> Option<KeyAction> {
        match self {
            InputMethod::Telex => {
                match ascii::lowercased(byte) {
                    b's' => return Some(KeyAction::Tone(Tone::Acute)),
                    b'f' => return Some(KeyAction::Tone(Tone::Grave)),
                    b'r' => return Some(KeyAction::Tone(Tone::Hook)),
                    b'x' => return Some(KeyAction::Tone(Tone::Tilde)),
                    b'j' => return Some(KeyAction::Tone(Tone::Dot)),
                    b'z' => return Some(KeyAction::ClearTone),
                    ascii::A | ascii::E | ascii::O => {
                        return Some(KeyAction::Circumflex(Some(ascii::lowercased(byte))))
                    }
                    b'w' => return Some(KeyAction::HornOrBreve),
                    ascii::D => return Some(KeyAction::Stroke),
                    _ => {}
                }
                if !options.bracket_vowels {
                    return None;
                }
                match byte {
                    b'[' => Some(KeyAction::Insert(Letter {
                        form: Form::new(ascii::O, Mark::Horn),
                        is_uppercase: false,
                    })),
                    b']' => Some(KeyAction::Insert(Letter {
                        form: Form::new(ascii::U, Mark::Horn),
                        is_uppercase: false,
                    })),
                    b'{' => Some(KeyAction::Insert(Letter {
                        form: Form::new(ascii::O, Mark::Horn),
                        is_uppercase: true,
                    })),
                    b'}' => Some(KeyAction::Insert(Letter {
                        form: Form::new(ascii::U, Mark::Horn),
                        is_uppercase: true,
                    })),
                    _ => None,
                }
            }
            InputMethod::Vni => match byte {
                b'1' => Some(KeyAction::Tone(Tone::Acute)),
                b'2' => Some(KeyAction::Tone(Tone::Grave)),
                b'3' => Some(KeyAction::Tone(Tone::Hook)),
                b'4' => Some(KeyAction::Tone(Tone::Tilde)),
                b'5' => Some(KeyAction::Tone(Tone::Dot)),
                b'6' => Some(KeyAction::Circumflex(None)),
                b'7' => Some(KeyAction::Horn),
                b'8' => Some(KeyAction::Breve),
                b'9' => Some(KeyAction::Stroke),
                b'0' => Some(KeyAction::ClearTone),
                _ => None,
            },
        }
    }
}
