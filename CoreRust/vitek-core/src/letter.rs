//! A letter without case or tone, plus Vietnamese marks and tones.

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum Mark {
    None = 0,
    Circumflex = 1,
    Breve = 2,
    Horn = 3,
    Stroke = 4,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum Tone {
    Level = 0,
    Grave = 1,
    Acute = 2,
    Hook = 3,
    Tilde = 4,
    Dot = 5,
}

impl Tone {
    pub const ALL: [Tone; 6] = [
        Tone::Level,
        Tone::Grave,
        Tone::Acute,
        Tone::Hook,
        Tone::Tilde,
        Tone::Dot,
    ];
}

pub mod ascii {
    pub const A: u8 = b'a';
    pub const C: u8 = b'c';
    pub const D: u8 = b'd';
    pub const E: u8 = b'e';
    pub const G: u8 = b'g';
    pub const I: u8 = b'i';
    pub const O: u8 = b'o';
    pub const P: u8 = b'p';
    pub const Q: u8 = b'q';
    pub const T: u8 = b't';
    pub const U: u8 = b'u';
    pub const Y: u8 = b'y';

    #[inline]
    pub fn is_letter(byte: u8) -> bool {
        byte.is_ascii_alphabetic()
    }

    #[inline]
    pub fn is_uppercase(byte: u8) -> bool {
        byte.is_ascii_uppercase()
    }

    #[inline]
    pub fn lowercased(byte: u8) -> u8 {
        if byte.is_ascii_uppercase() {
            byte | 0x20
        } else {
            byte
        }
    }

    #[inline]
    pub fn uppercased(byte: u8) -> u8 {
        if byte.is_ascii_lowercase() {
            byte & !0x20
        } else {
            byte
        }
    }

    #[inline]
    pub fn lowercased_chars(chars: &[char], max_len: usize) -> Option<String> {
        if chars.len() > max_len {
            return None;
        }
        let mut out = String::with_capacity(chars.len());
        for &ch in chars {
            if !ch.is_ascii() {
                return None;
            }
            out.push(lowercased(ch as u8) as char);
        }
        Some(out)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct Form {
    pub base: u8,
    pub mark: Mark,
}

impl Form {
    #[inline]
    pub const fn new(base: u8, mark: Mark) -> Self {
        Self { base, mark }
    }

    #[inline]
    pub const fn plain(base: u8) -> Self {
        Self {
            base,
            mark: Mark::None,
        }
    }

    #[inline]
    pub fn is_vowel(self) -> bool {
        matches!(
            self.base,
            ascii::A | ascii::E | ascii::I | ascii::O | ascii::U | ascii::Y
        )
    }

    #[inline]
    pub fn has_vowel_mark(self) -> bool {
        self.is_vowel() && self.mark != Mark::None
    }

    #[inline]
    pub fn accepts(self, mark: Mark) -> bool {
        match (self.base, mark) {
            (_, Mark::None) => true,
            (ascii::A, Mark::Circumflex) | (ascii::A, Mark::Breve) => true,
            (ascii::E, Mark::Circumflex) => true,
            (ascii::O, Mark::Circumflex) | (ascii::O, Mark::Horn) => true,
            (ascii::U, Mark::Horn) => true,
            (ascii::D, Mark::Stroke) => true,
            _ => false,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Letter {
    pub form: Form,
    pub is_uppercase: bool,
}

impl Letter {
    #[inline]
    pub fn is_vowel(self) -> bool {
        self.form.is_vowel()
    }
}
