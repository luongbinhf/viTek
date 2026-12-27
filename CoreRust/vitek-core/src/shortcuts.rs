//! Text shortcuts matching `Sources/VitekSession/Shortcuts.swift`.

use std::collections::{HashMap, HashSet};

pub const CURSOR_MARKER: &str = "{{cursor}}";
const TOP_PREFIX_LENGTH_MAX: usize = 8;
const TOP_PREFIX_BUCKET_CAP: usize = 6;

#[derive(Debug, Clone, Default)]
pub struct Shortcuts {
    table: HashMap<String, String>,
    sorted_keys: Vec<String>,
    prefixes: HashSet<String>,
    top_keys_by_prefix: HashMap<String, Vec<String>>,
}

impl Shortcuts {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn from_entries(entries: impl IntoIterator<Item = (String, String)>) -> Self {
        let mut table = HashMap::new();
        let mut prefixes = HashSet::new();
        for (abbr, exp) in entries {
            let lower = abbr.to_lowercase();
            if lower.is_empty() || exp.is_empty() {
                continue;
            }
            let mut cur = String::new();
            for ch in lower.chars() {
                cur.push(ch);
                prefixes.insert(cur.clone());
            }
            table.insert(lower, exp);
        }

        let mut sorted_keys: Vec<String> = table.keys().cloned().collect();
        sorted_keys.sort();

        let mut sorted_by_priority: Vec<String> = table.keys().cloned().collect();
        sorted_by_priority.sort_by(|a, b| {
            let la = a.chars().count();
            let lb = b.chars().count();
            la.cmp(&lb).then_with(|| a.cmp(b))
        });

        let mut top_keys_by_prefix: HashMap<String, Vec<String>> = HashMap::new();
        for key in sorted_by_priority {
            let Some(raw_exp) = table.get(&key) else {
                continue;
            };
            if raw_exp.contains("{{uuid}}") || raw_exp.contains('\n') || raw_exp.contains('\r') {
                continue;
            }
            let mut prefix = String::new();
            let mut len = 0usize;
            for ch in key.chars() {
                prefix.push(ch);
                len += 1;
                if len < 2 {
                    continue;
                }
                if len > TOP_PREFIX_LENGTH_MAX {
                    break;
                }
                let bucket = top_keys_by_prefix.entry(prefix.clone()).or_default();
                if bucket.len() < TOP_PREFIX_BUCKET_CAP {
                    bucket.push(key.clone());
                }
            }
        }

        Self {
            table,
            sorted_keys,
            prefixes,
            top_keys_by_prefix,
        }
    }

    #[inline]
    pub fn is_empty(&self) -> bool {
        self.table.is_empty()
    }

    #[inline]
    pub fn len(&self) -> usize {
        self.table.len()
    }

    pub fn has_prefix(&self, prefix: &str) -> bool {
        if prefix.is_empty() || self.prefixes.is_empty() {
            return false;
        }
        self.prefixes.contains(&prefix.to_lowercase())
    }

    pub fn expansion(&self, word: &str) -> Option<String> {
        if word.is_empty() {
            return None;
        }
        let raw = self.table.get(&word.to_lowercase())?;
        Some(apply_case(raw, word))
    }

    pub fn candidate_expansions(
        &self,
        prefix: &str,
        raw_prefix: Option<&str>,
        limit: usize,
    ) -> Vec<String> {
        if limit == 0 || self.table.is_empty() {
            return Vec::new();
        }
        let mut queries: Vec<&str> = Vec::with_capacity(2);
        if prefix.chars().count() >= 2 {
            queries.push(prefix);
        }
        if let Some(rp) = raw_prefix {
            if rp.chars().count() >= 2 && rp != prefix {
                queries.push(rp);
            }
        }
        if queries.is_empty() {
            return Vec::new();
        }

        let mut results = Vec::new();
        let mut seen = HashSet::new();
        for query in queries {
            let q_lower = query.to_lowercase();
            if !self.prefixes.contains(&q_lower) {
                continue;
            }
            let q_len = q_lower.chars().count();

            let mut consider = |key: &str| -> bool {
                let Some(raw_exp) = self.table.get(key) else {
                    return false;
                };
                if raw_exp.contains("{{uuid}}") {
                    return false;
                }
                let raw_fmt = apply_case(raw_exp, prefix);
                let (formatted, _, _) = extract_cursor_placement(&raw_fmt);
                if formatted.chars().count() > 60
                    || formatted.contains('\n')
                    || formatted.contains('\r')
                    || formatted == prefix
                {
                    return false;
                }
                if seen.insert(formatted.to_lowercase()) {
                    results.push(formatted);
                    if results.len() == limit {
                        return true;
                    }
                }
                false
            };

            if q_len <= TOP_PREFIX_LENGTH_MAX {
                if let Some(bucket) = self.top_keys_by_prefix.get(&q_lower) {
                    for key in bucket {
                        if consider(key) {
                            return results;
                        }
                    }
                    if bucket.len() < TOP_PREFIX_BUCKET_CAP {
                        continue;
                    }
                }
            }

            let start = self.sorted_keys.partition_point(|k| k.as_str() < q_lower.as_str());
            let mut top_keys: Vec<&String> = Vec::with_capacity(limit + 4);
            if let Some((k, _)) = self.table.get_key_value(&q_lower) {
                top_keys.push(k);
            }
            let mut idx = start;
            while idx < self.sorted_keys.len() {
                let key = &self.sorted_keys[idx];
                if !key.starts_with(&q_lower) {
                    break;
                }
                idx += 1;
                if key == &q_lower {
                    continue;
                }
                top_keys.push(key);
                top_keys.sort_by(|a, b| {
                    let a_eq = a.as_str() == q_lower.as_str();
                    let b_eq = b.as_str() == q_lower.as_str();
                    b_eq.cmp(&a_eq)
                        .then_with(|| a.chars().count().cmp(&b.chars().count()))
                        .then_with(|| a.cmp(b))
                });
                if top_keys.len() > limit + 4 {
                    top_keys.pop();
                }
            }
            for key in top_keys {
                if consider(key) {
                    return results;
                }
            }
        }
        results
    }
}

fn apply_case(resolved: &str, word: &str) -> String {
    if word == word.to_lowercase() {
        return resolved.to_string();
    }
    if word.chars().count() > 1 && word == word.to_uppercase() {
        return resolved.to_uppercase();
    }
    if let Some(first) = word.chars().next() {
        if first.is_uppercase() {
            let mut chars = resolved.chars();
            if let Some(head) = chars.next() {
                let mut out = String::with_capacity(resolved.len());
                for c in head.to_uppercase() {
                    out.push(c);
                }
                out.push_str(chars.as_str());
                return out;
            }
        }
    }
    resolved.to_string()
}

/// Counts Swift-like grapheme clusters (ignoring combining marks and variation selectors).
pub fn grapheme_count(s: &str) -> usize {
    let mut count = 0usize;
    let mut prev_zwj = false;
    for ch in s.chars() {
        let code = ch as u32;
        let is_combining = matches!(code, 0x0300..=0x036F | 0xFE00..=0xFE0F | 0x1F3FB..=0x1F3FF);
        if code == 0x200D {
            prev_zwj = true;
            continue;
        }
        if is_combining {
            continue;
        }
        if prev_zwj {
            prev_zwj = false;
            continue;
        }
        count += 1;
    }
    count
}

pub fn extract_cursor_placement(text: &str) -> (String, usize, usize) {
    let Some(pos) = text.find(CURSOR_MARKER) else {
        return (text.to_string(), 0, 0);
    };
    let prefix = &text[..pos];
    let suffix = text[pos + CURSOR_MARKER.len()..].replace(CURSOR_MARKER, "");
    let utf16_back = suffix.encode_utf16().count();
    let char_back = grapheme_count(&suffix);
    (format!("{prefix}{suffix}"), utf16_back, char_back)
}
