//! Word prediction, lexicon, emoji shortcodes, code completion, homophone hints, and semantic ranking.

use std::collections::{HashMap, HashSet};
use std::sync::{LazyLock, OnceLock};

use crate::generated_data;
use crate::shortcuts::Shortcuts;
use crate::spelling;
use crate::teencode;
use crate::text_converter;
use crate::vietnamese_numbers;

pub const CONTEXT_LIMIT: usize = 512;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum CandidateSource {
    Dictionary = 0,
    Phrase = 1,
    Identifier = 2,
    Keyword = 3,
    System = 4,
    Emoji = 5,
    Calculation = 6,
    Correction = 7,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WordCandidate {
    pub text: String,
    pub source: CandidateSource,
    pub score: i32,
    pub appends_space: bool,
    pub replacement_utf16_len: Option<i32>,
    pub expected_replaced_suffix: Option<String>,
}

impl WordCandidate {
    pub fn simple(text: String, source: CandidateSource, score: i32, appends_space: bool) -> Self {
        Self {
            text,
            source,
            score,
            appends_space,
            replacement_utf16_len: None,
            expected_replaced_suffix: None,
        }
    }
}

fn is_token(word: &str) -> bool {
    let first = match word.chars().next() {
        Some(c) if c.is_alphabetic() => c,
        _ => return false,
    };
    let _ = first;
    if word.chars().count() > 80 {
        return false;
    }
    word.chars()
        .all(|c| c.is_alphabetic() || c.is_numeric() || matches!(c, '-' | '/' | '\'' | '’' | '+' | '#'))
}

fn format_match(word: &str, prefix: &str, lower_prefix: &str, cap: bool, upper: bool) -> Option<String> {
    if !spelling::word_continues(word, prefix) || word.to_lowercase() == lower_prefix {
        return None;
    }
    if upper {
        return Some(word.to_uppercase());
    }
    if cap {
        let mut chars = word.chars();
        if let Some(h) = chars.next() {
            let mut out = String::with_capacity(word.len());
            for c in h.to_uppercase() {
                out.push(c);
            }
            out.push_str(chars.as_str());
            return Some(out);
        }
    }
    Some(word.to_string())
}

// MARK: - PredictionLexicon

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum Domain {
    General = 0,
    Technology = 1,
    Business = 2,
    Education = 3,
    Health = 4,
    Science = 5,
}

impl Domain {
    fn from_u8(v: u8) -> Self {
        match v {
            1 => Self::Technology,
            2 => Self::Business,
            3 => Self::Education,
            4 => Self::Health,
            5 => Self::Science,
            _ => Self::General,
        }
    }
}

#[derive(Clone)]
struct LexWord {
    text: String,
    folded_key: String,
    domain: Domain,
    priority: i32,
}

struct LexEdge {
    before: Vec<String>,
    last_before_lower: String,
    next: LexWord,
}

struct PhraseEdge {
    before: Vec<String>,
    last_before_lower: String,
    first_remaining: String,
    first_remaining_folded: String,
    text: String,
    domain: Domain,
    priority: i32,
}

struct Lexicon {
    prefixes: HashMap<String, Vec<LexWord>>,
    continuations: HashMap<String, Vec<LexEdge>>,
    phrase_continuations: HashMap<String, Vec<PhraseEdge>>,
    exact_words: HashSet<String>,
}

impl Lexicon {
    fn build(pack_mask: u8) -> Lexicon {
        let mut prefixes: HashMap<String, Vec<LexWord>> = HashMap::new();
        let mut edges: HashMap<String, Vec<LexEdge>> = HashMap::new();
        let mut phrase_edges: HashMap<String, Vec<PhraseEdge>> = HashMap::new();
        let mut unique: HashMap<(Domain, String), LexWord> = HashMap::new();
        let mut exact_words: HashSet<String> = HashSet::new();

        let mut ingest = |text: &str, dom_id: u8, prio: i32| {
            let domain = Domain::from_u8(dom_id);
            let parts: Vec<&str> = text.split(' ').collect();
            if text.len() > 1_024 || !(1..=8).contains(&parts.len()) || !parts.iter().all(|p| is_token(p)) {
                return;
            }
            let clamped = prio.clamp(0, 1_000);
            for (idx, &part) in parts.iter().enumerate() {
                let lower = part.to_lowercase();
                exact_words.insert(lower.clone());
                let word = LexWord {
                    text: part.to_string(),
                    folded_key: spelling::lookup_key(part),
                    domain,
                    priority: clamped,
                };
                let id = (domain, lower);
                if unique
                    .get(&id)
                    .map(|existing| existing.priority < word.priority)
                    .unwrap_or(true)
                {
                    unique.insert(id, word.clone());
                }
                if idx > 0 {
                    let start = idx.saturating_sub(5);
                    let prev_slice: Vec<String> = parts[start..idx].iter().map(|s| s.to_lowercase()).collect();
                    let last_lower = prev_slice.last().unwrap().clone();
                    let edge = LexEdge {
                        before: prev_slice,
                        last_before_lower: last_lower,
                        next: word,
                    };
                    edges
                        .entry(spelling::lookup_key(parts[idx - 1]))
                        .or_default()
                        .push(edge);
                }
            }
            if (3..=6).contains(&parts.len()) {
                for split in 1..(parts.len() - 1) {
                    let rem_count = parts.len() - split;
                    if !(2..=3).contains(&rem_count) {
                        continue;
                    }
                    let start = split.saturating_sub(3);
                    let prev_slice: Vec<String> = parts[start..split].iter().map(|s| s.to_lowercase()).collect();
                    let last_lower = prev_slice.last().unwrap().clone();
                    let remaining = &parts[split..];
                    let joined = remaining.join(" ");
                    phrase_edges
                        .entry(spelling::lookup_key(parts[split - 1]))
                        .or_default()
                        .push(PhraseEdge {
                            before: prev_slice,
                            last_before_lower: last_lower,
                            first_remaining: remaining[0].to_string(),
                            first_remaining_folded: spelling::lookup_key(remaining[0]),
                            text: joined,
                            domain,
                            priority: clamped,
                        });
                }
            }
        };

        for &(text, dom_id, prio) in generated_data::VOCABULARY_ENTRIES {
            ingest(text, dom_id, prio);
        }
        if pack_mask != 0 {
            for &(text, dom_id, prio, bit) in generated_data::DOMAIN_PACK_ENTRIES {
                if (bit & pack_mask) != 0 {
                    ingest(text, dom_id, prio);
                }
            }
        }

        let mut sorted_words: Vec<LexWord> = unique.into_values().collect();
        sorted_words.sort_by(|a, b| a.text.cmp(&b.text));
        for word in sorted_words {
            let key = &word.folded_key;
            let max_len = key.chars().count().min(3);
            let mut pfx = String::new();
            for (i, ch) in key.chars().enumerate() {
                if i >= max_len {
                    break;
                }
                pfx.push(ch);
                prefixes.entry(pfx.clone()).or_default().push(word.clone());
            }
        }
        Lexicon {
            prefixes,
            continuations: edges,
            phrase_continuations: phrase_edges,
            exact_words,
        }
    }
}

static LEXICON: LazyLock<Lexicon> = LazyLock::new(|| Lexicon::build(0));
static PACK_LEXICONS: [OnceLock<Lexicon>; 15] = [const { OnceLock::new() }; 15];

fn lexicon_for_mask(pack_mask: u8) -> &'static Lexicon {
    let masked = pack_mask & 0x0F;
    if masked == 0 {
        return &LEXICON;
    }
    PACK_LEXICONS[(masked - 1) as usize].get_or_init(|| Lexicon::build(masked))
}

pub fn parse_pack_mask_csv(csv: &str) -> u8 {
    let mut mask = 0u8;
    for token in csv.split(|c: char| c == ',' || c.is_whitespace()) {
        match token.to_lowercase().as_str() {
            "tech" => mask |= 1 << 0,
            "finance" => mask |= 1 << 1,
            "legal" => mask |= 1 << 2,
            "medical" => mask |= 1 << 3,
            _ => {}
        }
    }
    mask
}

pub fn protected_english_terms_for_mask(pack_mask: u8) -> Vec<&'static str> {
    let masked = pack_mask & 0x0F;
    if masked == 0 {
        return Vec::new();
    }
    generated_data::DOMAIN_PACK_ENGLISH_TERMS
        .iter()
        .filter_map(|&(term, bit)| if (bit & masked) != 0 { Some(term) } else { None })
        .collect()
}

struct LexMatch {
    text: String,
    score: i32,
    source: CandidateSource,
}

impl Lexicon {
    fn contains_exact_word(&self, word: &str) -> bool {
        self.exact_words.contains(&word.to_lowercase())
    }

    #[inline]
    fn context_matches(before: &[String], expected: &[String]) -> bool {
        if before.len() < expected.len() {
            return false;
        }
        let tail = &before[before.len() - expected.len()..];
        for (typed, exp) in tail.iter().zip(expected.iter()) {
            if typed != exp {
                if typed.chars().count() != exp.chars().count()
                    || !spelling::word_continues(exp, typed)
                {
                    return false;
                }
            }
        }
        true
    }

    #[inline]
    fn word_matches(
        text: &str,
        folded_key: &str,
        prefix: &str,
        prefix_folded: &str,
        prefix_is_ascii: bool,
    ) -> bool {
        if prefix.is_empty() {
            return true;
        }
        if !folded_key.starts_with(prefix_folded) {
            return false;
        }
        if prefix_is_ascii {
            return true;
        }
        spelling::word_continues(text, prefix)
    }

    fn matches(
        &self,
        before: &[String],
        prefix: &str,
        domain: Option<Domain>,
        complete_phrases: bool,
    ) -> Vec<LexMatch> {
        let mut matches = Vec::new();
        let mut inferred_domains: HashSet<Domain> = HashSet::new();
        let mut best_len = 0usize;
        let prefix_folded = if prefix.is_empty() {
            String::new()
        } else {
            spelling::lookup_key(prefix)
        };
        let prefix_is_ascii = prefix.is_empty() || prefix.is_ascii();

        if let Some(last) = before.last() {
            let last_key = spelling::lookup_key(last);
            if let Some(edge_list) = self.continuations.get(&last_key) {
                for edge in edge_list {
                    if !Self::context_matches(before, &edge.before)
                        || !Self::word_matches(
                            &edge.next.text,
                            &edge.next.folded_key,
                            prefix,
                            &prefix_folded,
                            prefix_is_ascii,
                        )
                    {
                        continue;
                    }
                    if prefix.is_empty() && edge.before.len() == 1 {
                        if last != &edge.last_before_lower {
                            continue;
                        }
                        if before.len() != 1
                            && edge.next.domain != Domain::General
                            && Some(edge.next.domain) != domain
                        {
                            continue;
                        }
                    }
                    if edge.before.len() < best_len {
                        continue;
                    }
                    if edge.before.len() > best_len {
                        matches.clear();
                        inferred_domains.clear();
                        best_len = edge.before.len();
                    }
                    inferred_domains.insert(edge.next.domain);
                    matches.push(LexMatch {
                        text: edge.next.text.clone(),
                        score: edge.before.len() as i32 * 10_000 + edge.next.priority,
                        source: CandidateSource::Phrase,
                    });
                }
            }

            if complete_phrases {
                let mut best_phrase_len = 0usize;
                let mut phrase_matches = Vec::new();
                if let Some(p_list) = self.phrase_continuations.get(&last_key) {
                    for edge in p_list {
                        if !Self::context_matches(before, &edge.before) {
                            continue;
                        }
                        if prefix.is_empty() {
                            if edge.before.len() == 1 {
                                if last != &edge.last_before_lower {
                                    continue;
                                }
                                if before.len() != 1
                                    && edge.domain != Domain::General
                                    && Some(edge.domain) != domain
                                {
                                    continue;
                                }
                            }
                        } else if !Self::word_matches(
                            &edge.first_remaining,
                            &edge.first_remaining_folded,
                            prefix,
                            &prefix_folded,
                            prefix_is_ascii,
                        ) {
                            continue;
                        }
                        if edge.before.len() < best_phrase_len {
                            continue;
                        }
                        if edge.before.len() > best_phrase_len {
                            phrase_matches.clear();
                            best_phrase_len = edge.before.len();
                        }
                        inferred_domains.insert(edge.domain);
                        let phrase_bonus = if edge.before.len() <= 2 { 300 } else { -50 };
                        phrase_matches.push(LexMatch {
                            text: edge.text.clone(),
                            score: edge.before.len() as i32 * 10_000 + edge.priority + phrase_bonus,
                            source: CandidateSource::Phrase,
                        });
                    }
                }
                matches.extend(phrase_matches);
            }
        }

        if prefix.chars().count() >= 2 {
            let bucket: String = prefix_folded.chars().take(3).collect();
            if let Some(words) = self.prefixes.get(&bucket) {
                for w in words {
                    if Self::word_matches(
                        &w.text,
                        &w.folded_key,
                        prefix,
                        &prefix_folded,
                        prefix_is_ascii,
                    ) {
                        let boost = if domain == Some(w.domain) || inferred_domains.contains(&w.domain) {
                            500
                        } else {
                            0
                        };
                        matches.push(LexMatch {
                            text: w.text.clone(),
                            score: w.priority + boost,
                            source: CandidateSource::Dictionary,
                        });
                    }
                }
            }
        }
        matches
    }
}

// MARK: - EmojiSuggestions

struct EmojiData {
    single_word: HashMap<&'static str, &'static str>,
    two_word: HashMap<&'static str, &'static str>,
    prefix_index: HashMap<String, Vec<&'static str>>,
}

static EMOJI_DATA: LazyLock<EmojiData> = LazyLock::new(|| {
    let single_word: HashMap<&'static str, &'static str> =
        generated_data::EMOJI_SINGLE_WORD.iter().copied().collect();
    let two_word: HashMap<&'static str, &'static str> =
        generated_data::EMOJI_TWO_WORD.iter().copied().collect();

    let mut ordered: Vec<&'static str> = Vec::new();
    let mut kws_by_emoji: HashMap<&'static str, HashSet<String>> = HashMap::new();
    let mut register = |emoji: &'static str, raw_kw: &str| {
        if !kws_by_emoji.contains_key(emoji) {
            ordered.push(emoji);
            kws_by_emoji.insert(emoji, HashSet::new());
        }
        let lower = raw_kw.to_lowercase();
        let folded = text_converter::strip_vietnamese_accents(&lower);
        let set = kws_by_emoji.get_mut(emoji).unwrap();
        set.insert(lower);
        set.insert(folded.clone());
        for tok in folded.split(' ') {
            if tok.chars().count() >= 2 {
                set.insert(tok.to_string());
            }
        }
    };

    for &(title, emojis) in generated_data::EMOJI_CATEGORIES {
        for &e in emojis {
            register(e, title);
        }
    }
    for &(kw, e) in generated_data::EMOJI_SINGLE_WORD {
        register(e, kw);
    }
    for &(kw, e) in generated_data::EMOJI_TWO_WORD {
        register(e, kw);
    }
    for &(e, tags) in generated_data::EMOJI_EXTRA_TAGS {
        register(e, tags);
    }

    let mut prefix_index: HashMap<String, Vec<&'static str>> = HashMap::new();
    let mut seen_per_prefix: HashMap<String, HashSet<&'static str>> = HashMap::new();
    for emoji in ordered {
        let mut kws: Vec<&String> = kws_by_emoji[emoji].iter().collect();
        kws.sort();
        for kw in kws {
            if kw.is_empty() {
                continue;
            }
            let mut pfx = String::new();
            for (len, ch) in kw.chars().enumerate() {
                if len >= 8 {
                    break;
                }
                pfx.push(ch);
                if seen_per_prefix.entry(pfx.clone()).or_default().insert(emoji) {
                    prefix_index.entry(pfx.clone()).or_default().push(emoji);
                }
            }
        }
    }

    EmojiData {
        single_word,
        two_word,
        prefix_index,
    }
});

fn emoji_match(before: &[String], prefix: &str) -> Option<&'static str> {
    let data = &*EMOJI_DATA;
    if !prefix.is_empty() {
        if prefix.chars().count() < 2 {
            return None;
        }
        return data.single_word.get(prefix.to_lowercase().as_str()).copied();
    }
    let last = before.last()?;
    if before.len() >= 2 {
        let pair = format!("{} {}", before[before.len() - 2], last);
        if let Some(&e) = data.two_word.get(pair.as_str()) {
            return Some(e);
        }
    }
    data.single_word.get(last.as_str()).copied()
}

fn emoji_shortcode_matches(token: &str, limit: usize) -> Vec<&'static str> {
    let len = token.chars().count();
    if limit == 0 || !token.starts_with(':') || !(3..=24).contains(&len) {
        return Vec::new();
    }
    let mut query = &token[1..];
    if let Some(stripped) = query.strip_suffix(':') {
        query = stripped;
    }
    if query.chars().count() < 2 || !query.chars().all(|c| c.is_alphabetic() || c == '_') {
        return Vec::new();
    }
    let lower = query.replace('_', " ").to_lowercase();
    let folded = text_converter::strip_vietnamese_accents(&lower);
    if folded.is_empty() {
        return Vec::new();
    }

    let data = &*EMOJI_DATA;
    let mut results = Vec::with_capacity(limit);
    let mut seen = HashSet::new();
    if let Some(&primary) = data
        .two_word
        .get(lower.as_str())
        .or_else(|| data.two_word.get(folded.as_str()))
        .or_else(|| data.single_word.get(lower.as_str()))
        .or_else(|| data.single_word.get(folded.as_str()))
    {
        seen.insert(primary);
        results.push(primary);
        if results.len() == limit {
            return results;
        }
    }
    if folded.chars().count() <= 8 {
        if let Some(indexed) = data.prefix_index.get(&folded) {
            for &e in indexed {
                if seen.insert(e) {
                    results.push(e);
                    if results.len() == limit {
                        return results;
                    }
                }
            }
        }
    }
    results
}

// MARK: - HomophoneHints

static HOMOPHONES: LazyLock<HashMap<&'static str, &'static str>> = LazyLock::new(|| {
    generated_data::HOMOPHONE_PAIRS.iter().copied().collect()
});

fn homophone_match(text: &str) -> Option<(String, usize, bool, String)> {
    if text.is_empty() {
        return None;
    }
    let trailing_space = text.ends_with(' ');
    let core = if trailing_space {
        &text[..text.len() - 1]
    } else {
        text
    };
    if !core.chars().last().map(|c| c.is_alphabetic()).unwrap_or(false) {
        return None;
    }
    let chars: Vec<char> = core.chars().collect();
    let mut word_starts: Vec<usize> = Vec::with_capacity(3);
    let mut cursor = chars.len();
    for k in 0..3 {
        let mut w_start = cursor;
        while w_start > 0 && chars[w_start - 1].is_alphabetic() {
            w_start -= 1;
        }
        if w_start >= cursor {
            break;
        }
        word_starts.push(w_start);
        if k < 2 {
            if w_start == 0 || chars[w_start - 1] != ' ' {
                break;
            }
            cursor = w_start - 1;
        }
    }
    if word_starts.len() < 2 {
        return None;
    }

    // Try 3-word match first (fixes `vô hình chung`, `lổi chính tả`, etc.), then 2-word match.
    for take in (2..=word_starts.len()).rev() {
        let start = word_starts[take - 1];
        if start > 0 && (chars[start - 1].is_alphabetic() || chars[start - 1].is_numeric()) {
            continue;
        }
        let slice: String = chars[start..].iter().collect();
        let lower = text_converter::lowercase_vietnamese(&slice);
        let Some(&fixed) = HOMOPHONES.get(lower.as_str()) else {
            continue;
        };
        if fixed == lower {
            continue;
        }
        let is_all_upper = slice.chars().count() > 1
            && slice == text_converter::uppercase_vietnamese(&slice)
            && slice != lower;
        let formatted = if is_all_upper {
            text_converter::uppercase_vietnamese(fixed)
        } else if slice.chars().next().map(|c| c.is_uppercase()).unwrap_or(false) {
            let mut fc = fixed.chars();
            let h = fc.next().unwrap();
            let mut out = text_converter::uppercase_vietnamese(&h.to_string());
            out.push_str(fc.as_str());
            out
        } else {
            fixed.to_string()
        };
        let matched_suffix = if trailing_space {
            format!("{slice} ")
        } else {
            slice
        };
        let utf16_len = matched_suffix.encode_utf16().count();
        return Some((formatted, utf16_len, trailing_space, matched_suffix));
    }
    None
}

fn is_leading_punct(ch: char) -> bool {
    matches!(ch, '(' | '[' | '{' | '"' | '\'' | '“' | '‘' | '«' | '—' | '-')
}

fn is_trailing_punct(ch: char) -> bool {
    matches!(ch, ',' | '.' | '!' | '?' | ';' | ':' | ')' | ']' | '}' | '"' | '\'' | '”' | '’' | '»' | '…')
}

struct TokenSlice<'a> {
    raw: &'a str,
    leading: &'a str,
    core: &'a str,
    trailing: &'a str,
    eligible: bool,
}

fn split_token(token: &str) -> TokenSlice<'_> {
    if token.contains("://")
        || token.contains('@')
        || token.contains('/')
        || token.contains('\\')
        || token.contains('_')
        || token.contains('$')
        || token.bytes().any(|b| b.is_ascii_digit())
    {
        return TokenSlice {
            raw: token,
            leading: "",
            core: "",
            trailing: "",
            eligible: false,
        };
    }
    let mut start = 0usize;
    for (idx, ch) in token.char_indices() {
        if is_leading_punct(ch) {
            start = idx + ch.len_utf8();
        } else {
            break;
        }
    }
    let mut end = token.len();
    while end > start {
        if let Some((idx, ch)) = token[start..end].char_indices().next_back() {
            if is_trailing_punct(ch) {
                end = start + idx;
            } else {
                break;
            }
        } else {
            break;
        }
    }
    let core = &token[start..end];
    let eligible = !core.is_empty() && core.chars().all(|c| c.is_alphabetic());
    TokenSlice {
        raw: token,
        leading: &token[..start],
        core: if eligible { core } else { "" },
        trailing: &token[end..],
        eligible,
    }
}

fn preserve_case(original: &str, fixed: &str, lower: &str) -> String {
    let is_all_upper = original.chars().count() > 1
        && original == text_converter::uppercase_vietnamese(original)
        && original != lower;
    if is_all_upper {
        return text_converter::uppercase_vietnamese(fixed);
    }
    let orig_words: Vec<&str> = original.split(' ').filter(|w| !w.is_empty()).collect();
    let is_title_case = orig_words.len() >= 2
        && orig_words
            .iter()
            .all(|w| w.chars().next().map(|c| c.is_uppercase()).unwrap_or(false));
    if is_title_case {
        return text_converter::title_case_vietnamese(fixed);
    }
    if original.chars().next().map(|c| c.is_uppercase()).unwrap_or(false) {
        let mut fc = fixed.chars();
        if let Some(h) = fc.next() {
            let mut out = text_converter::uppercase_vietnamese(&h.to_string());
            out.push_str(fc.as_str());
            return out;
        }
    }
    fixed.to_string()
}

/// Scans an entire Vietnamese passage in O(N) time and corrects unambiguous 3-word and 2-word
/// homophone/spelling errors from `HOMOPHONE_PAIRS`, preserving whitespace, punctuation,
/// URLs, emails, code identifiers, numbers, and capitalization.
pub fn proofread_homophones(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let mut tokens: Vec<TokenSlice<'_>> = Vec::new();
    let mut spaces: Vec<&str> = Vec::new();
    let mut iter = text.char_indices().peekable();
    while let Some(&(start, ch)) = iter.peek() {
        if ch.is_whitespace() {
            let ws_start = start;
            while let Some(&(_, c)) = iter.peek() {
                if c.is_whitespace() {
                    iter.next();
                } else {
                    break;
                }
            }
            let ws_end = iter.peek().map(|&(i, _)| i).unwrap_or(text.len());
            if tokens.is_empty() {
                spaces.push(&text[ws_start..ws_end]);
            }
        } else {
            let tok_start = start;
            while let Some(&(_, c)) = iter.peek() {
                if !c.is_whitespace() {
                    iter.next();
                } else {
                    break;
                }
            }
            let tok_end = iter.peek().map(|&(i, _)| i).unwrap_or(text.len());
            tokens.push(split_token(&text[tok_start..tok_end]));

            let ws_start = tok_end;
            while let Some(&(_, c)) = iter.peek() {
                if c.is_whitespace() {
                    iter.next();
                } else {
                    break;
                }
            }
            let ws_end = iter.peek().map(|&(i, _)| i).unwrap_or(text.len());
            spaces.push(&text[ws_start..ws_end]);
        }
    }
    if tokens.is_empty() {
        return text.to_string();
    }

    let has_leading_ws = spaces.len() > tokens.len();
    let mut out = String::with_capacity(text.len());
    if has_leading_ws {
        out.push_str(spaces[0]);
    }
    let ws_offset = if has_leading_ws { 1 } else { 0 };

    let mut idx = 0usize;
    while idx < tokens.len() {
        let t0 = &tokens[idx];
        // Try 3-word window first.
        if idx + 2 < tokens.len()
            && t0.eligible
            && tokens[idx + 1].eligible
            && tokens[idx + 2].eligible
            && spaces[ws_offset + idx] == " "
            && spaces[ws_offset + idx + 1] == " "
            && t0.trailing.is_empty()
            && tokens[idx + 1].leading.is_empty()
            && tokens[idx + 1].trailing.is_empty()
            && tokens[idx + 2].leading.is_empty()
        {
            let orig = format!("{} {} {}", t0.core, tokens[idx + 1].core, tokens[idx + 2].core);
            let lower = text_converter::lowercase_vietnamese(&orig);
            if let Some(&fixed) = HOMOPHONES.get(lower.as_str()) {
                if fixed != lower {
                    out.push_str(t0.leading);
                    out.push_str(&preserve_case(&orig, fixed, &lower));
                    out.push_str(tokens[idx + 2].trailing);
                    out.push_str(spaces[ws_offset + idx + 2]);
                    idx += 3;
                    continue;
                }
            }
        }
        // Fall back to 2-word window.
        if idx + 1 < tokens.len()
            && t0.eligible
            && tokens[idx + 1].eligible
            && spaces[ws_offset + idx] == " "
            && t0.trailing.is_empty()
            && tokens[idx + 1].leading.is_empty()
        {
            let orig = format!("{} {}", t0.core, tokens[idx + 1].core);
            let lower = text_converter::lowercase_vietnamese(&orig);
            if let Some(&fixed) = HOMOPHONES.get(lower.as_str()) {
                if fixed != lower {
                    out.push_str(t0.leading);
                    out.push_str(&preserve_case(&orig, fixed, &lower));
                    out.push_str(tokens[idx + 1].trailing);
                    out.push_str(spaces[ws_offset + idx + 1]);
                    idx += 2;
                    continue;
                }
            }
        }
        out.push_str(t0.raw);
        out.push_str(spaces[ws_offset + idx]);
        idx += 1;
    }
    out
}

// MARK: - CodeCompletion

const CODE_KEYWORDS: &[&str] = &[
    "async", "await", "actor", "associatedtype", "break", "case", "catch", "class", "const",
    "continue", "default", "defer", "def", "deinit", "delete", "do", "elif", "else", "enum",
    "except", "export", "extension", "false", "fileprivate", "final", "finally", "for", "from",
    "func", "function", "guard", "if", "import", "in", "init", "interface", "internal", "is",
    "let", "mut", "namespace", "new", "nil", "nonisolated", "null", "open", "override", "package",
    "private", "protocol", "public", "raise", "repeat", "required", "return", "self", "some",
    "static", "struct", "super", "switch", "throw", "throws", "true", "try", "type", "typealias",
    "typeof", "var", "void", "weak", "where", "while", "yield",
];

const CODE_STARTERS: &[&str] = &[
    "let", "var", "const", "func", "function", "class", "struct", "enum", "protocol", "extension",
    "def", "import", "from", "return", "await", "async", "guard", "export", "public", "private",
];

#[inline]
fn is_ident_char(ch: char) -> bool {
    ch.is_ascii_alphanumeric() || ch == '_' || ch == '$'
}

fn is_identifier(word: &str) -> bool {
    let Some(first) = word.chars().next() else {
        return false;
    };
    !first.is_ascii_digit() && word.len() <= 80 && word.chars().all(is_ident_char)
}

fn code_members(receiver: &str) -> &'static [&'static str] {
    match receiver {
        "JSON" => &["parse", "stringify"],
        "console" => &["log", "error", "warn", "info", "debug"],
        "Math" => &["abs", "ceil", "floor", "max", "min", "round", "sqrt"],
        _ => &[],
    }
}

struct CodeContext {
    identifiers: Vec<String>,
    inside_text: bool,
    has_code: bool,
}

fn inspect_code(before: &str) -> CodeContext {
    let chars: Vec<char> = before.chars().collect();
    let mut identifiers = Vec::new();
    let mut quote: Option<char> = None;
    let mut escaped = false;
    let mut line_comment = false;
    let mut block_comment = false;
    let mut token = String::new();
    let mut code_line = String::new();

    let flush = |token: &mut String, idents: &mut Vec<String>| {
        if is_identifier(token) {
            idents.push(token.clone());
        }
        token.clear();
    };

    let mut i = 0;
    while i < chars.len() {
        let ch = chars[i];
        let next = chars.get(i + 1).copied();
        if line_comment {
            if matches!(ch, '\n' | '\r') {
                line_comment = false;
                code_line.clear();
            }
        } else if block_comment {
            if ch == '*' && next == Some('/') {
                block_comment = false;
                i += 1;
            }
        } else if let Some(delim) = quote {
            if escaped {
                escaped = false;
            } else if ch == '\\' {
                escaped = true;
            } else if ch == delim {
                quote = None;
            }
        } else if ch == '/' && next == Some('/') {
            flush(&mut token, &mut identifiers);
            line_comment = true;
            i += 1;
        } else if ch == '/' && next == Some('*') {
            flush(&mut token, &mut identifiers);
            block_comment = true;
            i += 1;
        } else if ch == '#' {
            flush(&mut token, &mut identifiers);
            line_comment = true;
        } else if matches!(ch, '"' | '\'' | '`') {
            flush(&mut token, &mut identifiers);
            quote = Some(ch);
        } else {
            if is_ident_char(ch) {
                token.push(ch);
            } else {
                flush(&mut token, &mut identifiers);
            }
            if matches!(ch, '\n' | '\r') {
                code_line.clear();
            } else {
                code_line.push(ch);
            }
        }
        i += 1;
    }
    flush(&mut token, &mut identifiers);

    let first_word = code_line
        .split(|c: char| !c.is_alphabetic())
        .find(|s| !s.is_empty())
        .unwrap_or("");
    let has_code = CODE_STARTERS.contains(&first_word)
        || code_line.contains(" = ")
        || code_line.contains("=>")
        || code_line.contains("->")
        || code_line.ends_with("JSON.")
        || code_line.ends_with("console.")
        || code_line.ends_with("Math.");
    CodeContext {
        identifiers,
        inside_text: line_comment || block_comment || quote.is_some(),
        has_code,
    }
}

fn code_candidates(before: &str, prefix: &str) -> Vec<WordCandidate> {
    if prefix.len() < 2 || !is_identifier(prefix) {
        return Vec::new();
    }
    let ctx = inspect_code(before);
    if ctx.inside_text {
        return Vec::new();
    }
    let mut words: Vec<(String, CandidateSource, i32)> = Vec::new();
    if let Some(stem) = before.strip_suffix('.') {
        let rev: String = stem.chars().rev().take_while(|&c| is_ident_char(c)).collect();
        let receiver: String = rev.chars().rev().collect();
        for &m in code_members(&receiver) {
            words.push((m.to_string(), CandidateSource::Keyword, 1_000));
        }
    } else {
        for (idx, ident) in ctx.identifiers.into_iter().rev().enumerate() {
            words.push((ident, CandidateSource::Identifier, 3_000 - idx as i32));
        }
        for &kw in CODE_KEYWORDS {
            words.push((kw.to_string(), CandidateSource::Keyword, 500));
        }
    }
    words
        .into_iter()
        .filter(|(text, _, _)| text.starts_with(prefix) && text != prefix)
        .map(|(text, source, score)| WordCandidate::simple(text, source, score, false))
        .collect()
}

// MARK: - SemanticRanker

struct TopicProfile {
    topic_id: u8,
    context_cues: HashSet<&'static str>,
    boosted_words: HashSet<&'static str>,
}

static SEMANTIC_PROFILES: LazyLock<Vec<TopicProfile>> = LazyLock::new(|| {
    generated_data::SEMANTIC_PROFILES
        .iter()
        .map(|&(topic_id, cues, boosted)| TopicProfile {
            topic_id,
            context_cues: cues.iter().copied().collect(),
            boosted_words: boosted.iter().copied().collect(),
        })
        .collect()
});

fn extract_folded_sentence_tokens(text: &str, limit: usize) -> Vec<String> {
    let mut start = 0usize;
    for (idx, ch) in text.char_indices().rev() {
        if matches!(ch, '.' | '!' | '?' | '\n' | '\r' | ';') {
            start = idx + ch.len_utf8();
            break;
        }
    }
    let words: Vec<&str> = text[start..]
        .split(|c: char| !c.is_alphabetic() && !c.is_numeric())
        .filter(|s| !s.is_empty())
        .collect();
    let skip = words.len().saturating_sub(limit);
    words[skip..].iter().map(|w| spelling::lookup_key(w)).collect()
}

fn infer_domain(folded_tokens: &[String]) -> Option<Domain> {
    if folded_tokens.len() < 2 {
        return None;
    }
    let mut best_topic: Option<u8> = None;
    let mut best_hits = 1usize;
    for p in &*SEMANTIC_PROFILES {
        let hits = folded_tokens
            .iter()
            .filter(|t| p.context_cues.contains(t.as_str()))
            .count();
        if hits > best_hits {
            best_hits = hits;
            best_topic = Some(p.topic_id);
        }
    }
    match best_topic {
        Some(2) => Some(Domain::Technology),
        Some(0 | 1 | 3 | 4) => Some(Domain::Business),
        Some(5) => Some(Domain::Health),
        Some(6) => Some(Domain::Education),
        _ => None,
    }
}

fn semantic_rerank(mut candidates: Vec<WordCandidate>, folded_before: &[String]) -> Vec<WordCandidate> {
    if candidates.len() <= 1 || folded_before.len() < 3 {
        return candidates;
    }
    let wider = &folded_before[..folded_before.len() - 1];
    let mut topic_scores: HashMap<u8, i32> = HashMap::new();
    for p in &*SEMANTIC_PROFILES {
        let hits = wider
            .iter()
            .filter(|t| p.context_cues.contains(t.as_str()))
            .count();
        if hits >= 2 {
            topic_scores.insert(p.topic_id, hits as i32);
        }
    }
    if topic_scores.is_empty() {
        return candidates;
    }
    for cand in &mut candidates {
        if cand.score >= 2_100 || cand.source == CandidateSource::Emoji {
            continue;
        }
        let lower = cand.text.to_lowercase();
        let mut bonus = 0i32;
        for p in &*SEMANTIC_PROFILES {
            if let Some(&hits) = topic_scores.get(&p.topic_id) {
                if p.boosted_words.contains(lower.as_str()) {
                    bonus = bonus.max((140 + hits * 45).min(360));
                }
            }
        }
        cand.score += bonus;
    }
    candidates.sort_by(|a, b| b.score.cmp(&a.score).then_with(|| a.text.cmp(&b.text)));
    candidates
}

// MARK: - WordPrediction Pipeline

#[derive(PartialEq, Eq)]
enum Policy {
    Prose,
    Code,
    Suppressed,
}

fn suffix_chars(s: &str, count: usize) -> &str {
    let total = s.chars().count();
    if total <= count {
        return s;
    }
    let skip = total - count;
    let byte_idx = s.char_indices().nth(skip).map(|(i, _)| i).unwrap_or(0);
    &s[byte_idx..]
}

fn trailing_non_ws_token(text: &str) -> Option<&str> {
    let last = text.chars().last()?;
    if last.is_whitespace() {
        return None;
    }
    for (idx, ch) in text.char_indices().rev() {
        if ch.is_whitespace() {
            let tok = &text[idx + ch.len_utf8()..];
            return if tok.is_empty() { None } else { Some(tok) };
        }
    }
    if text.is_empty() { None } else { Some(text) }
}

fn prose_words(before: &str) -> Vec<String> {
    let mut start = 0usize;
    for (idx, ch) in before.char_indices().rev() {
        if matches!(ch, '\n' | '\r') || !(ch.is_alphabetic() || ch.is_whitespace()) {
            start = idx + ch.len_utf8();
            break;
        }
    }
    let slice = &before[start..];
    if slice.is_empty() {
        return Vec::new();
    }
    let words: Vec<&str> = slice.split_whitespace().collect();
    let skip = words.len().saturating_sub(5);
    words[skip..].iter().map(|w| w.to_lowercase()).collect()
}

fn resolve_policy(bounded: &str, before: &str) -> Policy {
    if let Some(last) = before.chars().last() {
        if last.is_alphabetic() || last.is_numeric() || last == '_' || last == '$' {
            return Policy::Suppressed;
        }
    }
    let token = trailing_non_ws_token(bounded).unwrap_or("");
    if token.contains("://")
        || token.contains('@')
        || (token.starts_with('/') && !token.starts_with("//"))
        || token.starts_with("./")
        || token.starts_with("../")
        || token.starts_with("~/")
        || token.contains('\\')
    {
        return Policy::Suppressed;
    }
    let code = inspect_code(before);
    if code.has_code && !code.inside_text {
        return Policy::Code;
    }
    match before.chars().last() {
        None => Policy::Prose,
        Some(c) if c.is_whitespace() || matches!(c, '(' | '[' | '{' | '"' | '\'' | '“' | '‘') => {
            Policy::Prose
        }
        _ => Policy::Suppressed,
    }
}

pub fn suggest(
    context: &str,
    prefix: &str,
    shortcuts: Option<&Shortcuts>,
    raw_prefix: Option<&str>,
    limit: usize,
) -> Vec<WordCandidate> {
    suggest_with_options(context, prefix, shortcuts, raw_prefix, limit, false)
}

pub fn suggest_with_options(
    context: &str,
    prefix: &str,
    shortcuts: Option<&Shortcuts>,
    raw_prefix: Option<&str>,
    limit: usize,
    complete_phrases: bool,
) -> Vec<WordCandidate> {
    suggest_with_packs(context, prefix, shortcuts, raw_prefix, limit, complete_phrases, 0)
}

pub fn suggest_with_packs(
    context: &str,
    prefix: &str,
    shortcuts: Option<&Shortcuts>,
    raw_prefix: Option<&str>,
    limit: usize,
    complete_phrases: bool,
    pack_mask: u8,
) -> Vec<WordCandidate> {
    let lexicon = lexicon_for_mask(pack_mask);
    if limit == 0 || prefix.chars().count() > 80 {
        return Vec::new();
    }
    if !context.ends_with(prefix) {
        return Vec::new();
    }
    let bounded = suffix_chars(context, CONTEXT_LIMIT);

    // 1. Utility tokens (=calc dual-output, :emoji shortcodes)
    if let Some(tok) = trailing_non_ws_token(bounded) {
        if prefix.is_empty() || tok.ends_with(prefix) {
            if tok.starts_with('=') {
                if let Some(result) = vietnamese_numbers::inline_calculate(tok) {
                    let utf16_len = tok.encode_utf16().count() as i32;
                    let mut out = vec![WordCandidate {
                        text: result.clone(),
                        source: CandidateSource::Calculation,
                        score: 2_500,
                        appends_space: false,
                        replacement_utf16_len: Some(utf16_len),
                        expected_replaced_suffix: Some(tok.to_string()),
                    }];
                    if limit >= 2 {
                        if let Some(spelled) = vietnamese_numbers::spell_out(&result) {
                            if spelled.chars().count() <= 80 {
                                out.push(WordCandidate {
                                    text: spelled,
                                    source: CandidateSource::Calculation,
                                    score: 2_450,
                                    appends_space: false,
                                    replacement_utf16_len: Some(utf16_len),
                                    expected_replaced_suffix: Some(tok.to_string()),
                                });
                            }
                        }
                    }
                    return out;
                }
            }
            if tok.starts_with(':') && !tok.contains("://") {
                let emojis = emoji_shortcode_matches(tok, limit);
                if !emojis.is_empty() {
                    let utf16_len = tok.encode_utf16().count() as i32;
                    return emojis
                        .into_iter()
                        .enumerate()
                        .map(|(idx, emoji)| WordCandidate {
                            text: emoji.to_string(),
                            source: CandidateSource::Emoji,
                            score: 2_300 - idx as i32,
                            appends_space: true,
                            replacement_utf16_len: Some(utf16_len),
                            expected_replaced_suffix: Some(tok.to_string()),
                        })
                        .collect();
                }
            }
        }
    }

    let before = &bounded[..bounded.len() - prefix.len()];
    let policy = resolve_policy(bounded, before);
    let mut folded_tokens = Vec::new();

    let candidates: Vec<WordCandidate> = match policy {
        Policy::Suppressed => return Vec::new(),
        Policy::Code => code_candidates(before, prefix),
        Policy::Prose => {
            let previous = prose_words(before);
            folded_tokens = extract_folded_sentence_tokens(before, 20);
            let effective_domain = infer_domain(&folded_tokens);
            let lower_prefix = prefix.to_lowercase();
            let cap = prefix.chars().next().map(|c| c.is_uppercase()).unwrap_or(false);
            let upper = prefix.chars().count() > 1
                && prefix != lower_prefix
                && prefix == prefix.to_uppercase();

            let local: Vec<WordCandidate> = lexicon
                .matches(&previous, prefix, effective_domain, complete_phrases)
                .into_iter()
                .filter_map(|m| {
                    let text = format_match(&m.text, prefix, &lower_prefix, cap, upper)?;
                    Some(WordCandidate::simple(text, m.source, m.score, true))
                })
                .collect();

            let emoji: Vec<WordCandidate> = emoji_match(&previous, prefix)
                .into_iter()
                .map(|e| WordCandidate::simple(e.to_string(), CandidateSource::Emoji, -100, true))
                .collect();

            let homophone: Vec<WordCandidate> = if prefix.is_empty() {
                homophone_match(bounded)
                    .into_iter()
                    .map(|(corr, utf16_len, trailing_space, suffix)| WordCandidate {
                        text: corr,
                        source: CandidateSource::Correction,
                        score: 2_100,
                        appends_space: trailing_space,
                        replacement_utf16_len: Some(utf16_len as i32),
                        expected_replaced_suffix: Some(suffix),
                    })
                    .collect()
            } else {
                Vec::new()
            };

            let shortcut_matches: Vec<WordCandidate> = if prefix.is_empty() {
                Vec::new()
            } else {
                shortcuts
                    .map(|s| s.candidate_expansions(prefix, raw_prefix, 2))
                    .unwrap_or_default()
                    .into_iter()
                    .enumerate()
                    .map(|(idx, exp)| {
                        WordCandidate::simple(exp, CandidateSource::Phrase, 2_400 - idx as i32, true)
                    })
                    .collect()
            };

            let teencode_matches: Vec<WordCandidate> = if prefix.is_empty() {
                Vec::new()
            } else {
                teencode::suggestions(prefix, 2)
                    .into_iter()
                    .enumerate()
                    .map(|(idx, sug)| {
                        WordCandidate::simple(sug, CandidateSource::Correction, 850 - idx as i32, true)
                    })
                    .collect()
            };

            let mut phrases: Vec<WordCandidate> = Vec::new();
            phrases.extend(shortcut_matches);
            phrases.extend(homophone);
            phrases.extend(local.iter().filter(|c| c.source == CandidateSource::Phrase).cloned());

            if !phrases.is_empty() {
                if prefix.is_empty() {
                    phrases.extend(emoji);
                }
                phrases
            } else {
                if complete_phrases && !prefix.is_empty() && teencode_matches.is_empty() {
                    let has_diacritic = spelling::lookup_key(prefix) != lower_prefix;
                    if (prefix.chars().count() < 3 && !has_diacritic) || lexicon.contains_exact_word(prefix) {
                        return Vec::new();
                    }
                }
                let mut all = local;
                all.extend(teencode_matches);
                all.extend(emoji);
                all
            }
        }
    };

    let mut sorted = candidates;
    sorted.sort_by(|a, b| b.score.cmp(&a.score).then_with(|| a.text.cmp(&b.text)));

    let mut seen = HashSet::new();
    let dedup: Vec<WordCandidate> = sorted
        .into_iter()
        .filter(|c| {
            let key = if c.appends_space {
                c.text.to_lowercase()
            } else {
                c.text.clone()
            };
            seen.insert(key)
        })
        .collect();

    let reranked = if policy == Policy::Prose {
        semantic_rerank(dedup, &folded_tokens)
    } else {
        dedup
    };
    reranked.into_iter().take(limit.min(32)).collect()
}
