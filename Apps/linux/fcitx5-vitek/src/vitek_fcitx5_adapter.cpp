#include "vitek_fcitx5_adapter.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace vitek::fcitx5_host {

namespace {

std::vector<std::string> default_excluded_apps() {
    return {
        "kitty",
        "alacritty",
        "foot",
        "ghostty",
        "wezterm",
        "wezterm-gui",
        "konsole",
        "gnome-terminal",
        "gnome-terminal-server",
        "xterm",
        "urxvt",
        "st",
        "tilix",
        "terminator",
        "rio",
        "warp-terminal",
    };
}

bool is_utf8_continuation(unsigned char b) {
    return (b & 0xC0u) == 0x80u;
}

std::string trim_horizontal(std::string_view sv) {
    std::size_t start = 0;
    while (start < sv.size() && (sv[start] == ' ' || sv[start] == '\t' || sv[start] == '\r')) {
        ++start;
    }
    std::size_t end = sv.size();
    while (end > start && (sv[end - 1] == ' ' || sv[end - 1] == '\t' || sv[end - 1] == '\r')) {
        --end;
    }
    return std::string(sv.substr(start, end - start));
}

std::string unescape_value(std::string_view raw) {
    std::string out;
    out.reserve(raw.size());
    for (std::size_t i = 0; i < raw.size(); ++i) {
        if (raw[i] == '\\' && i + 1 < raw.size()) {
            const char next = raw[i + 1];
            if (next == 'n') {
                out.push_back('\n');
                ++i;
                continue;
            }
            if (next == 'r') {
                out.push_back('\r');
                ++i;
                continue;
            }
            if (next == 't') {
                out.push_back('\t');
                ++i;
                continue;
            }
            if (next == '\\') {
                out.push_back('\\');
                ++i;
                continue;
            }
        }
        out.push_back(raw[i]);
    }
    return out;
}

bool is_space_or_punct_break_char(unsigned char b) {
    return b == ' ' || b == '\t' || b == '\n' || b == '\r' ||
           b == '.' || b == ',' || b == ';' || b == ':' ||
           b == '!' || b == '?' || b == '(' || b == ')' ||
           b == '[' || b == ']' || b == '{' || b == '}' ||
           b == '"' || b == '\'' || b == '/' || b == '\\';
}

std::string encode_utf8_scalar(std::uint32_t cp) {
    std::string out;
    if (cp <= 0x7Fu) {
        out.push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FFu) {
        out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0xFFFFu) {
        out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0x10FFFFu) {
        out.push_back(static_cast<char>(0xF0u | (cp >> 18)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    }
    return out;
}

std::string utf8_suffix_by_codepoints(std::string_view text, std::size_t max_cp) {
    std::size_t count = 0;
    std::size_t idx = text.size();
    while (idx > 0 && count < max_cp) {
        --idx;
        if (!is_utf8_continuation(static_cast<unsigned char>(text[idx]))) {
            ++count;
        }
    }
    return std::string(text.substr(idx));
}

bool ends_with(std::string_view text, std::string_view suffix) {
    return text.size() >= suffix.size() &&
           text.compare(text.size() - suffix.size(), suffix.size(), suffix) == 0;
}

std::string strip_csv_quotes(std::string_view sv) {
    if (sv.size() >= 2 && sv.front() == '"' && sv.back() == '"') {
        std::string out;
        out.reserve(sv.size() - 2);
        for (std::size_t i = 1; i + 1 < sv.size(); ++i) {
            if (sv[i] == '"' && i + 2 < sv.size() && sv[i + 1] == '"') {
                out.push_back('"');
                ++i;
            } else {
                out.push_back(sv[i]);
            }
        }
        return out;
    }
    return std::string(sv);
}

bool parse_csv_line(std::string_view line, std::string &abbr, std::string &exp) {
    bool in_quotes = false;
    std::size_t comma_pos = std::string_view::npos;
    for (std::size_t i = 0; i < line.size(); ++i) {
        if (line[i] == '"') {
            if (in_quotes && i + 1 < line.size() && line[i + 1] == '"') {
                ++i;
            } else {
                in_quotes = !in_quotes;
            }
        } else if (line[i] == ',' && !in_quotes) {
            comma_pos = i;
            break;
        }
    }
    if (comma_pos == std::string_view::npos) {
        return false;
    }
    abbr = strip_csv_quotes(trim_horizontal(line.substr(0, comma_pos)));
    exp = unescape_value(strip_csv_quotes(trim_horizontal(line.substr(comma_pos + 1))));
    return !abbr.empty() && !exp.empty();
}

} // namespace

// MARK: - Helpers

AdapterConfig AdapterConfig::with_defaults() {
    AdapterConfig cfg;
    cfg.excluded_apps = default_excluded_apps();
    return cfg;
}

std::uint32_t utf8_codepoint_count(std::string_view text) {
    std::uint32_t count = 0;
    for (unsigned char b : text) {
        if (!is_utf8_continuation(b)) {
            ++count;
        }
    }
    return count;
}

std::string_view utf8_prefix_by_codepoints(std::string_view text, std::uint32_t count) {
    if (count == 0) {
        return {};
    }
    std::uint32_t seen = 0;
    for (std::size_t i = 0; i < text.size(); ++i) {
        if (!is_utf8_continuation(static_cast<unsigned char>(text[i]))) {
            if (seen == count) {
                return text.substr(0, i);
            }
            ++seen;
        }
    }
    return text;
}

std::string extract_trailing_word_utf8(std::string_view before_caret) {
    if (before_caret.empty()) {
        return {};
    }
    std::size_t start = before_caret.size();
    while (start > 0) {
        const auto ch = static_cast<unsigned char>(before_caret[start - 1]);
        if (ch < 0x80u) {
            if (std::isalpha(ch) != 0) {
                --start;
                continue;
            }
            break;
        }
        // Scan backward to start of this UTF-8 scalar.
        std::size_t cp_start = start - 1;
        while (cp_start > 0 && is_utf8_continuation(static_cast<unsigned char>(before_caret[cp_start]))) {
            --cp_start;
        }
        // Stop at UTF-8 punctuation/whitespace (multi-byte common spaces/dashes/quotes).
        const auto lead = static_cast<unsigned char>(before_caret[cp_start]);
        if (lead == 0xC2u && start - cp_start == 2 &&
            static_cast<unsigned char>(before_caret[cp_start + 1]) == 0xA0u) {
            break; // NBSP
        }
        if (lead == 0xE2u) {
            break; // general punctuation / smart quotes / dashes
        }
        start = cp_start;
    }
    return std::string(before_caret.substr(start));
}

std::string lowercase_ascii(std::string_view text) {
    std::string out(text);
    for (char &ch : out) {
        ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
    }
    return out;
}

std::string program_basename(std::string_view path_or_name) {
    const std::size_t slash = path_or_name.find_last_of('/');
    const std::string_view base = (slash == std::string_view::npos) ? path_or_name : path_or_name.substr(slash + 1);
    return lowercase_ascii(base);
}

std::vector<std::pair<std::string, std::string>> parse_shortcut_file(std::string_view content) {
    std::vector<std::pair<std::string, std::string>> entries;
    std::size_t pos = 0;
    while (pos < content.size()) {
        const std::size_t nl = content.find('\n', pos);
        const std::string_view raw_line =
            (nl == std::string_view::npos) ? content.substr(pos) : content.substr(pos, nl - pos);
        pos = (nl == std::string_view::npos) ? content.size() : nl + 1;

        const std::string line = trim_horizontal(raw_line);
        if (line.empty() || line[0] == '#' || line[0] == ';') {
            continue;
        }
        const std::size_t tab = line.find('\t');
        if (tab != std::string::npos) {
            const std::string abbr = trim_horizontal(std::string_view(line).substr(0, tab));
            const std::string exp = unescape_value(std::string_view(line).substr(tab + 1));
            if (!abbr.empty() && !exp.empty()) {
                entries.emplace_back(abbr, exp);
            }
            continue;
        }
        if (line.front() == '"' || line.find(',') != std::string::npos) {
            std::string abbr;
            std::string exp;
            if (parse_csv_line(line, abbr, exp)) {
                entries.emplace_back(std::move(abbr), std::move(exp));
                continue;
            }
        }
        const std::size_t colon = line.find(':');
        if (colon != std::string::npos) {
            const std::string abbr = trim_horizontal(std::string_view(line).substr(0, colon));
            const std::string exp = unescape_value(trim_horizontal(std::string_view(line).substr(colon + 1)));
            if (!abbr.empty() && !exp.empty()) {
                entries.emplace_back(abbr, exp);
            }
            continue;
        }
        const std::size_t space = line.find(' ');
        if (space != std::string::npos) {
            const std::string abbr = trim_horizontal(std::string_view(line).substr(0, space));
            const std::string exp = unescape_value(trim_horizontal(std::string_view(line).substr(space + 1)));
            if (!abbr.empty() && !exp.empty()) {
                entries.emplace_back(abbr, exp);
            }
        }
    }
    return entries;
}

std::vector<std::string> parse_word_list_file(std::string_view content) {
    std::vector<std::string> words;
    std::size_t pos = 0;
    while (pos < content.size()) {
        const std::size_t nl = content.find('\n', pos);
        const std::string_view raw_line =
            (nl == std::string_view::npos) ? content.substr(pos) : content.substr(pos, nl - pos);
        pos = (nl == std::string_view::npos) ? content.size() : nl + 1;
        const std::string word = trim_horizontal(raw_line);
        if (!word.empty() && word[0] != '#') {
            words.push_back(word);
        }
    }
    return words;
}

// MARK: - VitekFcitx5Adapter

VitekFcitx5Adapter::VitekFcitx5Adapter(AdapterConfig config)
    : config_(std::move(config)) {
    for (const auto &app : config_.excluded_apps) {
        const std::string base = program_basename(app);
        if (!base.empty()) {
            excluded_set_.insert(base);
        }
    }
    const VitekOptions opts = make_core_options();
    handle_.reset(vitek_session_create(&opts));
    (void)vitek_session_set_vocabulary_packs(handle_.get(), config_.vocabulary_packs_csv.c_str());
    std::array<VitekCommand, 4> cmds{};
    (void)vitek_session_set_vietnamese(
        handle_.get(),
        config_.vietnamese_enabled,
        cmds.data(),
        static_cast<std::int32_t>(cmds.size())
    );
}

VitekOptions VitekFcitx5Adapter::make_core_options() const {
    VitekOptions opts = vitek_options_default();
    opts.input_method = static_cast<std::uint32_t>(config_.input_method);
    opts.tone_style = static_cast<std::uint32_t>(config_.tone_style);
    opts.automatically_detects_method = config_.automatically_detects_method ? 1u : 0u;
    opts.spell_check = config_.spell_check ? 1u : 0u;
    opts.restore_invalid_words = config_.restore_invalid_words ? 1u : 0u;
    opts.standalone_w = config_.standalone_w ? 1u : 0u;
    opts.bracket_vowels = config_.bracket_vowels ? 1u : 0u;
    opts.quick_start_consonants = config_.quick_start_consonants ? 1u : 0u;
    opts.quick_end_consonants = config_.quick_end_consonants ? 1u : 0u;
    opts.keep_english_words = config_.keep_english_words ? 1u : 0u;
    opts.quick_telex_w = config_.quick_telex_w ? 1u : 0u;
    opts.smart_typo_recovery = config_.smart_typo_recovery ? 1u : 0u;
    opts.shortcuts_in_english_mode = config_.shortcuts_in_english_mode ? 1u : 0u;
    opts.auto_normalize_teencode = config_.auto_normalize_teencode ? 1u : 0u;
    return opts;
}

void VitekFcitx5Adapter::set_config(const AdapterConfig &config) {
    config_ = config;
    excluded_set_.clear();
    for (const auto &app : config_.excluded_apps) {
        const std::string base = program_basename(app);
        if (!base.empty()) {
            excluded_set_.insert(base);
        }
    }
    const VitekOptions opts = make_core_options();
    vitek_session_set_options(handle_.get(), &opts);
    (void)vitek_session_set_vocabulary_packs(handle_.get(), config_.vocabulary_packs_csv.c_str());
}

void VitekFcitx5Adapter::set_shortcuts(const std::vector<std::pair<std::string, std::string>> &entries) {
    shortcuts_ = entries;
    if (entries.empty()) {
        (void)vitek_session_set_shortcuts(handle_.get(), nullptr, nullptr, 0);
        return;
    }
    std::vector<const char *> abbrs;
    std::vector<const char *> exps;
    abbrs.reserve(entries.size());
    exps.reserve(entries.size());
    for (const auto &[abbr, exp] : entries) {
        abbrs.push_back(abbr.c_str());
        exps.push_back(exp.c_str());
    }
    (void)vitek_session_set_shortcuts(
        handle_.get(),
        abbrs.data(),
        exps.data(),
        static_cast<std::int32_t>(entries.size())
    );
}

void VitekFcitx5Adapter::set_custom_english_words(const std::vector<std::string> &words) {
    custom_english_words_ = words;
    if (words.empty()) {
        (void)vitek_session_set_custom_english_words(handle_.get(), nullptr, 0);
        return;
    }
    std::vector<const char *> ptrs;
    ptrs.reserve(words.size());
    for (const auto &w : words) {
        ptrs.push_back(w.c_str());
    }
    (void)vitek_session_set_custom_english_words(
        handle_.get(),
        ptrs.data(),
        static_cast<std::int32_t>(words.size())
    );
}

bool VitekFcitx5Adapter::is_excluded_program(const FocusContext &focus) const {
    if (focus.is_terminal) {
        return true;
    }
    if (focus.program.empty()) {
        return false;
    }
    return excluded_set_.contains(program_basename(focus.program));
}

bool VitekFcitx5Adapter::effective_vietnamese(const FocusContext &focus) const {
    if (focus.is_password) {
        return false;
    }
    const std::string app = program_basename(focus.program);
    if (is_excluded_program(focus)) {
        return false;
    }
    if (config_.remember_app_mode && !app.empty()) {
        const auto it = per_app_modes_.find(app);
        if (it != per_app_modes_.end()) {
            return it->second;
        }
    }
    return config_.vietnamese_enabled;
}

bool VitekFcitx5Adapter::is_vietnamese() const {
    return vitek_session_is_vietnamese(handle_.get());
}

bool VitekFcitx5Adapter::is_composing() const {
    return vitek_session_is_composing(handle_.get());
}

void VitekFcitx5Adapter::sync_core_mode(bool enabled, AdapterResponse &resp) {
    if (vitek_session_is_vietnamese(handle_.get()) == enabled) {
        return;
    }
    std::array<VitekCommand, 8> cmds{};
    const std::int32_t n = vitek_session_set_vietnamese(
        handle_.get(),
        enabled,
        cmds.data(),
        static_cast<std::int32_t>(cmds.size())
    );
    apply_commands(cmds.data(), n, resp);
    resp.status_changed = true;
}

void VitekFcitx5Adapter::apply_focus_mode(const FocusContext &focus, AdapterResponse &resp) {
    const std::string app = program_basename(focus.program);
    if (app != last_program_) {
        last_program_ = app;
        typed_context_.clear();
        last_was_space_ = false;
    }
    const bool desired = effective_vietnamese(focus);
    sync_core_mode(desired, resp);
}

AdapterResponse VitekFcitx5Adapter::toggle_vietnamese(const FocusContext &focus) {
    AdapterResponse resp;
    if (focus.is_password) {
        return resp;
    }
    const bool current = effective_vietnamese(focus);
    const bool next = !current;
    const std::string app = program_basename(focus.program);
    if (config_.remember_app_mode && !app.empty() && !is_excluded_program(focus)) {
        per_app_modes_[app] = next;
    } else if (!is_excluded_program(focus)) {
        config_.vietnamese_enabled = next;
    }
    sync_core_mode(next, resp);
    resp.status_changed = true;
    clear_candidates(resp);
    resp.pass_through = false;
    return resp;
}

void VitekFcitx5Adapter::apply_commands(const VitekCommand *cmds, std::int32_t count, AdapterResponse &resp) {
    const std::int32_t safe_count = std::min<std::int32_t>(count, 8);
    for (std::int32_t i = 0; i < safe_count; ++i) {
        const VitekCommand &cmd = cmds[i];
        if (cmd.kind == VITEK_CMD_MARK) {
            preedit_.assign(cmd.text_utf8 != nullptr ? cmd.text_utf8 : "", cmd.text_len);
            resp.set_preedit = preedit_;
        } else if (cmd.kind == VITEK_CMD_INSERT) {
            if (!preedit_.empty()) {
                preedit_.clear();
                resp.set_preedit = std::string{};
            }
            if (cmd.text_utf8 != nullptr && cmd.text_len > 0) {
                const std::string_view text(cmd.text_utf8, cmd.text_len);
                resp.commit_text.append(text);
                append_context(text);
            }
        } else if (cmd.kind == VITEK_CMD_MOVE_CARET_LEFT) {
            resp.move_caret_left_chars += cmd.back_chars;
        }
    }
}

bool VitekFcitx5Adapter::composing_with_marks() const {
    return std::any_of(preedit_.begin(), preedit_.end(), [](char ch) {
        return static_cast<unsigned char>(ch) >= 0x80u;
    });
}

bool VitekFcitx5Adapter::can_accept_with_space() const {
    if (config_.suggestion_accept_mode != SuggestionAcceptMode::TabOrSpace || candidates_.empty()) {
        return false;
    }
    const std::size_t idx = std::min(selected_candidate_, candidates_.size() - 1);
    const AdapterCandidate &cand = candidates_[idx];
    if (cand.source == VITEK_CANDIDATE_IDENTIFIER || cand.source == VITEK_CANDIDATE_KEYWORD) {
        return false;
    }
    if (did_cycle_selection_) {
        return true;
    }
    const bool is_inline_utility =
        cand.replacement_utf16_len >= 0 && !ends_with(cand.expected_suffix, " ");
    if (is_inline_utility) {
        return true;
    }
    return is_composing();
}

std::string VitekFcitx5Adapter::compute_primary_badge() const {
    switch (config_.suggestion_accept_mode) {
    case SuggestionAcceptMode::AltSpace:
        return "⌥␣";
    case SuggestionAcceptMode::Tab:
        return "⇥";
    case SuggestionAcceptMode::TabOrSpace:
        return can_accept_with_space() ? "⇥/␣" : "⇥";
    }
    return "⇥";
}

void VitekFcitx5Adapter::clear_candidates(AdapterResponse &resp) {
    if (!candidates_.empty()) {
        candidates_.clear();
        selected_candidate_ = 0;
        did_cycle_selection_ = false;
        resp.update_candidates = true;
        resp.candidates.clear();
        resp.selected_candidate = 0;
        resp.primary_key_badge.clear();
    }
}

bool VitekFcitx5Adapter::evaluate_candidate_shortcut(
    const KeyInput &key,
    const SurroundingSnapshot &surrounding,
    AdapterResponse &resp
) {
    if (candidates_.empty()) {
        return false;
    }
    const std::size_t count = candidates_.size();
    const std::size_t active = std::min(selected_candidate_, count - 1);
    const bool no_mods = !key.shift && !key.ctrl && !key.alt && !key.super_key;
    const bool only_alt = key.alt && !key.ctrl && !key.shift && !key.super_key;
    const bool only_ctrl = key.ctrl && !key.alt && !key.shift && !key.super_key;

    // Direct numeric pick: Alt+1..Alt+5
    if (only_alt && key.special == SpecialKey::Digit && key.digit_value >= 1 && key.digit_value <= 5) {
        const auto idx = static_cast<std::size_t>(key.digit_value - 1);
        if (idx < count) {
            resp = accept_candidate(idx, surrounding);
            return true;
        }
        return false;
    }

    // Backwards-compatible Alt+Space always accepts active candidate.
    if (only_alt && key.special == SpecialKey::Space) {
        resp = accept_candidate(active, surrounding);
        return true;
    }

    // Cycle forward: Alt+Tab or Ctrl+N
    if ((only_alt && key.special == SpecialKey::Tab) ||
        (only_ctrl && (key.unicode_scalar == 'n' || key.unicode_scalar == 'N'))) {
        selected_candidate_ = (active + 1) % count;
        did_cycle_selection_ = true;
        resp.pass_through = false;
        resp.update_candidates = true;
        resp.candidates = candidates_;
        resp.selected_candidate = selected_candidate_;
        resp.primary_key_badge = compute_primary_badge();
        return true;
    }

    // Cycle backward: Alt+Shift+Tab or Ctrl+P
    if ((key.alt && key.shift && !key.ctrl && !key.super_key && key.special == SpecialKey::Tab) ||
        (only_ctrl && (key.unicode_scalar == 'p' || key.unicode_scalar == 'P'))) {
        selected_candidate_ = (active + count - 1) % count;
        did_cycle_selection_ = true;
        resp.pass_through = false;
        resp.update_candidates = true;
        resp.candidates = candidates_;
        resp.selected_candidate = selected_candidate_;
        resp.primary_key_badge = compute_primary_badge();
        return true;
    }

    // Shift+Tab always passes through to the host application.
    if (key.shift && !key.ctrl && !key.alt && !key.super_key && key.special == SpecialKey::Tab) {
        return false;
    }

    // Plain Tab accepts active candidate in Tab and TabOrSpace modes.
    if (no_mods && key.special == SpecialKey::Tab &&
        (config_.suggestion_accept_mode == SuggestionAcceptMode::Tab ||
         config_.suggestion_accept_mode == SuggestionAcceptMode::TabOrSpace)) {
        resp = accept_candidate(active, surrounding);
        return true;
    }

    // Plain Space accepts only when policy permits.
    if (no_mods && key.special == SpecialKey::Space && can_accept_with_space()) {
        resp = accept_candidate(active, surrounding);
        return true;
    }

    // Return accepts only after explicit cycling.
    if (no_mods && key.special == SpecialKey::Return && did_cycle_selection_) {
        resp = accept_candidate(active, surrounding);
        return true;
    }

    // Escape dismisses bar; let Esc fall through to raw-key restore when composing with marks.
    if (no_mods && key.special == SpecialKey::Escape) {
        const bool keep_for_restore = composing_with_marks();
        clear_candidates(resp);
        if (!keep_for_restore) {
            resp.pass_through = false;
            return true;
        }
        return false;
    }

    return false;
}

bool VitekFcitx5Adapter::is_mark_key(std::uint32_t scalar) const {
    if (scalar >= 0x80u) {
        return false;
    }
    const auto lower = static_cast<char>(std::tolower(static_cast<int>(scalar)));
    switch (lower) {
    case 's': case 'f': case 'r': case 'x': case 'j': case 'z':
    case 'a': case 'e': case 'o': case 'w': case 'd':
        return config_.input_method == VITEK_INPUT_TELEX || config_.automatically_detects_method;
    case '0': case '1': case '2': case '3': case '4':
    case '5': case '6': case '7': case '8': case '9':
        return config_.input_method == VITEK_INPUT_VNI || config_.automatically_detects_method;
    case '[': case ']': case '{': case '}':
        return config_.bracket_vowels && config_.input_method == VITEK_INPUT_TELEX;
    default:
        return false;
    }
}

AdapterResponse VitekFcitx5Adapter::handle_key(
    const KeyInput &key,
    const FocusContext &focus,
    const SurroundingSnapshot &surrounding
) {
    AdapterResponse resp;
    if (focus.is_password) {
        vitek_session_discard(handle_.get());
        preedit_.clear();
        typed_context_.clear();
        last_was_space_ = false;
        clear_candidates(resp);
        if (vitek_session_is_vietnamese(handle_.get())) {
            sync_core_mode(false, resp);
        }
        resp.pass_through = true;
        return resp;
    }

    apply_focus_mode(focus, resp);

    if (evaluate_candidate_shortcut(key, surrounding, resp)) {
        return resp;
    }

    const bool has_command_mod = key.ctrl || key.alt || key.super_key;
    const bool no_mods = !key.shift && !has_command_mod;

    // Escape restores raw keys when composing.
    if (no_mods && key.special == SpecialKey::Escape && is_composing()) {
        std::array<VitekCommand, 8> cmds{};
        const std::int32_t n = vitek_session_restore_raw_keys(
            handle_.get(),
            cmds.data(),
            static_cast<std::int32_t>(cmds.size())
        );
        if (n > 0) {
            apply_commands(cmds.data(), n, resp);
            preedit_.clear();
            resp.set_preedit = std::string{};
            clear_candidates(resp);
            resp.pass_through = false;
            last_was_space_ = false;
            return resp;
        }
    }

    // Navigation, Return, Tab, Escape (not composing), or Ctrl/Alt/Super chords act as boundaries.
    if (has_command_mod || key.special == SpecialKey::Navigation ||
        key.special == SpecialKey::Return || key.special == SpecialKey::Tab ||
        key.special == SpecialKey::Escape) {
        std::array<VitekCommand, 8> cmds{};
        bool pass = true;
        const std::int32_t n = vitek_session_handle_key(
            handle_.get(),
            0,
            VITEK_EVENT_BOUNDARY,
            &pass,
            cmds.data(),
            static_cast<std::int32_t>(cmds.size())
        );
        apply_commands(cmds.data(), n, resp);
        clear_candidates(resp);
        if (key.special == SpecialKey::Navigation || has_command_mod) {
            typed_context_.clear();
        } else if (key.special == SpecialKey::Return) {
            append_context("\n");
        }
        last_was_space_ = false;
        resp.pass_through = true;
        return resp;
    }

    // Backspace
    if (key.special == SpecialKey::Backspace) {
        std::array<VitekCommand, 8> cmds{};
        bool pass = true;
        const std::int32_t n = vitek_session_handle_key(
            handle_.get(),
            0,
            VITEK_EVENT_BACKSPACE,
            &pass,
            cmds.data(),
            static_cast<std::int32_t>(cmds.size())
        );
        apply_commands(cmds.data(), n, resp);
        if (pass) {
            pop_context_codepoint();
        }
        last_was_space_ = false;
        resp.pass_through = pass;
        refresh_candidates(surrounding, resp);
        return resp;
    }

    const std::uint32_t scalar = (key.special == SpecialKey::Space) ? ' ' : key.unicode_scalar;
    if (scalar == 0) {
        resp.pass_through = true;
        return resp;
    }

    const bool has_clean_surrounding =
        focus.supports_surrounding && surrounding.valid && surrounding.cursor_cp == surrounding.anchor_cp;

    // Smart double-space punctuation & left punctuation snap (only when idle & surrounding verified).
    if (is_vietnamese() && !is_composing() && has_clean_surrounding && config_.smart_punctuation) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);

        if (config_.double_space_period && key.special == SpecialKey::Space &&
            last_was_space_ && ends_with(before, " ") && before.size() >= 2) {
            const std::string_view clause_sv = before.substr(0, before.size() - 1);
            if (!clause_sv.empty() && !is_space_or_punct_break_char(static_cast<unsigned char>(clause_sv.back()))) {
                const std::string clause(clause_sv);
                std::array<char, 16> punct_buf{};
                const std::int32_t len = vitek_smart_double_space_punctuation(
                    clause.c_str(),
                    punct_buf.data(),
                    static_cast<std::int32_t>(punct_buf.size())
                );
                if (len > 0) {
                    resp.delete_surrounding_chars = 1;
                    resp.commit_text.assign(punct_buf.data(), static_cast<std::size_t>(len));
                    pop_context_codepoint();
                    append_context(resp.commit_text);
                    last_was_space_ = false;
                    resp.pass_through = false;
                    clear_candidates(resp);
                    return resp;
                }
            }
        }

        if (scalar < 0x80u && (scalar == ',' || scalar == '.' || scalar == '!' ||
                               scalar == '?' || scalar == ';' || scalar == ':')) {
            const std::string before_str(before);
            if (vitek_smart_should_snap_left(scalar, before_str.c_str())) {
                resp.delete_surrounding_chars = 1;
                resp.commit_text = encode_utf8_scalar(scalar);
                resp.commit_text.push_back(' ');
                pop_context_codepoint();
                append_context(resp.commit_text);
                last_was_space_ = true;
                resp.pass_through = false;
                clear_candidates(resp);
                return resp;
            }
        }
    }

    // Edit previous word when pressing a mark key immediately after a committed Vietnamese word.
    if (config_.edit_previous_word && is_vietnamese() && !is_composing() &&
        has_clean_surrounding && is_mark_key(scalar)) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);
        const std::string word = extract_trailing_word_utf8(before);
        if (!word.empty() && vitek_session_resume(handle_.get(), word.c_str())) {
            preedit_ = word;
            std::array<VitekCommand, 8> cmds{};
            bool pass = true;
            const std::int32_t n = vitek_session_handle_key(
                handle_.get(),
                scalar,
                VITEK_EVENT_CHARACTER,
                &pass,
                cmds.data(),
                static_cast<std::int32_t>(cmds.size())
            );
            AdapterResponse resumed_resp;
            apply_commands(cmds.data(), n, resumed_resp);
            const bool actually_changed =
                !pass && resumed_resp.set_preedit.has_value() && *resumed_resp.set_preedit != word;
            if (actually_changed) {
                resumed_resp.delete_surrounding_chars = utf8_codepoint_count(word);
                resumed_resp.pass_through = false;
                last_was_space_ = false;
                // Trim the replaced word from fallback context buffer.
                for (std::uint32_t i = 0; i < resumed_resp.delete_surrounding_chars; ++i) {
                    pop_context_codepoint();
                }
                refresh_candidates(surrounding, resumed_resp);
                return resumed_resp;
            }
            // No diacritic change occurred (e.g. English word or plain letter) -> discard cleanly.
            vitek_session_discard(handle_.get());
            preedit_.clear();
        }
    }

    // Normal keystroke processing through VitekCore C ABI.
    std::array<VitekCommand, 8> cmds{};
    bool pass = true;
    const std::int32_t n = vitek_session_handle_key(
        handle_.get(),
        scalar,
        VITEK_EVENT_CHARACTER,
        &pass,
        cmds.data(),
        static_cast<std::int32_t>(cmds.size())
    );
    apply_commands(cmds.data(), n, resp);
    resp.pass_through = pass;
    if (pass) {
        const std::string utf8 = encode_utf8_scalar(scalar);
        append_context(utf8);
        last_was_space_ = (scalar == ' ');
    } else {
        last_was_space_ = false;
    }
    refresh_candidates(surrounding, resp);
    return resp;
}

std::string VitekFcitx5Adapter::build_context_before_caret(const SurroundingSnapshot &surrounding) const {
    if (surrounding.valid && surrounding.cursor_cp == surrounding.anchor_cp) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);
        return utf8_suffix_by_codepoints(before, kMaxContextCodepoints);
    }
    return typed_context_;
}

void VitekFcitx5Adapter::refresh_candidates(const SurroundingSnapshot &surrounding, AdapterResponse &resp) {
    if (!config_.show_suggestions || !is_vietnamese()) {
        clear_candidates(resp);
        return;
    }
    std::string context = build_context_before_caret(surrounding);
    if (!preedit_.empty()) {
        context.append(preedit_);
    }
    if (context.empty()) {
        clear_candidates(resp);
        return;
    }

    std::array<VitekCandidate, 5> raw{};
    const std::int32_t n = vitek_session_suggest_ex(
        handle_.get(),
        context.c_str(),
        preedit_.c_str(),
        static_cast<std::int32_t>(raw.size()),
        true,
        raw.data(),
        static_cast<std::int32_t>(raw.size())
    );
    if (n <= 0) {
        clear_candidates(resp);
        return;
    }

    candidates_.clear();
    candidates_.reserve(static_cast<std::size_t>(n));
    for (std::int32_t i = 0; i < n && i < static_cast<std::int32_t>(raw.size()); ++i) {
        AdapterCandidate cand;
        cand.text.assign(raw[i].text_utf8 != nullptr ? raw[i].text_utf8 : "", raw[i].text_len);
        if (raw[i].expected_suffix_utf8 != nullptr && raw[i].expected_suffix_len > 0) {
            cand.expected_suffix.assign(raw[i].expected_suffix_utf8, raw[i].expected_suffix_len);
        }
        cand.source = raw[i].source;
        cand.score = raw[i].score;
        cand.replacement_utf16_len = raw[i].replacement_utf16_len;
        cand.appends_space = (raw[i].appends_space != 0);
        candidates_.push_back(std::move(cand));
    }
    selected_candidate_ = 0;
    did_cycle_selection_ = false;
    resp.update_candidates = true;
    resp.candidates = candidates_;
    resp.selected_candidate = 0;
    resp.primary_key_badge = compute_primary_badge();
}

AdapterResponse VitekFcitx5Adapter::accept_candidate(
    std::size_t index,
    const SurroundingSnapshot &surrounding
) {
    AdapterResponse resp;
    if (index >= candidates_.size()) {
        return resp;
    }
    const AdapterCandidate cand = candidates_[index];
    std::string insertion = cand.text;
    if (cand.appends_space) {
        insertion.push_back(' ');
    }

    // Inline suffix replacement (`=45k*12`, `:cuoi`, homophone fixes).
    if (!cand.expected_suffix.empty() && cand.replacement_utf16_len >= 0) {
        const std::string before = build_context_before_caret(surrounding);
        const std::string combined = preedit_.empty() ? before : (before + preedit_);
        if (!ends_with(combined, cand.expected_suffix)) {
            clear_candidates(resp);
            return resp;
        }
        if (!preedit_.empty()) {
            const std::uint32_t pre_cp = utf8_codepoint_count(preedit_);
            const std::uint32_t suf_cp = utf8_codepoint_count(cand.expected_suffix);
            if (suf_cp > pre_cp) {
                resp.delete_surrounding_chars = suf_cp - pre_cp;
            }
            vitek_session_discard(handle_.get());
            preedit_.clear();
            resp.set_preedit = std::string{};
        } else {
            resp.delete_surrounding_chars = utf8_codepoint_count(cand.expected_suffix);
        }
        resp.commit_text = insertion;
        const std::uint32_t del_cp = utf8_codepoint_count(cand.expected_suffix);
        for (std::uint32_t i = 0; i < del_cp; ++i) {
            pop_context_codepoint();
        }
        append_context(insertion);
        last_was_space_ = cand.appends_space;
        clear_candidates(resp);
        resp.pass_through = false;
        return resp;
    }

    // Regular word / phrase / shortcut completion.
    vitek_session_discard(handle_.get());
    if (!preedit_.empty()) {
        preedit_.clear();
        resp.set_preedit = std::string{};
    }
    resp.commit_text = insertion;
    append_context(insertion);
    last_was_space_ = cand.appends_space;
    clear_candidates(resp);
    resp.pass_through = false;
    return resp;
}

AdapterResponse VitekFcitx5Adapter::flush() {
    AdapterResponse resp;
    std::array<VitekCommand, 8> cmds{};
    const std::int32_t n = vitek_session_flush(
        handle_.get(),
        cmds.data(),
        static_cast<std::int32_t>(cmds.size())
    );
    apply_commands(cmds.data(), n, resp);
    if (!preedit_.empty()) {
        preedit_.clear();
        resp.set_preedit = std::string{};
    }
    clear_candidates(resp);
    last_was_space_ = false;
    return resp;
}

void VitekFcitx5Adapter::reset() {
    vitek_session_discard(handle_.get());
    preedit_.clear();
    typed_context_.clear();
    candidates_.clear();
    selected_candidate_ = 0;
    did_cycle_selection_ = false;
    last_was_space_ = false;
}

AdapterResponse VitekFcitx5Adapter::deactivate() {
    AdapterResponse resp = flush();
    typed_context_.clear();
    return resp;
}

void VitekFcitx5Adapter::append_context(std::string_view text) {
    typed_context_.append(text);
    if (utf8_codepoint_count(typed_context_) > kMaxContextCodepoints) {
        typed_context_ = utf8_suffix_by_codepoints(typed_context_, kMaxContextCodepoints);
    }
}

void VitekFcitx5Adapter::pop_context_codepoint() {
    while (!typed_context_.empty()) {
        const auto b = static_cast<unsigned char>(typed_context_.back());
        typed_context_.pop_back();
        if (!is_utf8_continuation(b)) {
            break;
        }
    }
}

namespace {

std::string json_escape_str(std::string_view input) {
    std::string out;
    out.reserve(input.size() + 8);
    for (unsigned char ch : input) {
        switch (ch) {
        case '"': out.append("\\\""); break;
        case '\\': out.append("\\\\"); break;
        case '\n': out.append("\\n"); break;
        case '\r': out.append("\\r"); break;
        case '\t': out.append("\\t"); break;
        default: out.push_back(static_cast<char>(ch)); break;
        }
    }
    return out;
}

std::string extract_json_string(const std::string &json, std::size_t &pos) {
    if (pos >= json.size() || json[pos] != '"') {
        return {};
    }
    ++pos;
    std::string out;
    while (pos < json.size()) {
        const char ch = json[pos++];
        if (ch == '"') {
            return out;
        }
        if (ch == '\\' && pos < json.size()) {
            const char esc = json[pos++];
            switch (esc) {
            case '"': out.push_back('"'); break;
            case '\\': out.push_back('\\'); break;
            case '/': out.push_back('/'); break;
            case 'n': out.push_back('\n'); break;
            case 'r': out.push_back('\r'); break;
            case 't': out.push_back('\t'); break;
            default: out.push_back(esc); break;
            }
        } else {
            out.push_back(ch);
        }
    }
    return out;
}

std::optional<std::size_t> find_top_section(const std::string &json, std::string_view key, char opener) {
    const std::string needle = "  \"" + std::string(key) + "\": ";
    std::size_t pos = json.find(needle);
    if (pos == std::string::npos) {
        return std::nullopt;
    }
    pos += needle.size();
    while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t')) {
        ++pos;
    }
    if (pos < json.size() && json[pos] == opener) {
        return pos;
    }
    return std::nullopt;
}

std::vector<std::pair<std::string, std::string>> parse_canonical_string_map(
    const std::string &json,
    std::string_view key
) {
    std::vector<std::pair<std::string, std::string>> out;
    const auto start_opt = find_top_section(json, key, '{');
    if (!start_opt) {
        return out;
    }
    std::size_t pos = *start_opt + 1;
    while (pos < json.size()) {
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\n' || json[pos] == '\r' || json[pos] == '\t' || json[pos] == ',')) {
            ++pos;
        }
        if (pos >= json.size() || json[pos] == '}') {
            break;
        }
        if (json[pos] != '"') {
            break;
        }
        std::string k = extract_json_string(json, pos);
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == ':')) {
            ++pos;
        }
        if (pos < json.size() && json[pos] == '"') {
            std::string v = extract_json_string(json, pos);
            out.emplace_back(std::move(k), std::move(v));
        }
    }
    return out;
}

std::vector<std::string> parse_canonical_string_array(const std::string &json, std::string_view key) {
    std::vector<std::string> out;
    const auto start_opt = find_top_section(json, key, '[');
    if (!start_opt) {
        return out;
    }
    std::size_t pos = *start_opt + 1;
    while (pos < json.size()) {
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\n' || json[pos] == '\r' || json[pos] == '\t' || json[pos] == ',')) {
            ++pos;
        }
        if (pos >= json.size() || json[pos] == ']') {
            break;
        }
        if (json[pos] == '"') {
            out.push_back(extract_json_string(json, pos));
        } else {
            break;
        }
    }
    return out;
}

} // namespace

std::string VitekFcitx5Adapter::export_backup_json(std::int64_t exported_at_epoch) const {
    const char *accept_str = "tab";
    if (config_.suggestion_accept_mode == SuggestionAcceptMode::TabOrSpace) {
        accept_str = "tabOrSpace";
    } else if (config_.suggestion_accept_mode == SuggestionAcceptMode::AltSpace) {
        accept_str = "optionSpace";
    }
    std::string raw = "{\n";
    raw.append("  \"formatVersion\": 1,\n");
    raw.append("  \"exportedAt\": " + std::to_string(exported_at_epoch < 0 ? 0 : exported_at_epoch) + ",\n");
    raw.append("  \"settings\": {\n");
    raw.append("    \"toneStyle\": \"" + std::string(config_.tone_style == VITEK_TONE_TRADITIONAL ? "traditional" : "modern") + "\",\n");
    raw.append("    \"spellCheck\": \"" + std::string(config_.spell_check ? "1" : "0") + "\",\n");
    raw.append("    \"restoreInvalidWords\": \"" + std::string(config_.restore_invalid_words ? "1" : "0") + "\",\n");
    raw.append("    \"keepEnglishWords\": \"" + std::string(config_.keep_english_words ? "1" : "0") + "\",\n");
    raw.append("    \"quickStartConsonants\": \"" + std::string(config_.quick_start_consonants ? "1" : "0") + "\",\n");
    raw.append("    \"quickEndConsonants\": \"" + std::string(config_.quick_end_consonants ? "1" : "0") + "\",\n");
    raw.append("    \"smartTypoRecovery\": \"" + std::string(config_.smart_typo_recovery ? "1" : "0") + "\",\n");
    raw.append("    \"shortcutsInEnglishMode\": \"" + std::string(config_.shortcuts_in_english_mode ? "1" : "0") + "\",\n");
    raw.append("    \"doubleSpacePeriod\": \"" + std::string(config_.double_space_period ? "1" : "0") + "\",\n");
    raw.append("    \"autoNormalizeTeencode\": \"" + std::string(config_.auto_normalize_teencode ? "1" : "0") + "\",\n");
    raw.append("    \"suggestionAcceptKey\": \"" + std::string(accept_str) + "\",\n");
    raw.append("    \"vocabularyPacks\": \"" + json_escape_str(config_.vocabulary_packs_csv) + "\"\n");
    raw.append("  },\n");
    raw.append("  \"shortcuts\": {");
    for (std::size_t i = 0; i < shortcuts_.size(); ++i) {
        if (i > 0) {
            raw.append(",");
        }
        raw.append("\"" + json_escape_str(shortcuts_[i].first) + "\":\"" + json_escape_str(shortcuts_[i].second) + "\"");
    }
    raw.append("},\n  \"customEnglishWords\": [");
    for (std::size_t i = 0; i < custom_english_words_.size(); ++i) {
        if (i > 0) {
            raw.append(",");
        }
        raw.append("\"" + json_escape_str(custom_english_words_[i]) + "\"");
    }
    raw.append("],\n  \"pinnedClipboard\": []\n}\n");

    const std::int32_t needed = vitek_backup_validate_and_normalize(raw.c_str(), nullptr, 0);
    if (needed < 0) {
        return {};
    }
    std::string normalized(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_validate_and_normalize(raw.c_str(), normalized.data(), needed + 1);
    return normalized;
}

bool VitekFcitx5Adapter::import_and_merge_backup_json(
    const std::string &incoming_json,
    std::string *merged_out
) {
    const std::string local_json = export_backup_json(0);
    if (local_json.empty()) {
        return false;
    }
    const std::int32_t needed = vitek_backup_merge(local_json.c_str(), incoming_json.c_str(), nullptr, 0);
    if (needed < 0) {
        return false;
    }
    std::string merged(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_merge(local_json.c_str(), incoming_json.c_str(), merged.data(), needed + 1);

    AdapterConfig next_cfg = config_;
    for (const auto &[k, v] : parse_canonical_string_map(merged, "settings")) {
        const bool flag = (v == "1" || v == "true");
        if (k == "toneStyle") {
            next_cfg.tone_style = (v == "traditional") ? VITEK_TONE_TRADITIONAL : VITEK_TONE_MODERN;
        } else if (k == "spellCheck") {
            next_cfg.spell_check = flag;
        } else if (k == "restoreInvalidWords") {
            next_cfg.restore_invalid_words = flag;
        } else if (k == "keepEnglishWords") {
            next_cfg.keep_english_words = flag;
        } else if (k == "quickStartConsonants") {
            next_cfg.quick_start_consonants = flag;
        } else if (k == "quickEndConsonants") {
            next_cfg.quick_end_consonants = flag;
        } else if (k == "smartTypoRecovery") {
            next_cfg.smart_typo_recovery = flag;
        } else if (k == "shortcutsInEnglishMode") {
            next_cfg.shortcuts_in_english_mode = flag;
        } else if (k == "doubleSpacePeriod") {
            next_cfg.double_space_period = flag;
        } else if (k == "autoNormalizeTeencode") {
            next_cfg.auto_normalize_teencode = flag;
        } else if (k == "suggestionAcceptKey") {
            if (v == "tabOrSpace") {
                next_cfg.suggestion_accept_mode = SuggestionAcceptMode::TabOrSpace;
            } else if (v == "optionSpace") {
                next_cfg.suggestion_accept_mode = SuggestionAcceptMode::AltSpace;
            } else {
                next_cfg.suggestion_accept_mode = SuggestionAcceptMode::Tab;
            }
        } else if (k == "vocabularyPacks") {
            next_cfg.vocabulary_packs_csv = v;
        }
    }
    set_config(next_cfg);
    set_shortcuts(parse_canonical_string_map(merged, "shortcuts"));
    set_custom_english_words(parse_canonical_string_array(merged, "customEnglishWords"));
    if (merged_out != nullptr) {
        *merged_out = std::move(merged);
    }
    return true;
}

std::string VitekFcitx5Adapter::export_encrypted_backup_json(
    const std::string &passphrase,
    std::int64_t exported_at_epoch,
    std::uint32_t iterations
) const {
    if (passphrase.empty()) {
        return {};
    }
    const std::string plain = export_backup_json(exported_at_epoch);
    if (plain.empty()) {
        return {};
    }
    const std::int32_t needed = vitek_backup_encrypt(plain.c_str(), passphrase.c_str(), iterations, nullptr, 0);
    if (needed < 0) {
        return {};
    }
    std::string out(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_encrypt(plain.c_str(), passphrase.c_str(), iterations, out.data(), needed + 1);
    return out;
}

bool VitekFcitx5Adapter::import_and_merge_encrypted_backup_json(
    const std::string &envelope_json,
    const std::string &passphrase,
    std::string *merged_out
) {
    if (passphrase.empty() || envelope_json.empty()) {
        return false;
    }
    const std::int32_t needed = vitek_backup_decrypt(envelope_json.c_str(), passphrase.c_str(), nullptr, 0);
    if (needed < 0) {
        return false;
    }
    std::string plain(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_decrypt(envelope_json.c_str(), passphrase.c_str(), plain.data(), needed + 1);
    return import_and_merge_backup_json(plain, merged_out);
}

bool VitekFcitx5Adapter::sync_encrypted_folder(
    const std::string &sync_dir,
    const std::string &passphrase,
    std::int64_t exported_at_epoch,
    std::uint32_t iterations,
    std::string *merged_out
) {
    namespace fs = std::filesystem;
    if (sync_dir.empty() || passphrase.empty()) {
        return false;
    }
    std::error_code ec;
    const fs::path dir(sync_dir);
    fs::create_directories(dir, ec);
    if (ec) {
        return false;
    }
    const fs::path target = dir / "viTek-sync.viteksync";
    if (fs::exists(target, ec) && !ec) {
        std::ifstream ifs(target, std::ios::binary);
        if (!ifs.is_open()) {
            return false;
        }
        std::ostringstream oss;
        oss << ifs.rdbuf();
        if (!import_and_merge_encrypted_backup_json(oss.str(), passphrase, merged_out)) {
            return false;
        }
    } else if (merged_out != nullptr) {
        *merged_out = export_backup_json(exported_at_epoch);
    }

    const std::string envelope = export_encrypted_backup_json(passphrase, exported_at_epoch, iterations);
    if (envelope.empty()) {
        return false;
    }
    const fs::path tmp = dir / "viTek-sync.viteksync.tmp";
    {
        std::ofstream ofs(tmp, std::ios::binary | std::ios::trunc);
        if (!ofs.is_open()) {
            return false;
        }
        ofs.write(envelope.data(), static_cast<std::streamsize>(envelope.size()));
        ofs.flush();
        if (!ofs.good()) {
            return false;
        }
    }
    fs::rename(tmp, target, ec);
    if (ec) {
        fs::remove(tmp, ec);
        return false;
    }
    return true;
}

} // namespace vitek::fcitx5_host
