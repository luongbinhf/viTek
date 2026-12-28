#!/usr/bin/env python3
"""Generate CoreRust/vitek-core/src/generated_data.rs from canonical Swift sources."""
import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_PATH = ROOT / "CoreRust/vitek-core/src/generated_data.rs"

DOMAIN_IDS = {
    "general": 0,
    "technology": 1,
    "business": 2,
    "education": 3,
    "health": 4,
    "science": 5,
}

TOPIC_IDS = {
    "bankingFinance": 0,
    "legalContract": 1,
    "softwareEngineering": 2,
    "scheduleMeeting": 3,
    "addressLogistics": 4,
    "healthCare": 5,
    "educationScience": 6,
}


def strip_line_comments(text: str) -> str:
    return re.sub(r"//[^\n]*", "", text)


def quoted_strings(text: str) -> list[str]:
    return re.findall(r'"([^"\\]*)"', strip_line_comments(text))


def rs_str(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )
    return f'"{escaped}"'


def fmt_str_slice(name: str, items: list[str]) -> str:
    lines = [f"pub const {name}: &[&str] = &["]
    for item in items:
        lines.append(f"    {rs_str(item)},")
    lines.append("];")
    return "\n".join(lines)


def fmt_str_pair_slice(name: str, pairs: list[tuple[str, str]]) -> str:
    lines = [f"pub const {name}: &[(&str, &str)] = &["]
    for k, v in pairs:
        lines.append(f"    ({rs_str(k)}, {rs_str(v)}),")
    lines.append("];")
    return "\n".join(lines)


def fmt_str_int_slice(name: str, pairs: list[tuple[str, int]]) -> str:
    lines = [f"pub const {name}: &[(&str, i32)] = &["]
    for k, v in pairs:
        lines.append(f"    ({rs_str(k)}, {v}),")
    lines.append("];")
    return "\n".join(lines)


def parse_orthography() -> tuple[list[str], list[str]]:
    text = (ROOT / "Sources/VitekEngine/Orthography.swift").read_text(encoding="utf-8")
    onsets = quoted_strings(text.split("static let onsets:")[1].split("].map(forms)")[0])
    rhymes = quoted_strings(text.split("static let rhymes:")[1].split("].map(forms)")[0])
    return onsets, rhymes


def parse_english_words() -> tuple[list[str], list[str]]:
    wl_text = (ROOT / "Sources/VitekEngine/EnglishWordList.swift").read_text(encoding="utf-8")
    word_list = wl_text.split('"""')[1].split()
    ew_text = (ROOT / "Sources/VitekEngine/EnglishWords.swift").read_text(encoding="utf-8")
    repeated = quoted_strings(ew_text.split("repeatedToneKeyWords:")[1].split("]")[0])
    return word_list, repeated


def parse_typing_habits() -> dict[str, list[str]]:
    text = (ROOT / "Sources/VitekEngine/TypingHabits.swift").read_text(encoding="utf-8")
    result: dict[str, list[str]] = {}
    for key in ["needsEnglishContext", "vietnameseCues", "ambiguous", "codeSwitchAmbiguous", "englishCues"]:
        result[key] = quoted_strings(text.split(f"static let {key}")[1].split("]")[0])
    result["ambiguous"] = sorted(set(result["ambiguous"]) | set(result["needsEnglishContext"]))
    return result


def parse_transposition_protected() -> list[str]:
    text = (ROOT / "Sources/VitekEngine/Composer.swift").read_text(encoding="utf-8")
    return quoted_strings(text.split("transpositionProtectedEnglish:")[1].split("]")[0])


def parse_common_english() -> list[str]:
    text = (ROOT / "Sources/VitekSession/English/CommonEnglishWords.swift").read_text(encoding="utf-8")
    body = text.split("public static let words: Set<String> = [")[1].split("]")[0]
    return quoted_strings(body)


def parse_builtin_vocabulary() -> tuple[list[str], list[tuple[str, int, int]]]:
    text = (ROOT / "Sources/VitekSession/Prediction/BuiltinVocabulary.swift").read_text(encoding="utf-8")
    tech_tokens = text.split('static let technicalTokens = """')[1].split('"""')[0].split()

    entries: list[tuple[str, int, int]] = []
    # 1) First word block: priority 150, general
    block1 = text.split('var result = """')[1].split('"""')[0]
    for w in block1.split():
        entries.append((w, DOMAIN_IDS["general"], 150))

    # 2) Second word block: priority 400, general
    block2 = text.split('result += """')[1].split('"""')[0]
    for w in block2.split():
        entries.append((w, DOMAIN_IDS["general"], 400))

    # 3) Technical tokens: technology, priority 240
    for tok in tech_tokens:
        entries.append((tok, DOMAIN_IDS["technology"], 240))

    # 4) All phrases("""...""", .<domain>[, priority: <N>]) blocks
    pattern = re.compile(
        r'phrases\("""(.*?)""",\s*\.([a-zA-Z]+)(?:,\s*priority:\s*(\d+))?\)',
        re.DOTALL,
    )
    for match in pattern.finditer(text):
        raw_block, domain_name, prio_str = match.groups()
        domain_id = DOMAIN_IDS[domain_name]
        prio = int(prio_str) if prio_str else 200
        for line in raw_block.splitlines():
            phrase = line.strip()
            if phrase:
                entries.append((phrase, domain_id, prio))

    return tech_tokens, entries


def parse_emoji_suggestions() -> tuple[
    list[tuple[str, list[str]]],
    list[tuple[str, str]],
    list[tuple[str, str]],
    list[tuple[str, str]],
]:
    text = (ROOT / "Sources/VitekSession/Prediction/EmojiSuggestions.swift").read_text(encoding="utf-8")
    cat_block = text.split("public static let categories: [Category] = [")[1].split("]\n\n")[0]
    categories: list[tuple[str, list[str]]] = []
    for m in re.finditer(r'Category\(title:\s*"([^"]+)",\s*emojis:\s*\[([^\]]+)\]\)', cat_block):
        title = m.group(1)
        emojis = quoted_strings(m.group(2))
        categories.append((title, emojis))

    def parse_str_map(marker: str) -> list[tuple[str, str]]:
        block = text.split(marker)[1].split("]\n")[0]
        return re.findall(r'"([^"]+)"\s*:\s*"([^"]+)"', strip_line_comments(block))

    single = parse_str_map("private static let singleWord: [String: String] = [")
    two = parse_str_map("private static let twoWord: [String: String] = [")
    extra_block = text.split("let extraTags: [(String, String)] = [")[1].split("]\n")[0]
    extra = re.findall(r'\("([^"]+)",\s*"([^"]+)"\)', strip_line_comments(extra_block))
    return categories, single, two, extra


def parse_teencode() -> tuple[
    list[tuple[str, str]],
    list[tuple[str, list[str]]],
    list[str],
    list[str],
]:
    text = (ROOT / "Sources/VitekSession/NLP/TeencodeNormalizer.swift").read_text(encoding="utf-8")

    direct_block = text.split("private static let directMap: [String: String] = [")[1].split("]\n")[0]
    direct = re.findall(r'"([^"]+)"\s*:\s*"([^"]+)"', strip_line_comments(direct_block))

    cur_block = text.split("private static let curatedSuggestions: [String: [String]] = [")[1].split("]\n\n")[0]
    curated: list[tuple[str, list[str]]] = []
    for m in re.finditer(r'"([^"]+)"\s*:\s*\[([^\]]+)\]', strip_line_comments(cur_block)):
        curated.append((m.group(1), quoted_strings(m.group(2))))

    vi_ctx_block = text.split("private static let commonVietnameseContextWords: Set<String> = [")[1].split("]\n")[0]
    vi_ctx = quoted_strings(vi_ctx_block)

    en_keep_block = text.split("private static let commonEnglishKeepSet: Set<String> = [")[1].split("]\n")[0]
    en_keep = quoted_strings(en_keep_block)

    return direct, curated, vi_ctx, en_keep


def parse_diacritic_restorer() -> tuple[list[tuple[str, int]], list[str], list[str]]:
    text = (ROOT / "Sources/VitekSession/NLP/DiacriticRestorer.swift").read_text(encoding="utf-8")
    uni_block = text.split("let everydayUnigrams: [(String, Int)] = [")[1].split("]\n")[0]
    unigrams = [(w, int(s)) for w, s in re.findall(r'\("([^"]+)",\s*(\d+)\)', strip_line_comments(uni_block))]

    bi_block = text.split("let everydayBigrams: [String] = [")[1].split("]\n")[0]
    bigrams = quoted_strings(bi_block)

    tri_block = text.split("let everydayTrigrams: [String] = [")[1].split("]\n")[0]
    trigrams = quoted_strings(tri_block)

    return unigrams, bigrams, trigrams


def parse_homophone_pairs() -> list[tuple[str, str]]:
    text = (ROOT / "Sources/VitekSession/Prediction/WordPrediction.swift").read_text(encoding="utf-8")
    block = text.split("private static let pairs: [String: String] = [")[1].split("]\n")[0]
    return re.findall(r'"([^"]+)"\s*:\s*"([^"]+)"', strip_line_comments(block))


def parse_semantic_profiles() -> list[tuple[int, list[str], list[str]]]:
    text = (ROOT / "Sources/VitekSession/Prediction/SemanticRanker.swift").read_text(encoding="utf-8")
    block = text.split("private static let profiles: [TopicProfile] = [")[1].split("/// Reranks")[0]
    profiles: list[tuple[int, list[str], list[str]]] = []
    pattern = re.compile(
        r"TopicProfile\(\s*topic:\s*\.([a-zA-Z]+),\s*contextCues:\s*\[([^\]]+)\],\s*boostedWords:\s*\[([^\]]+)\]",
        re.DOTALL,
    )
    for m in pattern.finditer(block):
        topic_id = TOPIC_IDS[m.group(1)]
        cues = quoted_strings(m.group(2))
        boosted = quoted_strings(m.group(3))
        profiles.append((topic_id, cues, boosted))
    return profiles


def parse_domain_vocabulary_packs() -> tuple[list[tuple[str, int, int, int]], list[tuple[str, int]]]:
    text = (ROOT / "Sources/VitekSession/Prediction/DomainVocabularyPacks.swift").read_text(encoding="utf-8")
    specs = [
        ("techPhrases", "techEnglishTerms", DOMAIN_IDS["technology"], 1 << 0),
        ("financePhrases", "financeEnglishTerms", DOMAIN_IDS["business"], 1 << 1),
        ("legalPhrases", "legalEnglishTerms", DOMAIN_IDS["business"], 1 << 2),
        ("medicalPhrases", "medicalEnglishTerms", DOMAIN_IDS["health"], 1 << 3),
    ]
    entries: list[tuple[str, int, int, int]] = []
    english_terms: list[tuple[str, int]] = []
    for phrases_sym, en_sym, dom_id, bit in specs:
        phrase_block = text.split(f"static let {phrases_sym}: [String] = [")[1].split("]")[0]
        for phrase in quoted_strings(phrase_block):
            entries.append((phrase, dom_id, 760, bit))
        en_block = text.split(f"static let {en_sym}: [String] = [")[1].split("]")[0]
        for term in quoted_strings(en_block):
            english_terms.append((term.lower(), bit))
    return entries, english_terms


def generate() -> str:
    onsets, rhymes = parse_orthography()
    word_list, repeated_tone = parse_english_words()
    habits = parse_typing_habits()
    transposition_protected = parse_transposition_protected()
    common_english = parse_common_english()
    tech_tokens, vocab_entries = parse_builtin_vocabulary()
    domain_pack_entries, domain_pack_en_terms = parse_domain_vocabulary_packs()
    emoji_cats, emoji_single, emoji_two, emoji_extra = parse_emoji_suggestions()
    teencode_direct, teencode_curated, teencode_vi_ctx, teencode_en_keep = parse_teencode()
    diacritic_uni, diacritic_bi, diacritic_tri = parse_diacritic_restorer()
    homophones = parse_homophone_pairs()
    semantic_profiles = parse_semantic_profiles()

    # Fail fast on parser drift
    assert len(onsets) == 27, f"Expected 27 onsets, got {len(onsets)}"
    assert len(rhymes) == 160, f"Expected 160 rhymes, got {len(rhymes)}"
    assert len(word_list) == 91, f"Expected 91 English word list items, got {len(word_list)}"
    assert len(repeated_tone) == 215, f"Expected 215 repeated tone key words, got {len(repeated_tone)}"
    assert len(vocab_entries) == 2078, f"Expected 2078 vocabulary entries, got {len(vocab_entries)}"
    assert len(domain_pack_entries) >= 140, f"Expected >= 140 domain pack entries, got {len(domain_pack_entries)}"
    assert len(domain_pack_en_terms) >= 50, f"Expected >= 50 domain pack EN terms, got {len(domain_pack_en_terms)}"
    assert len(homophones) == 314, f"Expected 314 homophone pairs, got {len(homophones)}"
    assert len(semantic_profiles) == 7, f"Expected 7 semantic profiles, got {len(semantic_profiles)}"
    assert len(emoji_cats) == 4 and len(emoji_single) > 50 and len(emoji_two) > 10
    assert len(teencode_direct) > 100 and len(teencode_curated) == 8
    assert len(diacritic_uni) > 200 and len(diacritic_bi) > 100 and len(diacritic_tri) > 25

    parts: list[str] = [
        "// Generated from Sources/VitekEngine and Sources/VitekSession by scripts/generate_rust_data.py. Do not edit.",
        "#![allow(clippy::all)]",
        "#![allow(dead_code)]",
        "",
        fmt_str_slice("ONSETS", onsets),
        "",
        fmt_str_slice("RHYMES", rhymes),
        "",
        fmt_str_slice("ENGLISH_WORD_LIST", word_list),
        "",
        fmt_str_slice("REPEATED_TONE_KEY_WORDS", repeated_tone),
        "",
        fmt_str_slice("NEEDS_ENGLISH_CONTEXT", habits["needsEnglishContext"]),
        "",
        fmt_str_slice("VIETNAMESE_CUES", habits["vietnameseCues"]),
        "",
        fmt_str_slice("AMBIGUOUS", habits["ambiguous"]),
        "",
        fmt_str_slice("CODE_SWITCH_AMBIGUOUS", habits["codeSwitchAmbiguous"]),
        "",
        fmt_str_slice("ENGLISH_CUES", habits["englishCues"]),
        "",
        fmt_str_slice("TRANSPOSITION_PROTECTED_ENGLISH", transposition_protected),
        "",
        fmt_str_slice("COMMON_ENGLISH_WORDS", common_english),
        "",
        fmt_str_slice("TECHNICAL_TOKENS", tech_tokens),
        "",
    ]

    # Vocabulary entries: (text, domain_id, priority)
    lines = ["pub const VOCABULARY_ENTRIES: &[(&str, u8, i32)] = &["]
    for text, dom, prio in vocab_entries:
        lines.append(f"    ({rs_str(text)}, {dom}, {prio}),")
    lines.append("];")
    parts.append("\n".join(lines))
    parts.append("")

    # Opt-in domain vocabulary pack entries: (text, domain_id, priority, pack_bit)
    lines = ["pub const DOMAIN_PACK_ENTRIES: &[(&str, u8, i32, u8)] = &["]
    for text, dom, prio, bit in domain_pack_entries:
        lines.append(f"    ({rs_str(text)}, {dom}, {prio}, {bit}),")
    lines.append("];")
    parts.append("\n".join(lines))
    parts.append("")

    # Opt-in domain vocabulary pack protected English terms: (term, pack_bit)
    lines = ["pub const DOMAIN_PACK_ENGLISH_TERMS: &[(&str, u8)] = &["]
    for term, bit in domain_pack_en_terms:
        lines.append(f"    ({rs_str(term)}, {bit}),")
    lines.append("];")
    parts.append("\n".join(lines))
    parts.append("")

    # Emoji categories
    lines = ["pub const EMOJI_CATEGORIES: &[(&str, &[&str])] = &["]
    for title, emojis in emoji_cats:
        joined = ", ".join(rs_str(e) for e in emojis)
        lines.append(f"    ({rs_str(title)}, &[{joined}]),")
    lines.append("];")
    parts.append("\n".join(lines))
    parts.append("")
    parts.append(fmt_str_pair_slice("EMOJI_SINGLE_WORD", emoji_single))
    parts.append("")
    parts.append(fmt_str_pair_slice("EMOJI_TWO_WORD", emoji_two))
    parts.append("")
    parts.append(fmt_str_pair_slice("EMOJI_EXTRA_TAGS", emoji_extra))
    parts.append("")

    # Teencode
    parts.append(fmt_str_pair_slice("TEENCODE_DIRECT_MAP", teencode_direct))
    parts.append("")
    lines = ["pub const TEENCODE_CURATED_SUGGESTIONS: &[(&str, &[&str])] = &["]
    for key, values in teencode_curated:
        joined = ", ".join(rs_str(v) for v in values)
        lines.append(f"    ({rs_str(key)}, &[{joined}]),")
    lines.append("];")
    parts.append("\n".join(lines))
    parts.append("")
    parts.append(fmt_str_slice("TEENCODE_COMMON_VI_CONTEXT", teencode_vi_ctx))
    parts.append("")
    parts.append(fmt_str_slice("TEENCODE_COMMON_EN_KEEP", teencode_en_keep))
    parts.append("")

    # DiacriticRestorer
    parts.append(fmt_str_int_slice("DIACRITIC_UNIGRAMS", diacritic_uni))
    parts.append("")
    parts.append(fmt_str_slice("DIACRITIC_BIGRAMS", diacritic_bi))
    parts.append("")
    parts.append(fmt_str_slice("DIACRITIC_TRIGRAMS", diacritic_tri))
    parts.append("")

    # Homophones
    parts.append(fmt_str_pair_slice("HOMOPHONE_PAIRS", homophones))
    parts.append("")

    # Semantic profiles
    lines = ["pub const SEMANTIC_PROFILES: &[(u8, &[&str], &[&str])] = &["]
    for topic_id, cues, boosted in semantic_profiles:
        c_joined = ", ".join(rs_str(c) for c in cues)
        b_joined = ", ".join(rs_str(b) for b in boosted)
        lines.append(f"    ({topic_id}, &[{c_joined}], &[{b_joined}]),")
    lines.append("];")
    parts.append("\n".join(lines))
    parts.append("")

    return "\n".join(parts)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    content = generate()
    if args.check:
        if not OUT_PATH.exists() or OUT_PATH.read_text(encoding="utf-8") != content:
            raise SystemExit(
                f"Generated file is stale: {OUT_PATH.relative_to(ROOT)} "
                "(run python3 -I scripts/generate_rust_data.py)"
            )
        print(f"Checked {OUT_PATH.relative_to(ROOT)}")
    else:
        OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
        OUT_PATH.write_text(content, encoding="utf-8")
        print(f"Generated {OUT_PATH.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
