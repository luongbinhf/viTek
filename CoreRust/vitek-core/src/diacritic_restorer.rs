//! Offline Vietnamese diacritic restorer matching `Sources/VitekSession/DiacriticRestorer.swift`.

use std::collections::HashMap;
use std::sync::LazyLock;

use crate::english_words::CommonEnglishWords;
use crate::generated_data;
use crate::spelling;
use crate::text_converter;

#[derive(Clone)]
struct Candidate {
    surface: String,
    unigram_score: i32,
}

struct Model {
    candidates_by_folded: HashMap<String, Vec<Candidate>>,
    bigram_scores: HashMap<String, HashMap<String, i32>>,
    trigram_scores: HashMap<String, HashMap<String, HashMap<String, i32>>>,
}

static MODEL: LazyLock<Model> = LazyLock::new(|| {
    let mut unigram_max: HashMap<String, i32> = HashMap::new();
    let mut bigrams: HashMap<String, HashMap<String, i32>> = HashMap::new();
    let mut trigrams: HashMap<String, HashMap<String, HashMap<String, i32>>> = HashMap::new();

    let mut add_unigram = |word: &str, score: i32| {
        let lower = text_converter::lowercase_vietnamese(word);
        if lower.is_empty() || !lower.chars().all(|c| c.is_alphabetic()) {
            return;
        }
        unigram_max
            .entry(lower)
            .and_modify(|s| {
                if score > *s {
                    *s = score;
                }
            })
            .or_insert(score);
    };

    let mut add_bigram = |a: &str, b: &str, score: i32| {
        let la = text_converter::lowercase_vietnamese(a);
        let lb = text_converter::lowercase_vietnamese(b);
        if la.is_empty() || lb.is_empty() {
            return;
        }
        bigrams
            .entry(la)
            .or_default()
            .entry(lb)
            .and_modify(|s| {
                if score > *s {
                    *s = score;
                }
            })
            .or_insert(score);
    };

    let mut add_trigram = |a: &str, b: &str, c: &str, score: i32| {
        let la = text_converter::lowercase_vietnamese(a);
        let lb = text_converter::lowercase_vietnamese(b);
        let lc = text_converter::lowercase_vietnamese(c);
        if la.is_empty() || lb.is_empty() || lc.is_empty() {
            return;
        }
        trigrams
            .entry(la)
            .or_default()
            .entry(lb)
            .or_default()
            .entry(lc)
            .and_modify(|s| {
                if score > *s {
                    *s = score;
                }
            })
            .or_insert(score);
    };

    // 1. Ingest BuiltinVocabulary entries
    for &(text, _, prio) in generated_data::VOCABULARY_ENTRIES {
        let tokens: Vec<&str> = text.split(' ').filter(|s| !s.is_empty()).collect();
        if tokens.len() == 1 {
            add_unigram(tokens[0], (prio / 2).max(120));
        } else if tokens.len() >= 2 {
            for &tok in &tokens {
                add_unigram(tok, (prio / 3).max(110));
            }
            for i in 0..(tokens.len() - 1) {
                add_bigram(tokens[i], tokens[i + 1], prio.max(450));
            }
            if tokens.len() >= 3 {
                for i in 0..(tokens.len() - 2) {
                    add_trigram(tokens[i], tokens[i + 1], tokens[i + 2], (prio + 120).max(320));
                }
            }
        }
    }

    // 2. Everyday unigrams
    for &(word, score) in generated_data::DIACRITIC_UNIGRAMS {
        add_unigram(word, score);
    }

    // 3. Everyday bigrams
    for &pair in generated_data::DIACRITIC_BIGRAMS {
        let parts: Vec<&str> = pair.split(' ').filter(|s| !s.is_empty()).collect();
        if parts.len() == 2 {
            add_unigram(parts[0], 420);
            add_unigram(parts[1], 420);
            add_bigram(parts[0], parts[1], 650);
        }
    }

    // 4. Everyday trigrams
    for &triple in generated_data::DIACRITIC_TRIGRAMS {
        let parts: Vec<&str> = triple.split(' ').filter(|s| !s.is_empty()).collect();
        if parts.len() == 3 {
            add_unigram(parts[0], 430);
            add_unigram(parts[1], 430);
            add_unigram(parts[2], 430);
            add_bigram(parts[0], parts[1], 660);
            add_bigram(parts[1], parts[2], 660);
            add_trigram(parts[0], parts[1], parts[2], 420);
        }
    }

    let mut by_folded: HashMap<String, Vec<Candidate>> = HashMap::new();
    for (surface, score) in unigram_max {
        let folded = spelling::lookup_key(&surface);
        if folded.is_empty() {
            continue;
        }
        by_folded.entry(folded).or_default().push(Candidate {
            surface,
            unigram_score: score,
        });
    }
    for list in by_folded.values_mut() {
        list.sort_by(|a, b| {
            b.unigram_score
                .cmp(&a.unigram_score)
                .then_with(|| a.surface.cmp(&b.surface))
        });
        list.truncate(8);
    }

    Model {
        candidates_by_folded: by_folded,
        bigram_scores: bigrams,
        trigram_scores: trigrams,
    }
});

struct Piece {
    text: String,
    is_word: bool,
}

pub fn restore(text: &str) -> String {
    if text.is_empty() {
        return String::new();
    }
    let normalized = text_converter::normalize_nfc(text);
    let pieces = tokenize(&normalized);
    if pieces.is_empty() {
        return normalized;
    }

    let mut output: Vec<String> = pieces.iter().map(|p| p.text.clone()).collect();
    let mut clause: Vec<usize> = Vec::new();

    for (idx, piece) in pieces.iter().enumerate() {
        if piece.is_word {
            let prev_sep = if idx > 0 { pieces[idx - 1].text.as_str() } else { "" };
            let next_sep = if idx + 1 < pieces.len() {
                pieces[idx + 1].text.as_str()
            } else {
                ""
            };
            if is_technical_separator(prev_sep) || is_technical_separator(next_sep) {
                if !clause.is_empty() {
                    decode_clause(&clause, &pieces, &mut output);
                    clause.clear();
                }
                continue;
            }
            clause.push(idx);
        } else if !piece.text.chars().all(|c| c == ' ' || c == '\t') {
            if !clause.is_empty() {
                decode_clause(&clause, &pieces, &mut output);
                clause.clear();
            }
        }
    }
    if !clause.is_empty() {
        decode_clause(&clause, &pieces, &mut output);
    }
    output.concat()
}

fn decode_clause(indices: &[usize], pieces: &[Piece], output: &mut [String]) {
    let model = &*MODEL;
    let mut has_accented = false;
    let mut english_count = 0usize;
    let mut clear_vi_only = 0usize;
    let mut alpha_count = 0usize;

    for &piece_idx in indices {
        let raw = &pieces[piece_idx].text;
        if !raw.is_ascii() {
            has_accented = true;
            continue;
        }
        if raw.chars().any(|c| c.is_numeric()) {
            continue;
        }
        alpha_count += 1;
        let lower = text_converter::lowercase_vietnamese(raw);
        if CommonEnglishWords::contains(&lower) {
            english_count += 1;
        } else if model.candidates_by_folded.contains_key(&spelling::lookup_key(&lower)) {
            clear_vi_only += 1;
        }
    }
    if !has_accented && alpha_count > 0 {
        if clear_vi_only == 0 && english_count == alpha_count {
            return;
        }
        if alpha_count >= 2 && english_count * 5 >= alpha_count * 3 && clear_vi_only == 0 {
            return;
        }
    }

    let mut lattice: Vec<Vec<Candidate>> = Vec::with_capacity(indices.len());
    for &piece_idx in indices {
        let raw = &pieces[piece_idx].text;
        let lower = text_converter::lowercase_vietnamese(raw);
        if !raw.is_ascii() || is_technical_or_protected(raw, &lower, model) {
            lattice.push(vec![Candidate {
                surface: lower,
                unigram_score: 600,
            }]);
            continue;
        }
        let folded = spelling::lookup_key(&lower);
        let mut options = model
            .candidates_by_folded
            .get(&folded)
            .cloned()
            .unwrap_or_default();
        if options.is_empty() {
            lattice.push(vec![Candidate {
                surface: lower,
                unigram_score: 0,
            }]);
        } else {
            let literal_score = if CommonEnglishWords::contains(&lower) {
                590
            } else {
                40
            };
            if let Some(existing) = options.iter_mut().find(|c| c.surface == lower) {
                if literal_score > existing.unigram_score {
                    existing.unigram_score = literal_score;
                }
            } else {
                options.push(Candidate {
                    surface: lower,
                    unigram_score: literal_score,
                });
            }
            lattice.push(options);
        }
    }

    let n = lattice.len();
    let neg_inf = i32::MIN / 4;
    let mut dp: Vec<Vec<i32>> = lattice.iter().map(|col| vec![neg_inf; col.len()]).collect();
    let mut back: Vec<Vec<usize>> = lattice.iter().map(|col| vec![0; col.len()]).collect();

    for (s, cand) in lattice[0].iter().enumerate() {
        dp[0][s] = cand.unigram_score;
    }

    for t in 1..n {
        for cur in 0..lattice[t].len() {
            let cur_cand = &lattice[t][cur];
            let mut best_score = neg_inf;
            let mut best_prev = 0usize;
            for prev in 0..lattice[t - 1].len() {
                let prev_cand = &lattice[t - 1][prev];
                let mut trans = model
                    .bigram_scores
                    .get(&prev_cand.surface)
                    .and_then(|m| m.get(&cur_cand.surface))
                    .copied()
                    .unwrap_or(0);
                if t >= 2 {
                    let prev_prev = &lattice[t - 2][back[t - 1][prev]];
                    trans += model
                        .trigram_scores
                        .get(&prev_prev.surface)
                        .and_then(|m| m.get(&prev_cand.surface))
                        .and_then(|m| m.get(&cur_cand.surface))
                        .copied()
                        .unwrap_or(0);
                }
                let score = dp[t - 1][prev] + cur_cand.unigram_score + trans;
                if score > best_score {
                    best_score = score;
                    best_prev = prev;
                }
            }
            dp[t][cur] = best_score;
            back[t][cur] = best_prev;
        }
    }

    let mut best_last = 0usize;
    for s in 1..lattice[n - 1].len() {
        if dp[n - 1][s] > dp[n - 1][best_last] {
            best_last = s;
        }
    }
    let mut chosen = vec![0usize; n];
    chosen[n - 1] = best_last;
    for t in (1..n).rev() {
        chosen[t - 1] = back[t][chosen[t]];
    }

    for i in 0..n {
        let piece_idx = indices[i];
        let original = &pieces[piece_idx].text;
        let lower = text_converter::lowercase_vietnamese(original);
        if !original.is_ascii() || is_technical_or_protected(original, &lower, model) {
            continue;
        }
        output[piece_idx] = apply_case(&lattice[i][chosen[i]].surface, original);
    }
}

fn tokenize(text: &str) -> Vec<Piece> {
    let mut result = Vec::new();
    let mut current = String::new();
    let mut is_word: Option<bool> = None;
    for ch in text.chars() {
        let w = ch.is_alphabetic() || ch.is_numeric();
        if is_word == Some(w) {
            current.push(ch);
        } else {
            if let Some(active) = is_word {
                result.push(Piece {
                    text: std::mem::take(&mut current),
                    is_word: active,
                });
            }
            current.push(ch);
            is_word = Some(w);
        }
    }
    if let Some(active) = is_word {
        result.push(Piece {
            text: current,
            is_word: active,
        });
    }
    result
}

fn is_technical_separator(sep: &str) -> bool {
    if sep.is_empty() {
        return false;
    }
    sep == "."
        || sep.contains("://")
        || sep.chars().any(|c| matches!(c, '/' | '\\' | '@' | '_' | '$' | '#'))
}

fn is_technical_or_protected(raw: &str, lower: &str, model: &Model) -> bool {
    if raw.chars().any(|c| c.is_numeric()) {
        return true;
    }
    let mut has_lower = false;
    let mut has_internal_upper = false;
    for (i, ch) in raw.chars().enumerate() {
        if ch.is_lowercase() {
            has_lower = true;
        } else if ch.is_uppercase() && i > 0 {
            has_internal_upper = true;
        }
    }
    if has_lower && has_internal_upper {
        return true;
    }
    CommonEnglishWords::contains(lower) && !model.candidates_by_folded.contains_key(lower)
}

fn apply_case(replacement: &str, source: &str) -> String {
    if source.is_empty() {
        return replacement.to_string();
    }
    let is_all_upper = source.chars().count() > 1
        && source == text_converter::uppercase_vietnamese(source)
        && source != text_converter::lowercase_vietnamese(source);
    if is_all_upper {
        return text_converter::uppercase_vietnamese(replacement);
    }
    if source.chars().next().map(|c| c.is_uppercase()).unwrap_or(false) {
        let mut chars = replacement.chars();
        if let Some(head) = chars.next() {
            let mut out = text_converter::uppercase_vietnamese(&head.to_string());
            out.push_str(chars.as_str());
            return out;
        }
    }
    replacement.to_string()
}
