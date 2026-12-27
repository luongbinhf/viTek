//! Vietnamese smart punctuation matching `Sources/VitekSession/SmartPunctuation.swift`.

use crate::text_converter;

const NON_TERMINAL_ABBREVS: &[&str] = &[
    "tp", "ts", "pgs", "ths", "ks", "bs", "gs", "cn", "vd", "stt", "tr", "đc", "dc",
    "mr", "mrs", "ms", "dr", "prof", "vs", "etc", "eg", "ie", "vv", "v",
];

const ACCENTED_Q_ENDINGS: &[&str] = &["nhỉ", "hả", "hử", "chăng", "chứ", "à"];
const UNACCENTED_Q_ENDINGS: &[&str] = &["nhi", "ha", "hu", "chang"];

const NON_QUESTION_PHRASES: &[&str] = &[
    "khong sao", "khong co gi", "khong dau", "khong gi", "khong lam sao",
    "khong can gi", "chang sao", "cha sao", "chua sao", "chang co gi", "cha co gi",
];

const Q_POLITE_ENDINGS: &[&str] = &["vay", "the", "day", "nhi", "nha", "nhe", "a", "oi", "roi", "ta"];
const NON_Q_PREV: &[&str] = &["toi", "minh", "em", "anh", "chi", "no", "ho", "cung", "deu", "van"];

const ACCENTED_INTERROGATIVES: &[&str] = &["sao", "đâu", "gì", "ai", "nào", "mấy", "bao", "không", "chưa"];
const UNACCENTED_INTERROGATIVES: &[&str] = &["sao", "dau", "gi", "ai", "nao", "may", "bao", "khong", "chua"];

const QUESTION_PHRASES: &[&str] = &[
    "bao nhieu", "bao lau", "bao gio", "may gio", "tai sao", "vi sao",
    "nhu the nao", "the nao", "o dau", "khi nao", "lam sao", "co phai",
    "phai khong", "duoc khong", "dung khong", "hay khong", "hay chua",
    "co gi", "lam gi", "cai gi", "luc nao", "hom nao", "ngay nao",
    "that sao", "the sao", "vay sao", "ra sao", "sao vay", "sao the",
    "sao lai", "sao khong", "sao chua", "sao roi",
];

const COMMA_CONNECTORS: &[&str] = &[
    "tuy nhien", "vi vay", "do do", "ngoai ra", "mat khac", "ben canh do",
    "dac biet la", "vi du nhu", "noi chung", "nhung ma", "nguoc lai", "hon nua",
    "dong thoi", "cho nen", "the nhung", "mac du",
];

pub fn should_capitalize_next(context: &str) -> bool {
    if context.is_empty() {
        return true;
    }
    let Some(last) = context.chars().last() else {
        return true;
    };
    if matches!(last, '\n' | '\r') {
        return true;
    }
    if !matches!(last, ' ' | '\t') {
        return false;
    }
    let before_space = context.trim_end_matches(|c| c == ' ' || c == '\t');
    let Some(terminal) = before_space.chars().last() else {
        return true;
    };
    if matches!(terminal, '\n' | '\r') {
        return true;
    }
    let effective_end = if matches!(terminal, '"' | '”' | '’' | ')') {
        let mut iter = before_space.chars();
        iter.next_back();
        let inner = iter.as_str();
        if matches!(inner.chars().last(), Some('.' | '!' | '?' | '…')) {
            inner
        } else {
            return false;
        }
    } else if matches!(terminal, '.' | '!' | '?' | '…') {
        before_space
    } else {
        return false;
    };

    if effective_end.ends_with('.') {
        let without_dot = &effective_end[..effective_end.len() - 1];
        if !without_dot.ends_with('.') {
            let raw_tok = trailing_word_token(without_dot).to_lowercase();
            let normalized = raw_tok.replace('.', "");
            if NON_TERMINAL_ABBREVS.contains(&raw_tok.as_str())
                || NON_TERMINAL_ABBREVS.contains(&normalized.as_str())
            {
                return false;
            }
        }
    }
    true
}

pub fn double_space_punctuation(clause_before_space: &str) -> &'static str {
    if is_likely_vietnamese_question(clause_before_space) {
        "? "
    } else {
        ". "
    }
}

pub fn should_snap_punctuation_left(key: char, context_before_caret: &str) -> bool {
    if !matches!(key, ',' | '.' | '!' | '?' | ';' | ':') {
        return false;
    }
    let Some(without_space) = context_before_caret.strip_suffix(' ') else {
        return false;
    };
    matches!(
        without_space.chars().last(),
        Some(c) if c.is_alphabetic() || c.is_numeric() || matches!(c, ')' | ']' | '”')
    )
}

pub fn is_likely_vietnamese_question(text: &str) -> bool {
    let clause = extract_last_clause(text);
    let raw_tokens: Vec<String> = clause
        .split(|c: char| !c.is_alphabetic() && !c.is_numeric())
        .filter(|s| !s.is_empty())
        .map(text_converter::lowercase_vietnamese)
        .collect();
    if raw_tokens.is_empty() {
        return false;
    }
    let tokens: Vec<String> = raw_tokens
        .iter()
        .map(|s| text_converter::strip_vietnamese_accents(s))
        .collect();
    let has_accents = raw_tokens != tokens;
    let raw_last = raw_tokens.last().unwrap();
    let last = tokens.last().unwrap();
    let prev = if tokens.len() >= 2 {
        Some(tokens[tokens.len() - 2].as_str())
    } else {
        None
    };
    let joined = tokens.join(" ");

    if has_accents {
        if ACCENTED_Q_ENDINGS.contains(&raw_last.as_str()) {
            return true;
        }
    } else if UNACCENTED_Q_ENDINGS.contains(&last.as_str()) {
        return true;
    }

    if NON_QUESTION_PHRASES.iter().any(|p| contains_phrase(&joined, p)) {
        return false;
    }

    if (last == "khong" || last == "chua") && tokens.len() >= 2 {
        if let Some(p) = prev {
            if !NON_Q_PREV.contains(&p) {
                return true;
            }
        }
    }

    if Q_POLITE_ENDINGS.contains(&last.as_str()) && tokens.len() >= 2 {
        let has_interrogative = raw_tokens
            .iter()
            .zip(tokens.iter())
            .any(|(r, f)| is_interrogative(r, f, has_accents));
        if has_interrogative {
            return true;
        }
    }

    if QUESTION_PHRASES.iter().any(|p| contains_phrase(&joined, p)) {
        return true;
    }

    if tokens.len() <= 12 {
        if has_accents {
            if raw_tokens.iter().any(|t| t == "đâu" || t == "gì") {
                return true;
            }
        } else if tokens.iter().any(|t| t == "gi") {
            return true;
        }
        if matches!(tokens[0].as_str(), "ai" | "sao" | "may") {
            return true;
        }
    }
    false
}

pub fn auto_punctuate_passage(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = text_converter::normalize_nfc(text)
        .replace("\r\n", "\n")
        .replace('\r', "\n");
    let mut lines = Vec::new();
    for line in normalized.split('\n') {
        let trimmed = line.trim_matches(|c| c == ' ' || c == '\t');
        if trimmed.is_empty() {
            lines.push(String::new());
            continue;
        }
        let mut processed = insert_connector_commas(trimmed);
        processed = capitalize_sentences(&processed);
        processed = ensure_terminal_punctuation(&processed);
        lines.push(processed);
    }
    lines.join("\n")
}

fn is_interrogative(raw: &str, folded: &str, accented_clause: bool) -> bool {
    if accented_clause {
        ACCENTED_INTERROGATIVES.contains(&raw)
    } else {
        UNACCENTED_INTERROGATIVES.contains(&folded)
    }
}

fn extract_last_clause(text: &str) -> &str {
    for (idx, ch) in text.char_indices().rev() {
        if matches!(ch, '.' | '!' | '?' | '\n' | '\r' | ';') {
            return &text[idx + ch.len_utf8()..];
        }
    }
    text
}

fn trailing_word_token(text: &str) -> &str {
    for (idx, ch) in text.char_indices().rev() {
        if !ch.is_alphabetic() && ch != '.' {
            return &text[idx + ch.len_utf8()..];
        }
    }
    text
}

fn contains_phrase(haystack: &str, phrase: &str) -> bool {
    haystack == phrase
        || haystack.starts_with(&format!("{phrase} "))
        || haystack.ends_with(&format!(" {phrase}"))
        || haystack.contains(&format!(" {phrase} "))
}

fn insert_connector_commas(line: &str) -> String {
    let words: Vec<String> = line
        .split(|c| c == ' ' || c == '\t')
        .filter(|s| !s.is_empty())
        .map(String::from)
        .collect();
    if words.len() < 4 {
        return words.join(" ");
    }
    let lowered: Vec<String> = words.iter().map(|w| text_converter::lowercase_vietnamese(w)).collect();
    let folded: Vec<String> = lowered
        .iter()
        .map(|w| text_converter::strip_vietnamese_accents(w))
        .collect();
    let mut output = words;
    let mut i = 2;
    while i < output.len() {
        let has_punct_before = output[i - 1]
            .chars()
            .last()
            .map(|c| matches!(c, ',' | '.' | ';' | ':' | '!' | '?' | '-' | '–' | '—' | '('))
            .unwrap_or(false);
        if !has_punct_before && !is_protected_token(&output[i - 1]) && !is_protected_token(&output[i]) {
            let mut matched = false;
            if i + 2 < folded.len() {
                let three = format!("{} {} {}", folded[i], folded[i + 1], folded[i + 2]);
                if COMMA_CONNECTORS.contains(&three.as_str()) {
                    output[i - 1].push(',');
                    matched = true;
                }
            }
            if !matched && i + 1 < folded.len() {
                let two = format!("{} {}", folded[i], folded[i + 1]);
                if COMMA_CONNECTORS.contains(&two.as_str()) {
                    output[i - 1].push(',');
                    matched = true;
                }
            }
            if !matched && lowered[i] == "nhưng" && i >= 3 {
                output[i - 1].push(',');
            }
        }
        i += 1;
    }
    output.join(" ")
}

fn capitalize_sentences(line: &str) -> String {
    let mut out = Vec::new();
    let mut should_cap = true;
    for token in line.split(' ') {
        if token.is_empty() {
            out.push(String::new());
            continue;
        }
        if is_protected_token(token) {
            out.push(token.to_string());
            should_cap = ends_with_terminal_punctuation(token);
            continue;
        }
        if should_cap {
            let mut updated = String::with_capacity(token.len());
            let mut capitalized = false;
            for ch in token.chars() {
                if !capitalized && ch.is_alphabetic() {
                    updated.push_str(&text_converter::uppercase_vietnamese(&ch.to_string()));
                    capitalized = true;
                } else {
                    updated.push(ch);
                }
            }
            out.push(updated);
            should_cap = false;
        } else {
            out.push(token.to_string());
        }
        if ends_with_terminal_punctuation(token) {
            should_cap = true;
        }
    }
    out.join(" ")
}

fn is_protected_token(token: &str) -> bool {
    if token.contains("://") || token.contains('@') || token.to_lowercase().starts_with("www.") {
        return true;
    }
    if let Some(dot) = token.find('.') {
        if dot > 0 {
            if let Some(next) = token[dot + 1..].chars().next() {
                if next.is_alphabetic() {
                    let norm = token.to_lowercase().replace('.', "");
                    if !NON_TERMINAL_ABBREVS.contains(&norm.as_str()) {
                        return true;
                    }
                }
            }
        }
    }
    false
}

fn ends_with_terminal_punctuation(token: &str) -> bool {
    let core = token.trim_end_matches(|c| matches!(c, '"' | '”' | '’' | ')' | ']'));
    let Some(last) = core.chars().last() else {
        return false;
    };
    if matches!(last, '!' | '?' | '…') {
        return true;
    }
    if last != '.' {
        return false;
    }
    let without_dot = &core[..core.len() - 1];
    if without_dot.ends_with('.') {
        return true;
    }
    let raw_tok = trailing_word_token(without_dot).to_lowercase();
    let norm = raw_tok.replace('.', "");
    if NON_TERMINAL_ABBREVS.contains(&raw_tok.as_str()) || NON_TERMINAL_ABBREVS.contains(&norm.as_str()) {
        return false;
    }
    !raw_tok.is_empty()
}

fn ensure_terminal_punctuation(line: &str) -> String {
    let Some(last) = line.chars().last() else {
        return line.to_string();
    };
    if matches!(last, '.' | '!' | '?' | '…' | ':' | ';') {
        return line.to_string();
    }
    let words: Vec<&str> = line.split_whitespace().collect();
    if words.len() < 3 || is_protected_token(words.last().unwrap()) {
        return line.to_string();
    }
    if !(last.is_alphabetic() || last.is_numeric() || matches!(last, ')' | '"' | '”')) {
        return line.to_string();
    }
    let punct = if is_likely_vietnamese_question(line) { "?" } else { "." };
    format!("{line}{punct}")
}
