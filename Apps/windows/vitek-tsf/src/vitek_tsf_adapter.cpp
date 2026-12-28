#include "vitek_tsf_adapter.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace vitek::tsf_host {

namespace {

std::vector<std::string> default_excluded_exes() {
    return {
        "windowsterminal.exe",
        "cmd.exe",
        "powershell.exe",
        "pwsh.exe",
        "conemu64.exe",
        "conemu.exe",
        "alacritty.exe",
        "wezterm-gui.exe",
        "mintty.exe",
        "wsl.exe",
        "kitty.exe",
    };
}

bool is_utf8_cont(unsigned char b) {
    return (b & 0xC0u) == 0x80u;
}

bool ends_with(std::string_view text, std::string_view suffix) {
    return text.size() >= suffix.size() &&
           text.compare(text.size() - suffix.size(), suffix.size(), suffix) == 0;
}

bool is_break_char(unsigned char b) {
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
        if (!is_utf8_cont(static_cast<unsigned char>(text[idx]))) {
            ++count;
        }
    }
    return std::string(text.substr(idx));
}

std::uint32_t utf8_cp_count(std::string_view text) {
    std::uint32_t n = 0;
    for (unsigned char b : text) {
        if (!is_utf8_cont(b)) {
            ++n;
        }
    }
    return n;
}

} // namespace

// MARK: - UTF-8 <-> UTF-16 Helpers

std::u16string utf8_to_utf16(std::string_view utf8) {
    std::u16string out;
    out.reserve(utf8.size());
    std::size_t i = 0;
    while (i < utf8.size()) {
        const auto b0 = static_cast<unsigned char>(utf8[i]);
        std::uint32_t cp = 0xFFFDu;
        if (b0 < 0x80u) {
            cp = b0;
            i += 1;
        } else if ((b0 & 0xE0u) == 0xC0u && i + 1 < utf8.size()) {
            cp = ((b0 & 0x1Fu) << 6) | (static_cast<unsigned char>(utf8[i + 1]) & 0x3Fu);
            i += 2;
        } else if ((b0 & 0xF0u) == 0xE0u && i + 2 < utf8.size()) {
            cp = ((b0 & 0x0Fu) << 12) |
                 ((static_cast<unsigned char>(utf8[i + 1]) & 0x3Fu) << 6) |
                 (static_cast<unsigned char>(utf8[i + 2]) & 0x3Fu);
            i += 3;
        } else if ((b0 & 0xF8u) == 0xF0u && i + 3 < utf8.size()) {
            cp = ((b0 & 0x07u) << 18) |
                 ((static_cast<unsigned char>(utf8[i + 1]) & 0x3Fu) << 12) |
                 ((static_cast<unsigned char>(utf8[i + 2]) & 0x3Fu) << 6) |
                 (static_cast<unsigned char>(utf8[i + 3]) & 0x3Fu);
            i += 4;
        } else {
            i += 1;
        }

        if (cp <= 0xFFFFu) {
            out.push_back(static_cast<char16_t>(cp));
        } else if (cp <= 0x10FFFFu) {
            cp -= 0x10000u;
            out.push_back(static_cast<char16_t>(0xD800u + (cp >> 10)));
            out.push_back(static_cast<char16_t>(0xDC00u + (cp & 0x3FFu)));
        }
    }
    return out;
}

std::string utf16_to_utf8(std::u16string_view utf16) {
    std::string out;
    out.reserve(utf16.size());
    std::size_t i = 0;
    while (i < utf16.size()) {
        const std::uint32_t u0 = utf16[i++];
        std::uint32_t cp = u0;
        if (u0 >= 0xD800u && u0 <= 0xDBFFu && i < utf16.size()) {
            const std::uint32_t u1 = utf16[i];
            if (u1 >= 0xDC00u && u1 <= 0xDFFFu) {
                cp = 0x10000u + (((u0 - 0xD800u) << 10) | (u1 - 0xDC00u));
                ++i;
            }
        }
        out.append(encode_utf8_scalar(cp));
    }
    return out;
}

std::uint32_t utf16_code_unit_count(std::string_view utf8) {
    return static_cast<std::uint32_t>(utf8_to_utf16(utf8).size());
}

std::string exe_basename_lower(std::string_view path_or_name) {
    const std::size_t sep = path_or_name.find_last_of("\\/");
    const std::string_view base =
        (sep == std::string_view::npos) ? path_or_name : path_or_name.substr(sep + 1);
    std::string out(base);
    for (char &ch : out) {
        ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
    }
    return out;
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
        std::size_t cp_start = start - 1;
        while (cp_start > 0 && is_utf8_cont(static_cast<unsigned char>(before_caret[cp_start]))) {
            --cp_start;
        }
        const auto lead = static_cast<unsigned char>(before_caret[cp_start]);
        if (lead == 0xC2u && start - cp_start == 2 &&
            static_cast<unsigned char>(before_caret[cp_start + 1]) == 0xA0u) {
            break;
        }
        if (lead == 0xE2u) {
            break;
        }
        start = cp_start;
    }
    return std::string(before_caret.substr(start));
}

// MARK: - VitekTsfAdapter

TsfConfig TsfConfig::with_defaults() {
    TsfConfig cfg;
    cfg.excluded_exes = default_excluded_exes();
    return cfg;
}

VitekTsfAdapter::VitekTsfAdapter(TsfConfig config)
    : config_(std::move(config)) {
    for (const auto &exe : config_.excluded_exes) {
        const std::string base = exe_basename_lower(exe);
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

VitekOptions VitekTsfAdapter::make_core_options() const {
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

void VitekTsfAdapter::set_config(const TsfConfig &config) {
    config_ = config;
    excluded_set_.clear();
    for (const auto &exe : config_.excluded_exes) {
        const std::string base = exe_basename_lower(exe);
        if (!base.empty()) {
            excluded_set_.insert(base);
        }
    }
    const VitekOptions opts = make_core_options();
    vitek_session_set_options(handle_.get(), &opts);
    (void)vitek_session_set_vocabulary_packs(handle_.get(), config_.vocabulary_packs_csv.c_str());
}

void VitekTsfAdapter::set_shortcuts(const std::vector<std::pair<std::string, std::string>> &entries) {
    shortcuts_ = entries;
    if (entries.empty()) {
        (void)vitek_session_set_shortcuts(handle_.get(), nullptr, nullptr, 0);
        return;
    }
    std::vector<const char *> abbrs;
    std::vector<const char *> exps;
    abbrs.reserve(entries.size());
    exps.reserve(entries.size());
    for (const auto &[a, e] : entries) {
        abbrs.push_back(a.c_str());
        exps.push_back(e.c_str());
    }
    (void)vitek_session_set_shortcuts(
        handle_.get(),
        abbrs.data(),
        exps.data(),
        static_cast<std::int32_t>(entries.size())
    );
}

void VitekTsfAdapter::set_custom_english_words(const std::vector<std::string> &words) {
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

bool VitekTsfAdapter::is_excluded_exe(const WindowsFocusContext &focus) const {
    if (focus.exe_name.empty()) {
        return false;
    }
    return excluded_set_.contains(exe_basename_lower(focus.exe_name));
}

bool VitekTsfAdapter::effective_vietnamese(const WindowsFocusContext &focus) const {
    if (focus.is_password || focus.is_read_only || is_excluded_exe(focus)) {
        return false;
    }
    const std::string exe = exe_basename_lower(focus.exe_name);
    if (config_.remember_app_mode && !exe.empty()) {
        const auto it = per_app_modes_.find(exe);
        if (it != per_app_modes_.end()) {
            return it->second;
        }
    }
    return config_.vietnamese_enabled;
}

bool VitekTsfAdapter::is_vietnamese() const {
    return vitek_session_is_vietnamese(handle_.get());
}

bool VitekTsfAdapter::is_composing() const {
    return vitek_session_is_composing(handle_.get());
}

void VitekTsfAdapter::sync_core_mode(bool enabled, TsfEditPlan &plan) {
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
    apply_commands(cmds.data(), n, plan);
    plan.status_changed = true;
}

void VitekTsfAdapter::apply_focus_mode(const WindowsFocusContext &focus, TsfEditPlan &plan) {
    const std::string exe = exe_basename_lower(focus.exe_name);
    if (exe != last_exe_) {
        last_exe_ = exe;
        typed_context_utf8_.clear();
        last_was_space_ = false;
    }
    sync_core_mode(effective_vietnamese(focus), plan);
}

TsfEditPlan VitekTsfAdapter::toggle_vietnamese(const WindowsFocusContext &focus) {
    TsfEditPlan plan;
    if (focus.is_password || focus.is_read_only) {
        return plan;
    }
    const bool next = !effective_vietnamese(focus);
    const std::string exe = exe_basename_lower(focus.exe_name);
    if (config_.remember_app_mode && !exe.empty() && !is_excluded_exe(focus)) {
        per_app_modes_[exe] = next;
    } else if (!is_excluded_exe(focus)) {
        config_.vietnamese_enabled = next;
    }
    sync_core_mode(next, plan);
    plan.status_changed = true;
    clear_candidates(plan);
    plan.eat_key = true;
    return plan;
}

void VitekTsfAdapter::apply_commands(const VitekCommand *cmds, std::int32_t count, TsfEditPlan &plan) {
    const std::int32_t safe = std::min<std::int32_t>(count, 8);
    auto append_minimal_diff = [&](const std::u16string &target_u16) {
        std::size_t common = 0;
        const std::size_t max_common = std::min(displayed_utf16_.size(), target_u16.size());
        while (common < max_common && displayed_utf16_[common] == target_u16[common]) {
            ++common;
        }
        if (common < displayed_utf16_.size()) {
            plan.delete_before_caret_utf16 += static_cast<std::uint32_t>(displayed_utf16_.size() - common);
        }
        if (common < target_u16.size()) {
            plan.commit_utf16.append(target_u16.substr(common));
        }
    };
    for (std::int32_t i = 0; i < safe; ++i) {
        const VitekCommand &cmd = cmds[i];
        if (cmd.kind == VITEK_CMD_MARK) {
            composition_utf8_.assign(cmd.text_utf8 != nullptr ? cmd.text_utf8 : "", cmd.text_len);
            if (!config_.use_composition_underline) {
                const std::u16string target_u16 = utf8_to_utf16(composition_utf8_);
                append_minimal_diff(target_u16);
                displayed_utf16_ = target_u16;
            } else if (composition_utf8_.empty()) {
                plan.end_composition = true;
            } else {
                plan.update_composition_utf16 = utf8_to_utf16(composition_utf8_);
            }
        } else if (cmd.kind == VITEK_CMD_INSERT) {
            const std::string_view text(cmd.text_utf8 != nullptr ? cmd.text_utf8 : "", cmd.text_len);
            if (!config_.use_composition_underline) {
                if (!displayed_utf16_.empty() || !text.empty()) {
                    append_minimal_diff(utf8_to_utf16(text));
                }
                displayed_utf16_.clear();
                composition_utf8_.clear();
                if (!text.empty()) {
                    append_context(text);
                }
            } else {
                if (!composition_utf8_.empty()) {
                    composition_utf8_.clear();
                    plan.end_composition = true;
                }
                if (!text.empty()) {
                    plan.commit_utf16.append(utf8_to_utf16(text));
                    append_context(text);
                }
            }
        } else if (cmd.kind == VITEK_CMD_MOVE_CARET_LEFT) {
            plan.move_caret_left_utf16 += cmd.back_utf16;
        }
    }
}

bool VitekTsfAdapter::composing_with_marks() const {
    return std::any_of(composition_utf8_.begin(), composition_utf8_.end(), [](char ch) {
        return static_cast<unsigned char>(ch) >= 0x80u;
    });
}

bool VitekTsfAdapter::can_accept_with_space() const {
    if (config_.suggestion_accept_mode != SuggestionAcceptMode::TabOrSpace || candidates_.empty()) {
        return false;
    }
    const std::size_t idx = std::min(selected_candidate_, candidates_.size() - 1);
    const TsfCandidate &c = candidates_[idx];
    if (c.source == VITEK_CANDIDATE_IDENTIFIER || c.source == VITEK_CANDIDATE_KEYWORD) {
        return false;
    }
    if (did_cycle_selection_) {
        return true;
    }
    if (c.replacement_utf16_len >= 0 && !ends_with(c.expected_suffix_utf8, " ")) {
        return true;
    }
    return is_composing();
}

std::string VitekTsfAdapter::compute_primary_badge() const {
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

void VitekTsfAdapter::clear_candidates(TsfEditPlan &plan) {
    if (!candidates_.empty()) {
        candidates_.clear();
        selected_candidate_ = 0;
        did_cycle_selection_ = false;
        plan.update_candidates = true;
        plan.candidates.clear();
        plan.selected_candidate = 0;
        plan.primary_key_badge.clear();
    }
}

bool VitekTsfAdapter::evaluate_candidate_shortcut(
    const TsfKeyInput &key,
    const TsfSurroundingSnapshot &surrounding,
    TsfEditPlan &plan
) {
    if (candidates_.empty()) {
        return false;
    }
    const std::size_t count = candidates_.size();
    const std::size_t active = std::min(selected_candidate_, count - 1);
    const bool no_mods = !key.shift && !key.ctrl && !key.alt && !key.win;
    const bool only_alt = key.alt && !key.ctrl && !key.shift && !key.win;
    const bool only_ctrl = key.ctrl && !key.alt && !key.shift && !key.win;

    if (only_alt && key.special == TsfSpecialKey::Digit && key.digit_value >= 1 && key.digit_value <= 5) {
        const auto idx = static_cast<std::size_t>(key.digit_value - 1);
        if (idx < count) {
            plan = accept_candidate(idx, surrounding);
            return true;
        }
        return false;
    }
    if (only_alt && key.special == TsfSpecialKey::Space) {
        plan = accept_candidate(active, surrounding);
        return true;
    }
    if ((only_alt && key.special == TsfSpecialKey::Tab) ||
        (only_ctrl && (key.unicode_scalar == 'n' || key.unicode_scalar == 'N'))) {
        selected_candidate_ = (active + 1) % count;
        did_cycle_selection_ = true;
        plan.eat_key = true;
        plan.update_candidates = true;
        plan.candidates = candidates_;
        plan.selected_candidate = selected_candidate_;
        plan.primary_key_badge = compute_primary_badge();
        return true;
    }
    if ((key.alt && key.shift && !key.ctrl && !key.win && key.special == TsfSpecialKey::Tab) ||
        (only_ctrl && (key.unicode_scalar == 'p' || key.unicode_scalar == 'P'))) {
        selected_candidate_ = (active + count - 1) % count;
        did_cycle_selection_ = true;
        plan.eat_key = true;
        plan.update_candidates = true;
        plan.candidates = candidates_;
        plan.selected_candidate = selected_candidate_;
        plan.primary_key_badge = compute_primary_badge();
        return true;
    }
    if (key.shift && !key.ctrl && !key.alt && !key.win && key.special == TsfSpecialKey::Tab) {
        return false;
    }
    if (no_mods && key.special == TsfSpecialKey::Tab &&
        (config_.suggestion_accept_mode == SuggestionAcceptMode::Tab ||
         config_.suggestion_accept_mode == SuggestionAcceptMode::TabOrSpace)) {
        plan = accept_candidate(active, surrounding);
        return true;
    }
    if (no_mods && key.special == TsfSpecialKey::Space && can_accept_with_space()) {
        plan = accept_candidate(active, surrounding);
        return true;
    }
    if (no_mods && key.special == TsfSpecialKey::Return && did_cycle_selection_) {
        plan = accept_candidate(active, surrounding);
        return true;
    }
    if (no_mods && key.special == TsfSpecialKey::Escape) {
        const bool keep_for_restore = composing_with_marks();
        clear_candidates(plan);
        if (!keep_for_restore) {
            plan.eat_key = true;
            return true;
        }
        return false;
    }
    return false;
}

bool VitekTsfAdapter::is_mark_key(std::uint32_t scalar) const {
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

TsfEditPlan VitekTsfAdapter::handle_key(
    const TsfKeyInput &key,
    const WindowsFocusContext &focus,
    const TsfSurroundingSnapshot &surrounding
) {
    TsfEditPlan plan;
    if (focus.is_password || focus.is_read_only) {
        vitek_session_discard(handle_.get());
        composition_utf8_.clear();
        displayed_utf16_.clear();
        typed_context_utf8_.clear();
        last_was_space_ = false;
        clear_candidates(plan);
        sync_core_mode(false, plan);
        plan.eat_key = false;
        return plan;
    }

    if (!config_.use_composition_underline && !displayed_utf16_.empty() && surrounding.valid) {
        const bool mismatch = surrounding.has_selection ||
            surrounding.before_caret_utf16.size() < displayed_utf16_.size() ||
            surrounding.before_caret_utf16.compare(
                surrounding.before_caret_utf16.size() - displayed_utf16_.size(),
                displayed_utf16_.size(),
                displayed_utf16_
            ) != 0;
        if (mismatch) {
            vitek_session_discard(handle_.get());
            composition_utf8_.clear();
            displayed_utf16_.clear();
            clear_candidates(plan);
        }
    }

    apply_focus_mode(focus, plan);

    if (evaluate_candidate_shortcut(key, surrounding, plan)) {
        return plan;
    }

    const bool has_cmd_mod = key.ctrl || key.alt || key.win;
    const bool no_mods = !key.shift && !has_cmd_mod;

    if (no_mods && key.special == TsfSpecialKey::Escape && is_composing()) {
        std::array<VitekCommand, 8> cmds{};
        const std::int32_t n = vitek_session_restore_raw_keys(
            handle_.get(),
            cmds.data(),
            static_cast<std::int32_t>(cmds.size())
        );
        if (n > 0) {
            apply_commands(cmds.data(), n, plan);
            composition_utf8_.clear();
            displayed_utf16_.clear();
            if (config_.use_composition_underline) {
                plan.end_composition = true;
            }
            clear_candidates(plan);
            plan.eat_key = true;
            last_was_space_ = false;
            return plan;
        }
    }

    if (has_cmd_mod || key.special == TsfSpecialKey::Navigation ||
        key.special == TsfSpecialKey::Return || key.special == TsfSpecialKey::Tab ||
        key.special == TsfSpecialKey::Escape) {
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
        apply_commands(cmds.data(), n, plan);
        clear_candidates(plan);
        if (key.special == TsfSpecialKey::Navigation || has_cmd_mod) {
            typed_context_utf8_.clear();
        } else if (key.special == TsfSpecialKey::Return) {
            append_context("\n");
        }
        last_was_space_ = false;
        plan.eat_key = false;
        return plan;
    }

    if (key.special == TsfSpecialKey::Backspace) {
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
        apply_commands(cmds.data(), n, plan);
        if (pass) {
            pop_context_codepoint();
        }
        last_was_space_ = false;
        plan.eat_key = !pass;
        refresh_candidates(surrounding, plan);
        return plan;
    }

    const std::uint32_t scalar = (key.special == TsfSpecialKey::Space) ? ' ' : key.unicode_scalar;
    if (scalar == 0) {
        plan.eat_key = false;
        return plan;
    }

    const bool has_clean_readback =
        focus.supports_readback && surrounding.valid && !surrounding.has_selection;

    if (is_vietnamese() && !is_composing() && has_clean_readback && config_.smart_punctuation) {
        const std::string before_utf8 = utf16_to_utf8(surrounding.before_caret_utf16);
        if (config_.double_space_period && key.special == TsfSpecialKey::Space &&
            last_was_space_ && ends_with(before_utf8, " ") && before_utf8.size() >= 2) {
            const std::string_view clause_sv(before_utf8.data(), before_utf8.size() - 1);
            if (!is_break_char(static_cast<unsigned char>(clause_sv.back()))) {
                const std::string clause(clause_sv);
                std::array<char, 16> punct_buf{};
                const std::int32_t len = vitek_smart_double_space_punctuation(
                    clause.c_str(),
                    punct_buf.data(),
                    static_cast<std::int32_t>(punct_buf.size())
                );
                if (len > 0) {
                    const std::string_view punct(punct_buf.data(), static_cast<std::size_t>(len));
                    plan.delete_before_caret_utf16 = 1;
                    plan.commit_utf16 = utf8_to_utf16(punct);
                    pop_context_codepoint();
                    append_context(punct);
                    last_was_space_ = false;
                    clear_candidates(plan);
                    plan.eat_key = true;
                    return plan;
                }
            }
        }

        if (scalar < 0x80u && (scalar == ',' || scalar == '.' || scalar == '!' ||
                               scalar == '?' || scalar == ';' || scalar == ':')) {
            if (vitek_smart_should_snap_left(scalar, before_utf8.c_str())) {
                std::string ins = encode_utf8_scalar(scalar);
                ins.push_back(' ');
                plan.delete_before_caret_utf16 = 1;
                plan.commit_utf16 = utf8_to_utf16(ins);
                pop_context_codepoint();
                append_context(ins);
                last_was_space_ = true;
                clear_candidates(plan);
                plan.eat_key = true;
                return plan;
            }
        }
    }

    if (config_.edit_previous_word && is_vietnamese() && !is_composing() &&
        has_clean_readback && is_mark_key(scalar)) {
        const std::string before_utf8 = utf16_to_utf8(surrounding.before_caret_utf16);
        const std::string word = extract_trailing_word_utf8(before_utf8);
        if (!word.empty() && vitek_session_resume(handle_.get(), word.c_str())) {
            composition_utf8_ = word;
            const std::u16string word_u16 = utf8_to_utf16(word);
            if (!config_.use_composition_underline) {
                displayed_utf16_ = word_u16;
            }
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
            TsfEditPlan resumed;
            apply_commands(cmds.data(), n, resumed);
            const bool changed = !pass && !composition_utf8_.empty() && composition_utf8_ != word;
            if (changed) {
                if (config_.use_composition_underline) {
                    resumed.delete_before_caret_utf16 = static_cast<std::uint32_t>(word_u16.size());
                }
                resumed.eat_key = true;
                last_was_space_ = false;
                const std::uint32_t del_cp = utf8_cp_count(word);
                for (std::uint32_t i = 0; i < del_cp; ++i) {
                    pop_context_codepoint();
                }
                refresh_candidates(surrounding, resumed);
                return resumed;
            }
            vitek_session_discard(handle_.get());
            composition_utf8_.clear();
            displayed_utf16_.clear();
        }
    }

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
    apply_commands(cmds.data(), n, plan);
    plan.eat_key = !pass;
    if (pass) {
        append_context(encode_utf8_scalar(scalar));
        last_was_space_ = (scalar == ' ');
    } else {
        last_was_space_ = false;
    }
    refresh_candidates(surrounding, plan);
    return plan;
}

std::string VitekTsfAdapter::build_context_utf8(const TsfSurroundingSnapshot &surrounding) const {
    if (surrounding.valid && !surrounding.has_selection) {
        const std::string utf8 = utf16_to_utf8(surrounding.before_caret_utf16);
        return utf8_suffix_by_codepoints(utf8, kMaxContextCodepoints);
    }
    return typed_context_utf8_;
}

void VitekTsfAdapter::refresh_candidates(const TsfSurroundingSnapshot &surrounding, TsfEditPlan &plan) {
    if (!config_.show_suggestions || !is_vietnamese()) {
        clear_candidates(plan);
        return;
    }
    std::string ctx = build_context_utf8(surrounding);
    if (!composition_utf8_.empty()) {
        ctx.append(composition_utf8_);
    }
    if (ctx.empty()) {
        clear_candidates(plan);
        return;
    }

    std::array<VitekCandidate, 5> raw{};
    const std::int32_t n = vitek_session_suggest_ex(
        handle_.get(),
        ctx.c_str(),
        composition_utf8_.c_str(),
        static_cast<std::int32_t>(raw.size()),
        true,
        raw.data(),
        static_cast<std::int32_t>(raw.size())
    );
    if (n <= 0) {
        clear_candidates(plan);
        return;
    }
    candidates_.clear();
    candidates_.reserve(static_cast<std::size_t>(n));
    for (std::int32_t i = 0; i < n && i < static_cast<std::int32_t>(raw.size()); ++i) {
        TsfCandidate c;
        c.text_utf8.assign(raw[i].text_utf8 != nullptr ? raw[i].text_utf8 : "", raw[i].text_len);
        c.text_utf16 = utf8_to_utf16(c.text_utf8);
        if (raw[i].expected_suffix_utf8 != nullptr && raw[i].expected_suffix_len > 0) {
            c.expected_suffix_utf8.assign(raw[i].expected_suffix_utf8, raw[i].expected_suffix_len);
        }
        c.source = raw[i].source;
        c.score = raw[i].score;
        c.replacement_utf16_len = raw[i].replacement_utf16_len;
        c.appends_space = (raw[i].appends_space != 0);
        candidates_.push_back(std::move(c));
    }
    selected_candidate_ = 0;
    did_cycle_selection_ = false;
    plan.update_candidates = true;
    plan.candidates = candidates_;
    plan.selected_candidate = 0;
    plan.primary_key_badge = compute_primary_badge();
}

TsfEditPlan VitekTsfAdapter::accept_candidate(
    std::size_t index,
    const TsfSurroundingSnapshot &surrounding
) {
    TsfEditPlan plan;
    if (index >= candidates_.size()) {
        return plan;
    }
    const TsfCandidate cand = candidates_[index];
    std::string insertion_utf8 = cand.text_utf8;
    if (cand.appends_space) {
        insertion_utf8.push_back(' ');
    }

    if (!cand.expected_suffix_utf8.empty() && cand.replacement_utf16_len >= 0) {
        const std::string before = build_context_utf8(surrounding);
        const std::string combined = composition_utf8_.empty() ? before : (before + composition_utf8_);
        if (!ends_with(combined, cand.expected_suffix_utf8)) {
            clear_candidates(plan);
            return plan;
        }
        const std::uint32_t suf_u16 = utf16_code_unit_count(cand.expected_suffix_utf8);
        if (!config_.use_composition_underline) {
            plan.delete_before_caret_utf16 = suf_u16;
            displayed_utf16_.clear();
            composition_utf8_.clear();
            vitek_session_discard(handle_.get());
        } else if (!composition_utf8_.empty()) {
            const std::uint32_t comp_u16 = utf16_code_unit_count(composition_utf8_);
            if (suf_u16 > comp_u16) {
                plan.delete_before_caret_utf16 = suf_u16 - comp_u16;
            }
            vitek_session_discard(handle_.get());
            composition_utf8_.clear();
            plan.end_composition = true;
        } else {
            plan.delete_before_caret_utf16 = suf_u16;
        }
        plan.commit_utf16 = utf8_to_utf16(insertion_utf8);
        const std::uint32_t del_cp = utf8_cp_count(cand.expected_suffix_utf8);
        for (std::uint32_t i = 0; i < del_cp; ++i) {
            pop_context_codepoint();
        }
        append_context(insertion_utf8);
        last_was_space_ = cand.appends_space;
        clear_candidates(plan);
        plan.eat_key = true;
        return plan;
    }

    vitek_session_discard(handle_.get());
    if (!config_.use_composition_underline) {
        if (!displayed_utf16_.empty()) {
            plan.delete_before_caret_utf16 = static_cast<std::uint32_t>(displayed_utf16_.size());
            displayed_utf16_.clear();
        }
        composition_utf8_.clear();
    } else if (!composition_utf8_.empty()) {
        composition_utf8_.clear();
        plan.end_composition = true;
    }
    plan.commit_utf16 = utf8_to_utf16(insertion_utf8);
    append_context(insertion_utf8);
    last_was_space_ = cand.appends_space;
    clear_candidates(plan);
    plan.eat_key = true;
    return plan;
}

TsfEditPlan VitekTsfAdapter::flush() {
    TsfEditPlan plan;
    std::array<VitekCommand, 8> cmds{};
    const std::int32_t n = vitek_session_flush(
        handle_.get(),
        cmds.data(),
        static_cast<std::int32_t>(cmds.size())
    );
    apply_commands(cmds.data(), n, plan);
    if (config_.use_composition_underline && !composition_utf8_.empty()) {
        plan.end_composition = true;
    }
    composition_utf8_.clear();
    displayed_utf16_.clear();
    clear_candidates(plan);
    last_was_space_ = false;
    return plan;
}

void VitekTsfAdapter::on_composition_terminated() {
    vitek_session_discard(handle_.get());
    composition_utf8_.clear();
    displayed_utf16_.clear();
    candidates_.clear();
    selected_candidate_ = 0;
    did_cycle_selection_ = false;
    last_was_space_ = false;
}

void VitekTsfAdapter::reset() {
    on_composition_terminated();
    typed_context_utf8_.clear();
}

void VitekTsfAdapter::append_context(std::string_view utf8) {
    typed_context_utf8_.append(utf8);
    if (utf8_cp_count(typed_context_utf8_) > kMaxContextCodepoints) {
        typed_context_utf8_ = utf8_suffix_by_codepoints(typed_context_utf8_, kMaxContextCodepoints);
    }
}

void VitekTsfAdapter::pop_context_codepoint() {
    while (!typed_context_utf8_.empty()) {
        const auto b = static_cast<unsigned char>(typed_context_utf8_.back());
        typed_context_utf8_.pop_back();
        if (!is_utf8_cont(b)) {
            break;
        }
    }
}

namespace {

std::string tsf_json_escape(std::string_view input) {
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

std::string tsf_read_json_str(const std::string &json, std::size_t &pos) {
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

std::optional<std::size_t> tsf_find_section(const std::string &json, std::string_view key, char opener) {
    const std::string needle = "  \"" + std::string(key) + "\": ";
    std::size_t pos = json.find(needle);
    if (pos == std::string::npos) {
        return std::nullopt;
    }
    pos += needle.size();
    while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t')) {
        ++pos;
    }
    return (pos < json.size() && json[pos] == opener) ? std::optional<std::size_t>(pos) : std::nullopt;
}

std::vector<std::pair<std::string, std::string>> tsf_parse_map(const std::string &json, std::string_view key) {
    std::vector<std::pair<std::string, std::string>> out;
    const auto start = tsf_find_section(json, key, '{');
    if (!start) {
        return out;
    }
    std::size_t pos = *start + 1;
    while (pos < json.size()) {
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\n' || json[pos] == '\r' || json[pos] == '\t' || json[pos] == ',')) {
            ++pos;
        }
        if (pos >= json.size() || json[pos] == '}' || json[pos] != '"') {
            break;
        }
        std::string k = tsf_read_json_str(json, pos);
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == ':')) {
            ++pos;
        }
        if (pos < json.size() && json[pos] == '"') {
            std::string v = tsf_read_json_str(json, pos);
            out.emplace_back(std::move(k), std::move(v));
        }
    }
    return out;
}

std::vector<std::string> tsf_parse_array(const std::string &json, std::string_view key) {
    std::vector<std::string> out;
    const auto start = tsf_find_section(json, key, '[');
    if (!start) {
        return out;
    }
    std::size_t pos = *start + 1;
    while (pos < json.size()) {
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\n' || json[pos] == '\r' || json[pos] == '\t' || json[pos] == ',')) {
            ++pos;
        }
        if (pos >= json.size() || json[pos] == ']' || json[pos] != '"') {
            break;
        }
        out.push_back(tsf_read_json_str(json, pos));
    }
    return out;
}

} // namespace

std::string VitekTsfAdapter::export_backup_json(std::int64_t exported_at_epoch) const {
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
    raw.append("    \"vocabularyPacks\": \"" + tsf_json_escape(config_.vocabulary_packs_csv) + "\"\n");
    raw.append("  },\n  \"shortcuts\": {");
    for (std::size_t i = 0; i < shortcuts_.size(); ++i) {
        if (i > 0) {
            raw.append(",");
        }
        raw.append("\"" + tsf_json_escape(shortcuts_[i].first) + "\":\"" + tsf_json_escape(shortcuts_[i].second) + "\"");
    }
    raw.append("},\n  \"customEnglishWords\": [");
    for (std::size_t i = 0; i < custom_english_words_.size(); ++i) {
        if (i > 0) {
            raw.append(",");
        }
        raw.append("\"" + tsf_json_escape(custom_english_words_[i]) + "\"");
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

bool VitekTsfAdapter::import_and_merge_backup_json(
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

    TsfConfig next_cfg = config_;
    for (const auto &[k, v] : tsf_parse_map(merged, "settings")) {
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
    set_shortcuts(tsf_parse_map(merged, "shortcuts"));
    set_custom_english_words(tsf_parse_array(merged, "customEnglishWords"));
    if (merged_out != nullptr) {
        *merged_out = std::move(merged);
    }
    return true;
}

std::string VitekTsfAdapter::export_encrypted_backup_json(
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

bool VitekTsfAdapter::import_and_merge_encrypted_backup_json(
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

bool VitekTsfAdapter::sync_encrypted_folder(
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

} // namespace vitek::tsf_host
