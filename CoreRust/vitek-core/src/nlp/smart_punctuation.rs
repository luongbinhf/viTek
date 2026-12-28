//! Vietnamese smart punctuation & interrogative intent classifier (v2)
//! matching `Sources/VitekSession/SmartPunctuation.swift`.

use crate::text_converter;

const NON_TERMINAL_ABBREVS: &[&str] = &[
    "tp", "ts", "pgs", "ths", "ks", "bs", "gs", "cn", "vd", "stt", "tr", "đc", "dc",
    "mr", "mrs", "ms", "dr", "prof", "vs", "etc", "eg", "ie", "vv", "v",
];

const VOCATIVE_AND_POLITE_TAILS: &[&str] = &[
    "a", "oi", "nhe", "nha", "ban", "anh", "chi", "em", "bac", "co", "chu", "thay", "cau",
];

const ACCENTED_Q_ENDINGS: &[&str] = &["nhỉ", "hả", "hử", "chăng", "chứ", "à"];
const UNACCENTED_Q_ENDINGS: &[&str] = &["nhi", "ha", "hu", "chang"];

const NON_Q_PREV: &[&str] = &["toi", "minh", "em", "anh", "chi", "no", "ho", "cung", "deu", "van", "tuyet"];

const APPROX_MAY_NOUNS: &[&str] = &[
    "hom", "ngay", "tuan", "thang", "nam", "lan", "ban", "anh", "chi", "dua", "nguoi", "cai",
];

const NON_QUESTION_PHRASES: &[&str] = &[
    "khong sao", "khong co gi", "khong dau", "khong gi", "khong lam sao",
    "khong can gi", "chang sao", "cha sao", "chua sao", "chang co gi", "cha co gi",
    "co gi dau", "ai cung", "ai nay", "gi cung duoc", "dau cung duoc",
    "sao cung duoc", "nao cung duoc", "di dau cung", "o dau cung", "lam gi cung",
    "bat ke", "bat cu", "mien sao", "dieu gi do", "cai gi do", "o dau do",
    "noi dau do", "can gi cu", "co gi cu", "muon gi cu", "lam gi cu",
    "khong he", "chua tung",
];

const INDIRECT_UNCERTAINTY_OPENERS: &[&str] = &[
    "toi khong biet", "minh khong biet", "em khong biet", "anh khong biet", "chi khong biet",
    "khong biet", "chua biet", "khong ro", "chua ro", "khong hieu", "chua hieu",
    "khong nho", "khong chac", "toi khong ro", "minh khong ro", "minh chua ro",
];

const QUESTION_OPENERS: &[&str] = &[
    "cho minh hoi", "cho em hoi", "cho toi hoi", "cho anh hoi", "cho chi hoi",
    "xin hoi", "ban cho hoi", "anh cho em hoi", "chi cho em hoi", "cho hoi",
    "hoi chut", "hoi ti", "lieu co", "chang le", "le nao", "co phai",
];

const Q_POLITE_ENDINGS: &[&str] = &["vay", "the", "day", "nhi", "nha", "nhe", "a", "oi", "roi", "ta", "co"];

const ACCENTED_INTERROGATIVES: &[&str] = &["sao", "đâu", "gì", "ai", "nào", "mấy", "bao", "không", "chưa"];
const UNACCENTED_INTERROGATIVES: &[&str] = &["sao", "dau", "gi", "ai", "nao", "may", "bao", "khong", "chua"];

const CHOICE_PREV_REJECT: &[&str] = &[
    "rat", "kha", "qua", "that", "cung", "van", "thuong", "khong", "chang", "cha",
    "moi", "cuc", "sieu", "bai", "phim", "sach", "truyen", "nhac", "cau", "y",
    "tuong", "noi", "viet", "hat", "ve", "choi", "hoac",
];

const CHOICE_NEXT_REJECT: &[&str] = &[
    "qua", "lam", "that", "tuyet", "ho", "di", "gap", "bi", "quen", "dung",
    "xem", "nghe", "noi", "an", "uong", "ngu", "ngoi", "den", "ve", "mac", "phai",
    "co", "duoc", "nhung", "ma", "va", "nen", "vi", "khi", "luc", "o", "trong", "tren",
    "ke", "doc", "viet", "giup", "hoi", "lo",
];

const QUESTION_PHRASES: &[&str] = &[
    "bao nhieu", "gia bao nhieu", "bao nhieu tien", "bao lau", "mat bao lau",
    "bao gio", "may gio", "tai sao", "vi sao", "tai vi sao", "vi ly do gi",
    "nhu the nao", "the nao", "ra sao", "o dau", "o cho nao", "khi nao",
    "luc nao", "hom nao", "ngay nao", "chung nao", "lam sao", "cach nao", "kieu gi",
    "co phai", "phai khong", "duoc khong", "dung khong", "on khong", "tien khong",
    "ranh khong", "kip khong", "can khong", "thich khong", "biet khong", "nho khong",
    "chac khong", "hay khong", "hay chua", "xong chua", "duoc chua", "on chua",
    "ve chua", "den chua", "co gi", "lam gi", "cai gi", "chuyen gi",
    "viec gi", "van de gi", "ai vay", "ai the", "ai day", "ai do", "cua ai", "voi ai",
    "di dau", "tu dau", "den dau", "toi dau", "cai nao", "ben nao", "nguoi nao", "cho nao",
    "that sao", "the sao", "vay sao", "sao vay", "sao the", "sao lai", "sao khong",
    "sao chua", "sao roi", "sao co", "gi co", "dau co", "ai co",
];

const COMMA_CONNECTORS: &[&str] = &[
    "tuy nhien", "vi vay", "do do", "ngoai ra", "mat khac", "ben canh do",
    "dac biet la", "vi du nhu", "noi chung", "nhung ma", "nguoc lai", "hon nua",
    "dong thoi", "cho nen", "the nhung", "mac du",
    "boi vi", "truoc het", "sau do", "cuoi cung", "thuc te la",
    "noi cach khac", "tom lai", "nhin chung",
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
    let joined = tokens.join(" ");

    let mut core_end = tokens.len();
    while core_end > 1 {
        if core_end >= 2 {
            let last_two = format!("{} {}", tokens[core_end - 2], tokens[core_end - 1]);
            if last_two == "moi nguoi" || last_two == "ca nha" || last_two == "may ban" {
                core_end -= 2;
                continue;
            }
        }
        if has_accents && ACCENTED_Q_ENDINGS.contains(&raw_tokens[core_end - 1].as_str()) {
            break;
        }
        if VOCATIVE_AND_POLITE_TAILS.contains(&tokens[core_end - 1].as_str()) {
            core_end -= 1;
            continue;
        }
        break;
    }
    let core_raw_last = raw_tokens[core_end - 1].as_str();
    let core_last = tokens[core_end - 1].as_str();
    let core_prev = if core_end >= 2 {
        Some(tokens[core_end - 2].as_str())
    } else {
        None
    };
    let core_joined = tokens[..core_end].join(" ");
    let raw_last = raw_tokens.last().unwrap().as_str();
    let last = tokens.last().unwrap().as_str();

    // 1. Strong sentence-final interrogative particles
    let explicit_end_particle = if has_accents {
        ACCENTED_Q_ENDINGS.contains(&raw_last) || ACCENTED_Q_ENDINGS.contains(&core_raw_last)
    } else {
        UNACCENTED_Q_ENDINGS.contains(&last) || UNACCENTED_Q_ENDINGS.contains(&core_last)
    };
    if explicit_end_particle {
        return true;
    }

    // 2. Non-question guards
    if NON_QUESTION_PHRASES.iter().any(|p| contains_phrase(&joined, p)) {
        return false;
    }
    if is_indefinite_or_concessive(&raw_tokens, &tokens, &joined, has_accents) {
        return false;
    }
    if starts_with_indirect_uncertainty(&joined) {
        let has_tag = matches!(core_last, "khong" | "chua" | "sao") || explicit_end_particle;
        if !has_tag {
            return false;
        }
    }
    if tokens.len() >= 3 && tokens[0] == "may" && APPROX_MAY_NOUNS.contains(&tokens[1].as_str()) {
        let explicit_ask = matches!(
            core_last,
            "khong" | "chua" | "sao" | "vay" | "the" | "dau" | "gi"
        ) || contains_phrase(&joined, "bao nhieu");
        if !explicit_ask {
            return false;
        }
    }
    if contains_phrase(&joined, "biet bao") || contains_phrase(&joined, "biet may") {
        return false;
    }
    if tokens.len() >= 3
        && tokens[0] == "sao"
        && tokens[1] == "ma"
        && (matches!(last, "qua" | "lam") || matches!(core_last, "qua" | "lam"))
    {
        return false;
    }

    // 3. Polite / direct question openers
    if QUESTION_OPENERS
        .iter()
        .any(|o| joined == *o || joined.starts_with(&format!("{o} ")))
    {
        return true;
    }

    // 4. Clause-final `không` / `chưa` on peeled core
    if matches!(core_last, "khong" | "chua") && core_end >= 2 {
        if let Some(p) = core_prev {
            if !NON_Q_PREV.contains(&p) {
                return true;
            }
        }
    }

    // 5. Confirmation/polite endings paired with interrogatives
    if core_end >= 2
        && (Q_POLITE_ENDINGS.contains(&core_last) || Q_POLITE_ENDINGS.contains(&last))
    {
        let has_interrogative = raw_tokens
            .iter()
            .zip(tokens.iter())
            .any(|(r, f)| is_interrogative(r, f, has_accents));
        if has_interrogative {
            return true;
        }
    }
    if has_accents
        && (core_joined.ends_with("đúng chứ")
            || core_joined.ends_with("phải chứ")
            || core_joined.ends_with("thật à")
            || core_joined.ends_with("thật hả")
            || core_joined.ends_with("vậy à")
            || core_joined.ends_with("thế à"))
    {
        return true;
    }
    if core_joined.ends_with("dung chu")
        || core_joined.ends_with("phai chu")
        || core_joined.ends_with("that a")
        || core_joined.ends_with("that ha")
        || core_joined.ends_with("vay a")
        || core_joined.ends_with("the a")
        || core_joined.ends_with("sao co")
        || core_joined.ends_with("gi co")
        || core_joined.ends_with("dau co")
        || core_joined.ends_with("ai co")
    {
        if has_accents {
            if matches!(core_raw_last, "à" | "hả" | "chứ" | "cơ") {
                return true;
            }
        } else {
            return true;
        }
    }

    // 6. Multi-word question phrases
    if QUESTION_PHRASES.iter().any(|p| contains_phrase(&joined, p)) {
        return true;
    }

    // 7. Alternative / choice questions (`A hay B` / `A hay là B`)
    if is_choice_question(&raw_tokens, &tokens, core_end, has_accents) {
        return true;
    }

    // 8. Direct interrogative words inside short clauses
    if tokens.len() <= 12 {
        if has_accents {
            if raw_tokens.iter().any(|t| t == "đâu" || t == "gì") || core_raw_last == "nào" {
                return true;
            }
        } else if tokens.iter().any(|t| t == "gi") || core_last == "nao" {
            return true;
        }
        if core_last == "ai" {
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

fn starts_with_indirect_uncertainty(joined: &str) -> bool {
    INDIRECT_UNCERTAINTY_OPENERS
        .iter()
        .any(|o| joined == *o || joined.starts_with(&format!("{o} ")))
}

fn is_indefinite_or_concessive(
    raw_tokens: &[String],
    tokens: &[String],
    joined: &str,
    accented: bool,
) -> bool {
    for i in 0..tokens.len().saturating_sub(1) {
        let cur = tokens[i].as_str();
        let next = tokens[i + 1].as_str();
        if next == "cung" && matches!(cur, "gi" | "dau" | "nao" | "sao" | "ai") {
            if !accented || matches!(raw_tokens[i].as_str(), "gì" | "đâu" | "nào" | "sao" | "ai") {
                return true;
            }
        }
    }
    if tokens.iter().any(|t| t == "du")
        && (contains_phrase(joined, "the nao")
            || contains_phrase(joined, "ra sao")
            || contains_phrase(joined, "bao nhieu")
            || contains_phrase(joined, "o dau"))
    {
        if !accented || raw_tokens.iter().any(|t| t == "dù") {
            return true;
        }
    }
    if (contains_phrase(joined, "khi nao")
        || contains_phrase(joined, "bao gio")
        || contains_phrase(joined, "luc nao")
        || contains_phrase(joined, "o dau"))
        && tokens.iter().any(|t| t == "thi")
    {
        if !accented || raw_tokens.iter().any(|t| t == "thì") {
            return true;
        }
    }
    false
}

fn is_choice_question(
    raw_tokens: &[String],
    tokens: &[String],
    core_end: usize,
    accented: bool,
) -> bool {
    if !(3..=14).contains(&core_end) {
        return false;
    }
    for i in 1..(core_end - 1) {
        if accented {
            if raw_tokens[i] != "hay" {
                continue;
            }
        } else if tokens[i] != "hay" {
            continue;
        }
        let prev = tokens[i - 1].as_str();
        let next = tokens[i + 1].as_str();
        if next == "la" && (!accented || raw_tokens[i + 1] == "là") {
            if prev != "hoac" && i + 2 < core_end {
                return true;
            }
            continue;
        }
        if CHOICE_PREV_REJECT.contains(&prev) || CHOICE_NEXT_REJECT.contains(&next) {
            continue;
        }
        return true;
    }
    false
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
