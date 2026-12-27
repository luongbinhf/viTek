//! Vietnamese syllable orthography: onsets, rhymes, spelling rules, and tone placement.

use std::collections::{HashMap, HashSet};
use std::ops::Range;
use std::sync::LazyLock;

use crate::generated_data;
use crate::glyphs;
use crate::letter::{ascii, Form, Letter, Mark, Tone};
use crate::options::ToneStyle;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Segments {
    pub onset_end: usize,
    pub vowel_end: usize,
    pub is_single_syllable: bool,
}

impl Segments {
    #[inline]
    pub fn vowels(self) -> Range<usize> {
        self.onset_end..self.vowel_end
    }

    #[inline]
    pub fn has_vowel(self) -> bool {
        self.vowel_end > self.onset_end
    }
}

#[inline]
fn pack_form(form: Form) -> u64 {
    ((form.base as u64) << 8) | (form.mark as u64)
}

fn pack_forms(list: &[Form]) -> u64 {
    let mut packed = 0u64;
    for &form in list {
        packed = (packed << 16) | pack_form(form);
    }
    packed
}

pub fn forms(spelling: &str) -> Vec<Form> {
    spelling
        .chars()
        .map(|ch| {
            if ch.is_ascii() {
                Form::plain(ch as u8)
            } else {
                glyphs::parse(ch)
                    .unwrap_or_else(|| panic!("not a Vietnamese letter: {ch}"))
                    .0
                    .form
            }
        })
        .collect()
}

struct RhymeIndex {
    complete_packed: HashSet<u64>,
    by_first_base: HashMap<u8, Vec<Vec<Form>>>,
}

impl RhymeIndex {
    fn new(list: Vec<Vec<Form>>) -> Self {
        let mut complete_packed = HashSet::with_capacity(list.len());
        let mut by_first_base: HashMap<u8, Vec<Vec<Form>>> = HashMap::new();
        for rhyme in list {
            if rhyme.len() <= 4 {
                complete_packed.insert(pack_forms(&rhyme));
            }
            if let Some(first) = rhyme.first() {
                by_first_base.entry(first.base).or_default().push(rhyme);
            }
        }
        Self {
            complete_packed,
            by_first_base,
        }
    }
}

struct Tables {
    packed_onsets: HashSet<u64>,
    packed_onset_prefixes: HashSet<u64>,
    index_after_nothing: RhymeIndex,
    index_after_consonant: RhymeIndex,
    index_after_qu: RhymeIndex,
    index_after_gi: RhymeIndex,
}

static TABLES: LazyLock<Tables> = LazyLock::new(|| {
    let onsets: Vec<Vec<Form>> = generated_data::ONSETS.iter().map(|s| forms(s)).collect();
    let rhymes: Vec<Vec<Form>> = generated_data::RHYMES.iter().map(|s| forms(s)).collect();

    let packed_onsets: HashSet<u64> = onsets.iter().map(|o| pack_forms(o)).collect();
    let mut packed_onset_prefixes: HashSet<u64> = HashSet::new();
    packed_onset_prefixes.insert(0);
    for onset in &onsets {
        for len in 1..=onset.len() {
            packed_onset_prefixes.insert(pack_forms(&onset[..len]));
        }
    }

    let ie = forms("iê");
    let ye = forms("yê");
    let o_plain = Form::plain(ascii::O);
    let u_plain = Form::plain(ascii::U);
    let y_plain = Form::plain(ascii::Y);
    let a_plain = Form::plain(ascii::A);
    let a_breve = Form::new(ascii::A, Mark::Breve);
    let e_plain = Form::plain(ascii::E);
    let i_plain = Form::plain(ascii::I);

    let after_nothing: Vec<Vec<Form>> = rhymes
        .iter()
        .filter(|r| !r.starts_with(&ie))
        .cloned()
        .collect();
    let after_consonant: Vec<Vec<Form>> = rhymes
        .iter()
        .filter(|r| !r.starts_with(&ye))
        .cloned()
        .collect();

    let mut qu_set: HashSet<Vec<Form>> = HashSet::new();
    qu_set.insert(forms("au"));
    for rhyme in &rhymes {
        if rhyme.len() >= 2 {
            let rest = rhyme[1..].to_vec();
            if rhyme[0] == o_plain && (rhyme[1] == a_plain || rhyme[1] == a_breve || rhyme[1] == e_plain) {
                qu_set.insert(rest.clone());
            }
            if rhyme[0] == u_plain && rhyme[1].is_vowel() {
                qu_set.insert(rest);
            }
            if rhyme[0] == u_plain
                && rhyme[1] == y_plain
                && !rhyme.iter().any(|f| f.base == ascii::E || f.base == ascii::A)
            {
                let mut alt = vec![i_plain];
                alt.extend_from_slice(&rhyme[2..]);
                qu_set.insert(alt);
            }
        }
    }
    let after_qu: Vec<Vec<Form>> = qu_set.into_iter().collect();

    let mut gi_set: HashSet<Vec<Form>> = HashSet::new();
    for rhyme in &rhymes {
        if rhyme.starts_with(&ie) {
            gi_set.insert(rhyme[1..].to_vec());
        } else if rhyme[0].base != ascii::I && rhyme[0].base != ascii::Y {
            gi_set.insert(rhyme.clone());
        }
    }
    let after_gi: Vec<Vec<Form>> = gi_set.into_iter().collect();

    Tables {
        packed_onsets,
        packed_onset_prefixes,
        index_after_nothing: RhymeIndex::new(after_nothing),
        index_after_consonant: RhymeIndex::new(after_consonant),
        index_after_qu: RhymeIndex::new(after_qu),
        index_after_gi: RhymeIndex::new(after_gi),
    }
});

#[inline]
fn rhyme_index_for_forms<'a>(tables: &'a Tables, onset: &[Form]) -> &'a RhymeIndex {
    match onset.len() {
        0 => &tables.index_after_nothing,
        2 if onset[0] == Form::plain(ascii::Q) && onset[1] == Form::plain(ascii::U) => {
            &tables.index_after_qu
        }
        2 if onset[0] == Form::plain(ascii::G) && onset[1] == Form::plain(ascii::I) => {
            &tables.index_after_gi
        }
        _ => &tables.index_after_consonant,
    }
}

#[inline]
fn rhyme_index_for_letters<'a>(tables: &'a Tables, letters: &[Letter], onset_end: usize) -> &'a RhymeIndex {
    match onset_end {
        0 => &tables.index_after_nothing,
        2 if letters[0].form == Form::plain(ascii::Q) && letters[1].form == Form::plain(ascii::U) => {
            &tables.index_after_qu
        }
        2 if letters[0].form == Form::plain(ascii::G) && letters[1].form == Form::plain(ascii::I) => {
            &tables.index_after_gi
        }
        _ => &tables.index_after_consonant,
    }
}

pub fn segments_forms(list: &[Form]) -> Segments {
    let mut index = 0;
    while index < list.len() && !list[index].is_vowel() {
        index += 1;
    }
    let mut onset_end = index;
    if index == 1 && list.len() >= 2 && list[0] == Form::plain(ascii::Q) && list[1] == Form::plain(ascii::U) {
        onset_end = 2;
    } else if index == 1
        && list.len() >= 3
        && list[0] == Form::plain(ascii::G)
        && list[1] == Form::plain(ascii::I)
        && list[2].is_vowel()
    {
        onset_end = 2;
    }
    let mut vowel_end = onset_end;
    while vowel_end < list.len() && list[vowel_end].is_vowel() {
        vowel_end += 1;
    }
    let mut end = vowel_end;
    while end < list.len() && !list[end].is_vowel() {
        end += 1;
    }
    Segments {
        onset_end,
        vowel_end,
        is_single_syllable: end == list.len(),
    }
}

pub fn segments_letters(list: &[Letter]) -> Segments {
    let mut index = 0;
    while index < list.len() && !list[index].form.is_vowel() {
        index += 1;
    }
    let mut onset_end = index;
    if index == 1
        && list.len() >= 2
        && list[0].form == Form::plain(ascii::Q)
        && list[1].form == Form::plain(ascii::U)
    {
        onset_end = 2;
    } else if index == 1
        && list.len() >= 3
        && list[0].form == Form::plain(ascii::G)
        && list[1].form == Form::plain(ascii::I)
        && list[2].form.is_vowel()
    {
        onset_end = 2;
    }
    let mut vowel_end = onset_end;
    while vowel_end < list.len() && list[vowel_end].form.is_vowel() {
        vowel_end += 1;
    }
    let mut end = vowel_end;
    while end < list.len() && !list[end].form.is_vowel() {
        end += 1;
    }
    Segments {
        onset_end,
        vowel_end,
        is_single_syllable: end == list.len(),
    }
}

#[inline]
fn is_stop(form: Form) -> bool {
    form == Form::plain(ascii::C) || form == Form::plain(ascii::P) || form == Form::plain(ascii::T)
}

fn spelling_allows_forms(onset: &[Form], rhyme_start: Form) -> bool {
    let front = rhyme_start.base == ascii::E || rhyme_start.base == ascii::I || rhyme_start.base == ascii::Y;
    match onset.len() {
        1 => match onset[0] {
            f if f == Form::plain(b'k') => front,
            f if f == Form::plain(ascii::C) => !front,
            f if f == Form::plain(ascii::G) => !front || rhyme_start == Form::plain(ascii::I),
            _ => true,
        },
        2 => {
            if onset[0] == Form::plain(ascii::G) && onset[1] == Form::plain(b'h') {
                return front;
            }
            if onset[0] == Form::plain(b'n') && onset[1] == Form::plain(ascii::G) {
                return !front;
            }
            true
        }
        3 => {
            if onset[0] == Form::plain(b'n')
                && onset[1] == Form::plain(ascii::G)
                && onset[2] == Form::plain(b'h')
            {
                return front;
            }
            true
        }
        _ => true,
    }
}

#[inline]
fn spelling_allows_letters(letters: &[Letter], onset_end: usize, rhyme_start: Form) -> bool {
    let front = rhyme_start.base == ascii::E || rhyme_start.base == ascii::I || rhyme_start.base == ascii::Y;
    match onset_end {
        1 => match letters[0].form {
            f if f == Form::plain(b'k') => front,
            f if f == Form::plain(ascii::C) => !front,
            f if f == Form::plain(ascii::G) => !front || rhyme_start == Form::plain(ascii::I),
            _ => true,
        },
        2 => {
            let a = letters[0].form;
            let b = letters[1].form;
            if a == Form::plain(ascii::G) && b == Form::plain(b'h') {
                return front;
            }
            if a == Form::plain(b'n') && b == Form::plain(ascii::G) {
                return !front;
            }
            true
        }
        3 => {
            if letters[0].form == Form::plain(b'n')
                && letters[1].form == Form::plain(ascii::G)
                && letters[2].form == Form::plain(b'h')
            {
                return front;
            }
            true
        }
        _ => true,
    }
}

pub fn is_plausible_prefix_forms(list: &[Form], tone: Tone) -> bool {
    let tables = &*TABLES;
    let parts = segments_forms(list);
    if !parts.is_single_syllable {
        return false;
    }
    if !parts.has_vowel() {
        if tone != Tone::Level || list.len() > 3 {
            return false;
        }
        return tables.packed_onset_prefixes.contains(&pack_forms(list));
    }
    let onset = &list[..parts.onset_end];
    if parts.onset_end > 0 {
        if parts.onset_end > 3 || !tables.packed_onsets.contains(&pack_forms(onset)) {
            return false;
        }
    }
    let rhyme = &list[parts.onset_end..];
    let first = rhyme[0];
    if !spelling_allows_forms(onset, first) {
        return false;
    }
    if parts.vowel_end < list.len()
        && is_stop(list[parts.vowel_end])
        && !matches!(tone, Tone::Level | Tone::Acute | Tone::Dot)
    {
        return false;
    }
    let Some(bucket) = rhyme_index_for_forms(tables, onset).by_first_base.get(&first.base) else {
        return false;
    };
    bucket.iter().any(|cand| {
        cand.len() >= rhyme.len()
            && rhyme
                .iter()
                .zip(cand.iter())
                .all(|(&typed, &target)| typed == target || (typed.mark == Mark::None && typed.base == target.base))
    })
}

pub fn is_plausible_prefix_letters(letters: &[Letter], tone: Tone) -> bool {
    let tables = &*TABLES;
    let parts = segments_letters(letters);
    if !parts.is_single_syllable {
        return false;
    }
    if !parts.has_vowel() {
        if tone != Tone::Level || letters.len() > 3 {
            return false;
        }
        let mut packed = 0u64;
        for l in letters {
            packed = (packed << 16) | pack_form(l.form);
        }
        return tables.packed_onset_prefixes.contains(&packed);
    }
    if parts.onset_end > 0 {
        if parts.onset_end > 3 {
            return false;
        }
        let mut packed_onset = 0u64;
        for l in &letters[..parts.onset_end] {
            packed_onset = (packed_onset << 16) | pack_form(l.form);
        }
        if !tables.packed_onsets.contains(&packed_onset) {
            return false;
        }
    }
    let rhyme = &letters[parts.onset_end..];
    let first = rhyme[0].form;
    if !spelling_allows_letters(letters, parts.onset_end, first) {
        return false;
    }
    if parts.vowel_end < letters.len()
        && is_stop(letters[parts.vowel_end].form)
        && !matches!(tone, Tone::Level | Tone::Acute | Tone::Dot)
    {
        return false;
    }
    let Some(bucket) = rhyme_index_for_letters(tables, letters, parts.onset_end)
        .by_first_base
        .get(&first.base)
    else {
        return false;
    };
    bucket.iter().any(|cand| {
        cand.len() >= rhyme.len()
            && rhyme
                .iter()
                .zip(cand.iter())
                .all(|(typed, &target)| {
                    typed.form == target || (typed.form.mark == Mark::None && typed.form.base == target.base)
                })
    })
}

pub fn is_complete_forms(list: &[Form], tone: Tone) -> bool {
    let tables = &*TABLES;
    let parts = segments_forms(list);
    if !parts.is_single_syllable || !parts.has_vowel() {
        return false;
    }
    let onset = &list[..parts.onset_end];
    if parts.onset_end > 0 {
        if parts.onset_end > 3 || !tables.packed_onsets.contains(&pack_forms(onset)) {
            return false;
        }
    }
    let rhyme_len = list.len() - parts.onset_end;
    if !(1..=4).contains(&rhyme_len) {
        return false;
    }
    if !spelling_allows_forms(onset, list[parts.onset_end]) {
        return false;
    }
    if parts.vowel_end < list.len()
        && is_stop(list[parts.vowel_end])
        && !matches!(tone, Tone::Acute | Tone::Dot)
    {
        return false;
    }
    let packed_rhyme = pack_forms(&list[parts.onset_end..]);
    rhyme_index_for_forms(tables, onset)
        .complete_packed
        .contains(&packed_rhyme)
}

pub fn is_complete_letters(letters: &[Letter], tone: Tone) -> bool {
    let tables = &*TABLES;
    let parts = segments_letters(letters);
    if !parts.is_single_syllable || !parts.has_vowel() {
        return false;
    }
    if parts.onset_end > 0 {
        if parts.onset_end > 3 {
            return false;
        }
        let mut packed_onset = 0u64;
        for l in &letters[..parts.onset_end] {
            packed_onset = (packed_onset << 16) | pack_form(l.form);
        }
        if !tables.packed_onsets.contains(&packed_onset) {
            return false;
        }
    }
    let rhyme_len = letters.len() - parts.onset_end;
    if !(1..=4).contains(&rhyme_len) {
        return false;
    }
    if !spelling_allows_letters(letters, parts.onset_end, letters[parts.onset_end].form) {
        return false;
    }
    if parts.vowel_end < letters.len()
        && is_stop(letters[parts.vowel_end].form)
        && !matches!(tone, Tone::Acute | Tone::Dot)
    {
        return false;
    }
    let mut packed_rhyme = 0u64;
    for l in &letters[parts.onset_end..] {
        packed_rhyme = (packed_rhyme << 16) | pack_form(l.form);
    }
    rhyme_index_for_letters(tables, letters, parts.onset_end)
        .complete_packed
        .contains(&packed_rhyme)
}

pub fn tone_index_letters(letters: &[Letter], style: ToneStyle) -> Option<usize> {
    let parts = segments_letters(letters);
    if !parts.has_vowel() {
        return letters.iter().rposition(|l| l.is_vowel());
    }
    let vowels = parts.vowels();
    let vlen = vowels.len();
    if vlen == 1 {
        return Some(vowels.start);
    }
    if let Some(rel) = letters[vowels.clone()].iter().rposition(|l| l.form.has_vowel_mark()) {
        return Some(vowels.start + rel);
    }
    if parts.vowel_end < letters.len() {
        return Some(vowels.end - 1);
    }
    if vlen >= 3 {
        return Some(vowels.start + 1);
    }
    let pair = (letters[vowels.start].form.base, letters[vowels.start + 1].form.base);
    match pair {
        (ascii::O, ascii::A) | (ascii::O, ascii::E) | (ascii::U, ascii::Y) => {
            if style == ToneStyle::Modern {
                Some(vowels.start + 1)
            } else {
                Some(vowels.start)
            }
        }
        _ => Some(vowels.start),
    }
}
