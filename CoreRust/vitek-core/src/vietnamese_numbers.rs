//! Vietnamese number-to-words converter and inline calculator matching `Sources/VitekSession/VietnameseNumbers.swift`.

use crate::text_converter;

const DIGITS: [&str; 10] = [
    "không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín",
];
const GROUP_UNITS: [&str; 6] = ["", "nghìn", "triệu", "tỷ", "nghìn tỷ", "triệu tỷ"];

pub fn spell_out(input: &str) -> Option<String> {
    spell_out_with_currency(input, None)
}

pub fn spell_out_with_currency(input: &str, append_currency: Option<bool>) -> Option<String> {
    let trimmed = input.trim();
    if trimmed.is_empty() {
        return None;
    }
    let mut working = trimmed;
    let mut wants_currency = append_currency.unwrap_or(false);

    let lower = text_converter::lowercase_vietnamese(working);
    for suffix in ["đồng", "vnđ", "vnd", "₫", "đ"] {
        if lower.ends_with(suffix) {
            let new_char_len = working.chars().count().saturating_sub(suffix.chars().count());
            let byte_end = working
                .char_indices()
                .nth(new_char_len)
                .map(|(i, _)| i)
                .unwrap_or(working.len());
            working = working[..byte_end].trim();
            if append_currency.is_none() {
                wants_currency = true;
            }
            break;
        }
    }
    if working.is_empty() {
        return None;
    }

    let mut is_negative = false;
    if let Some(rest) = working.strip_prefix('-') {
        is_negative = true;
        working = rest.trim();
    } else if let Some(rest) = working.strip_prefix('+') {
        working = rest.trim();
    }
    if working.is_empty() {
        return None;
    }

    let (mut clean_digits, frac_digits) = parse_structured_number(working)?;
    while clean_digits.len() > 1 && clean_digits[0] == 0 {
        clean_digits.remove(0);
    }
    if clean_digits.len() > 18 {
        return None;
    }

    let mut parts: Vec<String> = Vec::new();
    if is_negative && !(clean_digits.len() == 1 && clean_digits[0] == 0 && frac_digits.is_empty()) {
        parts.push("âm".to_string());
    }

    if clean_digits.len() == 1 && clean_digits[0] == 0 {
        parts.push("không".to_string());
    } else {
        let mut groups = Vec::new();
        let mut idx = clean_digits.len();
        while idx > 0 {
            let start = idx.saturating_sub(3);
            let mut val = 0usize;
            for &d in &clean_digits[start..idx] {
                val = val * 10 + d as usize;
            }
            groups.push(val);
            idx = start;
        }
        for group_idx in (0..groups.len()).rev() {
            let value = groups[group_idx];
            if value == 0 {
                continue;
            }
            let is_first_nonzero = parts.is_empty() || (parts.len() == 1 && is_negative);
            parts.push(read_three_digits(value, !is_first_nonzero));
            let unit = GROUP_UNITS[group_idx];
            if !unit.is_empty() {
                parts.push(unit.to_string());
            }
        }
    }

    if !frac_digits.is_empty() {
        parts.push("phẩy".to_string());
        if frac_digits.len() == 2 && frac_digits[0] > 0 {
            parts.push(read_three_digits(
                (frac_digits[0] * 10 + frac_digits[1]) as usize,
                false,
            ));
        } else {
            for d in frac_digits {
                parts.push(DIGITS[d as usize].to_string());
            }
        }
    }

    if wants_currency {
        parts.push("đồng".to_string());
    }

    let sentence = parts.join(" ");
    if sentence.is_empty() {
        return None;
    }
    let mut chars = sentence.chars();
    let head = chars.next()?;
    let mut out = text_converter::uppercase_vietnamese(&head.to_string());
    out.push_str(chars.as_str());
    Some(out)
}

fn parse_structured_number(raw: &str) -> Option<(Vec<u8>, Vec<u8>)> {
    if raw.is_empty() {
        return None;
    }
    for ch in raw.chars() {
        if !(ch.is_ascii_digit() || matches!(ch, '.' | ',' | ' ' | '_')) {
            return None;
        }
    }
    let dot_count = raw.chars().filter(|&c| c == '.').count();
    let comma_count = raw.chars().filter(|&c| c == ',').count();

    let (int_part, frac_part): (&str, Option<&str>) = if comma_count == 1 {
        let (lhs, rhs) = raw.split_once(',')?;
        if lhs.is_empty() || rhs.is_empty() || !rhs.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        if dot_count == 0 && rhs.len() == 3 && lhs.len() <= 3 && lhs.bytes().all(|b| b.is_ascii_digit()) {
            (raw, None)
        } else {
            (lhs, Some(rhs))
        }
    } else if comma_count > 1 {
        if dot_count != 0 || !has_valid_thousand_groups(raw, ',') {
            return None;
        }
        (raw, None)
    } else {
        (raw, None)
    };

    if int_part.contains('.') && !has_valid_thousand_groups(int_part, '.') {
        return None;
    }
    if int_part.contains(' ') && !has_valid_thousand_groups(int_part, ' ') {
        return None;
    }

    let int_digits: Vec<u8> = int_part
        .bytes()
        .filter(|b| b.is_ascii_digit())
        .map(|b| b - b'0')
        .collect();
    if int_digits.is_empty() {
        return None;
    }
    let frac_digits: Vec<u8> = if let Some(fp) = frac_part {
        let d: Vec<u8> = fp.bytes().map(|b| b - b'0').collect();
        if d.is_empty() || d.len() > 6 {
            return None;
        }
        d
    } else {
        Vec::new()
    };
    Some((int_digits, frac_digits))
}

fn has_valid_thousand_groups(slice: &str, sep: char) -> bool {
    let groups: Vec<&str> = slice.split(sep).collect();
    if groups.len() < 2 {
        return false;
    }
    let first = groups[0];
    if !(1..=3).contains(&first.len()) || !first.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    groups[1..]
        .iter()
        .all(|g| g.len() == 3 && g.bytes().all(|b| b.is_ascii_digit()))
}

pub fn convert_numbers_in_text(text: &str) -> String {
    if let Some(direct) = spell_out(text) {
        return direct;
    }
    let mut out = String::with_capacity(text.len() * 2);
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    let mut is_start = true;
    while i < chars.len() {
        if chars[i].is_whitespace() {
            out.push(chars[i]);
            i += 1;
            continue;
        }
        let start = i;
        while i < chars.len() && !chars[i].is_whitespace() {
            i += 1;
        }
        let token: String = chars[start..i].iter().collect();
        let trimmed_core = token.trim_end_matches(|c| matches!(c, '.' | ',' | '!' | '?' | ';' | ':' | ')'));
        let suffix_punct = &token[trimmed_core.len()..];
        if trimmed_core.chars().any(|c| c.is_numeric()) {
            if let Some(spelled) = spell_out(trimmed_core) {
                if is_start {
                    out.push_str(&spelled);
                } else {
                    out.push_str(&text_converter::lowercase_vietnamese(&spelled));
                }
                out.push_str(suffix_punct);
            } else {
                out.push_str(&token);
            }
        } else {
            out.push_str(&token);
        }
        is_start = false;
    }
    out
}

fn read_three_digits(n: usize, force_hundreds: bool) -> String {
    let hundreds = n / 100;
    let tens = (n % 100) / 10;
    let ones = n % 10;
    let mut out: Vec<&str> = Vec::new();
    let h_str;
    let t_str;

    if hundreds > 0 || force_hundreds {
        h_str = format!("{} trăm", DIGITS[hundreds]);
        out.push(&h_str);
    }
    if tens > 1 {
        t_str = format!("{} mươi", DIGITS[tens]);
        out.push(&t_str);
        match ones {
            1 => out.push("mốt"),
            4 => out.push("tư"),
            5 => out.push("lăm"),
            x if x > 0 => out.push(DIGITS[x]),
            _ => {}
        }
    } else if tens == 1 {
        out.push("mười");
        match ones {
            5 => out.push("lăm"),
            x if x > 0 => out.push(DIGITS[x]),
            _ => {}
        }
    } else if ones > 0 {
        if hundreds > 0 || force_hundreds {
            out.push("linh");
        }
        out.push(DIGITS[ones]);
    }
    out.join(" ")
}

const MAX_EXPR_LEN: usize = 64;
const MAX_EXPR_DEPTH: usize = 16;

pub fn inline_calculate(input: &str) -> Option<String> {
    let mut expr = input.strip_prefix('=')?;
    if let Some(stripped) = expr.strip_suffix('=') {
        expr = stripped;
    }
    if expr.is_empty() || expr.chars().count() > MAX_EXPR_LEN {
        return None;
    }
    let mut has_op = expr
        .chars()
        .any(|c| matches!(c, '+' | '-' | '*' | '/' | '×' | '÷' | '%' | 'k' | 'K'));
    if !has_op {
        let lower = expr.to_lowercase();
        if lower.contains("tr") || lower.contains("ty") || lower.contains("tỷ") {
            has_op = true;
        }
    }
    if !has_op {
        return None;
    }
    let mut parser = Parser::new(expr);
    let value = parser.parse_expression(0)?;
    if !parser.is_at_end() || !value.is_finite() || value.abs() >= 1e15 {
        return None;
    }
    Some(format_result(value))
}

fn format_result(value: f64) -> String {
    let rounded = value.round();
    if (value - rounded).abs() < 1e-9 && rounded.abs() < 9e14 {
        return format_grouped_integer(rounded as i64);
    }
    let scaled = (value * 10_000.0).round();
    let is_neg = scaled < 0.0;
    let abs_scaled = scaled.abs() as i64;
    let int_part = abs_scaled / 10_000;
    let frac_part = abs_scaled % 10_000;
    if frac_part == 0 {
        return format!("{}{}", if is_neg { "-" } else { "" }, format_grouped_integer(int_part));
    }
    let mut frac = String::with_capacity(4);
    let mut div = 1000i64;
    for _ in 0..4 {
        let d = (frac_part / div) % 10;
        frac.push((b'0' + d as u8) as char);
        div /= 10;
    }
    while frac.ends_with('0') {
        frac.pop();
    }
    format!(
        "{}{},{}",
        if is_neg { "-" } else { "" },
        format_grouped_integer(int_part),
        frac
    )
}

fn format_grouped_integer(n: i64) -> String {
    if n == 0 {
        return "0".to_string();
    }
    let neg = n < 0;
    let abs_str = (if neg { -n } else { n }).to_string();
    if abs_str.len() < 4 {
        return n.to_string();
    }
    let mut out = String::with_capacity(abs_str.len() + abs_str.len() / 3 + usize::from(neg));
    if neg {
        out.push('-');
    }
    for (idx, ch) in abs_str.chars().enumerate() {
        let remaining = abs_str.len() - idx;
        if idx > 0 && remaining % 3 == 0 {
            out.push('.');
        }
        out.push(ch);
    }
    out
}

struct Parser {
    chars: Vec<char>,
    pos: usize,
}

impl Parser {
    fn new(s: &str) -> Self {
        Self {
            chars: s.chars().collect(),
            pos: 0,
        }
    }

    fn skip_spaces(&mut self) {
        while self.pos < self.chars.len() && self.chars[self.pos] == ' ' {
            self.pos += 1;
        }
    }

    fn is_at_end(&mut self) -> bool {
        self.skip_spaces();
        self.pos >= self.chars.len()
    }

    fn parse_expression(&mut self, depth: usize) -> Option<f64> {
        if depth >= MAX_EXPR_DEPTH {
            return None;
        }
        let mut lhs = self.parse_term(depth + 1)?;
        loop {
            self.skip_spaces();
            if self.pos >= self.chars.len() {
                break;
            }
            let op = self.chars[self.pos];
            if op == '+' || op == '-' {
                self.pos += 1;
                let rhs = self.parse_term(depth + 1)?;
                lhs = if op == '+' { lhs + rhs } else { lhs - rhs };
            } else {
                break;
            }
        }
        Some(lhs)
    }

    fn parse_term(&mut self, depth: usize) -> Option<f64> {
        if depth >= MAX_EXPR_DEPTH {
            return None;
        }
        let mut lhs = self.parse_unary(depth + 1)?;
        loop {
            self.skip_spaces();
            if self.pos >= self.chars.len() {
                break;
            }
            let op = self.chars[self.pos];
            if matches!(op, '*' | '×' | '/' | '÷') {
                self.pos += 1;
                let rhs = self.parse_unary(depth + 1)?;
                if op == '*' || op == '×' {
                    lhs *= rhs;
                } else {
                    if rhs.abs() <= 1e-12 {
                        return None;
                    }
                    lhs /= rhs;
                }
            } else {
                break;
            }
        }
        Some(lhs)
    }

    fn parse_unary(&mut self, depth: usize) -> Option<f64> {
        if depth >= MAX_EXPR_DEPTH {
            return None;
        }
        self.skip_spaces();
        let &ch = self.chars.get(self.pos)?;
        if ch == '+' {
            self.pos += 1;
            return self.parse_unary(depth + 1);
        }
        if ch == '-' {
            self.pos += 1;
            return self.parse_unary(depth + 1).map(|v| -v);
        }
        self.parse_primary(depth + 1)
    }

    fn parse_primary(&mut self, depth: usize) -> Option<f64> {
        if depth >= MAX_EXPR_DEPTH {
            return None;
        }
        self.skip_spaces();
        let &ch = self.chars.get(self.pos)?;
        if ch == '(' {
            self.pos += 1;
            let inner = self.parse_expression(depth + 1)?;
            self.skip_spaces();
            if self.chars.get(self.pos) != Some(&')') {
                return None;
            }
            self.pos += 1;
            return Some(self.apply_postfix_modifiers(inner));
        }
        let num = self.parse_number()?;
        Some(self.apply_postfix_modifiers(num))
    }

    fn apply_postfix_modifiers(&mut self, base: f64) -> f64 {
        let mut val = base;
        self.skip_spaces();
        if let Some(&ch) = self.chars.get(self.pos) {
            if ch == '%' {
                self.pos += 1;
                val /= 100.0;
            } else if ch == 'k' || ch == 'K' {
                self.pos += 1;
                val *= 1_000.0;
            } else if self.pos + 1 < self.chars.len() {
                let pair: String = [self.chars[self.pos], self.chars[self.pos + 1]]
                    .into_iter()
                    .collect::<String>()
                    .to_lowercase();
                if pair == "tr" {
                    self.pos += 2;
                    val *= 1_000_000.0;
                } else if pair == "ty" || pair == "tỷ" {
                    self.pos += 2;
                    val *= 1_000_000_000.0;
                }
            }
        }
        val
    }

    fn parse_number(&mut self) -> Option<f64> {
        let start = self.pos;
        let mut raw = String::new();
        while let Some(&ch) = self.chars.get(self.pos) {
            if ch.is_ascii_digit() || ch == '.' || ch == ',' {
                raw.push(ch);
                self.pos += 1;
            } else {
                break;
            }
        }
        if self.pos == start {
            return None;
        }
        let has_dot = raw.contains('.');
        let has_comma = raw.contains(',');
        let normalized = if has_dot && !has_comma {
            if has_valid_thousand_groups(&raw, '.') {
                raw.replace('.', "")
            } else {
                raw
            }
        } else if has_comma && !has_dot {
            if has_valid_thousand_groups(&raw, ',') {
                raw.replace(',', "")
            } else {
                raw.replace(',', ".")
            }
        } else if has_dot && has_comma {
            raw.replace('.', "").replace(',', ".")
        } else {
            raw
        };
        normalized.parse::<f64>().ok()
    }
}
