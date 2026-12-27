//! Precomposed (NFC) characters for every Vietnamese letter and tone, and reverse lookup.

use std::collections::HashMap;
use std::sync::LazyLock;

use crate::letter::{ascii, Form, Letter, Mark, Tone};

struct Row {
    form: Form,
    lower: [char; 6],
    upper: [char; 6],
}

const ROW_A: Row = Row {
    form: Form::plain(ascii::A),
    lower: ['a', 'à', 'á', 'ả', 'ã', 'ạ'],
    upper: ['A', 'À', 'Á', 'Ả', 'Ã', 'Ạ'],
};
const ROW_A_BREVE: Row = Row {
    form: Form::new(ascii::A, Mark::Breve),
    lower: ['ă', 'ằ', 'ắ', 'ẳ', 'ẵ', 'ặ'],
    upper: ['Ă', 'Ằ', 'Ắ', 'Ẳ', 'Ẵ', 'Ặ'],
};
const ROW_A_CIRC: Row = Row {
    form: Form::new(ascii::A, Mark::Circumflex),
    lower: ['â', 'ầ', 'ấ', 'ẩ', 'ẫ', 'ậ'],
    upper: ['Â', 'Ầ', 'Ấ', 'Ẩ', 'Ẫ', 'Ậ'],
};
const ROW_E: Row = Row {
    form: Form::plain(ascii::E),
    lower: ['e', 'è', 'é', 'ẻ', 'ẽ', 'ẹ'],
    upper: ['E', 'È', 'É', 'Ẻ', 'Ẽ', 'Ẹ'],
};
const ROW_E_CIRC: Row = Row {
    form: Form::new(ascii::E, Mark::Circumflex),
    lower: ['ê', 'ề', 'ế', 'ể', 'ễ', 'ệ'],
    upper: ['Ê', 'Ề', 'Ế', 'Ể', 'Ễ', 'Ệ'],
};
const ROW_I: Row = Row {
    form: Form::plain(ascii::I),
    lower: ['i', 'ì', 'í', 'ỉ', 'ĩ', 'ị'],
    upper: ['I', 'Ì', 'Í', 'Ỉ', 'Ĩ', 'Ị'],
};
const ROW_O: Row = Row {
    form: Form::plain(ascii::O),
    lower: ['o', 'ò', 'ó', 'ỏ', 'õ', 'ọ'],
    upper: ['O', 'Ò', 'Ó', 'Ỏ', 'Õ', 'Ọ'],
};
const ROW_O_CIRC: Row = Row {
    form: Form::new(ascii::O, Mark::Circumflex),
    lower: ['ô', 'ồ', 'ố', 'ổ', 'ỗ', 'ộ'],
    upper: ['Ô', 'Ồ', 'Ố', 'Ổ', 'Ỗ', 'Ộ'],
};
const ROW_O_HORN: Row = Row {
    form: Form::new(ascii::O, Mark::Horn),
    lower: ['ơ', 'ờ', 'ớ', 'ở', 'ỡ', 'ợ'],
    upper: ['Ơ', 'Ờ', 'Ớ', 'Ở', 'Ỡ', 'Ợ'],
};
const ROW_U: Row = Row {
    form: Form::plain(ascii::U),
    lower: ['u', 'ù', 'ú', 'ủ', 'ũ', 'ụ'],
    upper: ['U', 'Ù', 'Ú', 'Ủ', 'Ũ', 'Ụ'],
};
const ROW_U_HORN: Row = Row {
    form: Form::new(ascii::U, Mark::Horn),
    lower: ['ư', 'ừ', 'ứ', 'ử', 'ữ', 'ự'],
    upper: ['Ư', 'Ừ', 'Ứ', 'Ử', 'Ữ', 'Ự'],
};
const ROW_Y: Row = Row {
    form: Form::plain(ascii::Y),
    lower: ['y', 'ỳ', 'ý', 'ỷ', 'ỹ', 'ỵ'],
    upper: ['Y', 'Ỳ', 'Ý', 'Ỷ', 'Ỹ', 'Ỵ'],
};

const ALL_ROWS: [&Row; 12] = [
    &ROW_A,
    &ROW_A_BREVE,
    &ROW_A_CIRC,
    &ROW_E,
    &ROW_E_CIRC,
    &ROW_I,
    &ROW_O,
    &ROW_O_CIRC,
    &ROW_O_HORN,
    &ROW_U,
    &ROW_U_HORN,
    &ROW_Y,
];

static PARSED: LazyLock<HashMap<char, (Letter, Tone)>> = LazyLock::new(|| {
    let mut table = HashMap::with_capacity(160);
    for row in ALL_ROWS {
        for tone in Tone::ALL {
            let idx = tone as usize;
            table.insert(
                row.lower[idx],
                (
                    Letter {
                        form: row.form,
                        is_uppercase: false,
                    },
                    tone,
                ),
            );
            table.insert(
                row.upper[idx],
                (
                    Letter {
                        form: row.form,
                        is_uppercase: true,
                    },
                    tone,
                ),
            );
        }
    }
    let stroke = Form::new(ascii::D, Mark::Stroke);
    table.insert(
        'đ',
        (
            Letter {
                form: stroke,
                is_uppercase: false,
            },
            Tone::Level,
        ),
    );
    table.insert(
        'Đ',
        (
            Letter {
                form: stroke,
                is_uppercase: true,
            },
            Tone::Level,
        ),
    );
    table
});

#[inline]
pub fn character(letter: Letter, tone: Tone) -> char {
    let idx = tone as usize;
    let upper = letter.is_uppercase;
    match (letter.form.base, letter.form.mark) {
        (ascii::A, Mark::None) => (if upper { ROW_A.upper } else { ROW_A.lower })[idx],
        (ascii::A, Mark::Breve) => (if upper { ROW_A_BREVE.upper } else { ROW_A_BREVE.lower })[idx],
        (ascii::A, Mark::Circumflex) => (if upper { ROW_A_CIRC.upper } else { ROW_A_CIRC.lower })[idx],
        (ascii::E, Mark::None) => (if upper { ROW_E.upper } else { ROW_E.lower })[idx],
        (ascii::E, Mark::Circumflex) => (if upper { ROW_E_CIRC.upper } else { ROW_E_CIRC.lower })[idx],
        (ascii::I, Mark::None) => (if upper { ROW_I.upper } else { ROW_I.lower })[idx],
        (ascii::O, Mark::None) => (if upper { ROW_O.upper } else { ROW_O.lower })[idx],
        (ascii::O, Mark::Circumflex) => (if upper { ROW_O_CIRC.upper } else { ROW_O_CIRC.lower })[idx],
        (ascii::O, Mark::Horn) => (if upper { ROW_O_HORN.upper } else { ROW_O_HORN.lower })[idx],
        (ascii::U, Mark::None) => (if upper { ROW_U.upper } else { ROW_U.lower })[idx],
        (ascii::U, Mark::Horn) => (if upper { ROW_U_HORN.upper } else { ROW_U_HORN.lower })[idx],
        (ascii::Y, Mark::None) => (if upper { ROW_Y.upper } else { ROW_Y.lower })[idx],
        (ascii::D, Mark::Stroke) => if upper { 'Đ' } else { 'đ' },
        _ => {
            let b = if upper {
                ascii::uppercased(letter.form.base)
            } else {
                letter.form.base
            };
            b as char
        }
    }
}

#[inline]
pub fn parse(ch: char) -> Option<(Letter, Tone)> {
    if ch.is_ascii() {
        return None;
    }
    PARSED.get(&ch).copied()
}
