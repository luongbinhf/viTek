#include "vitek_ibus_adapter.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace vitek::ibus_host {

namespace {

std::vector<std::string> default_excluded_apps() {
    return {
        "gnome-terminal", "gnome-terminal-server", "kgx", "ptyxis",
        "kitty", "alacritty", "foot", "ghostty", "wezterm", "wezterm-gui",
        "konsole", "xterm", "urxvt", "st", "tilix", "terminator",
        "rio", "warp-terminal",
    };
}

bool is_utf8_cont(unsigned char b) {
    return (b & 0xC0u) == 0x80u;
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
    std::size_t pos = text.size();
    while (pos > 0) {
        --pos;
        if (!is_utf8_cont(static_cast<unsigned char>(text[pos]))) {
            ++count;
            if (count == max_cp) {
                return std::string(text.substr(pos));
            }
        }
    }
    return std::string(text);
}

bool ends_with(std::string_view text, std::string_view suffix) {
    return text.size() >= suffix.size() &&
           text.compare(text.size() - suffix.size(), suffix.size(), suffix) == 0;
}

std::string_view trim_sv(std::string_view sv) {
    while (!sv.empty() && std::isspace(static_cast<unsigned char>(sv.front()))) {
        sv.remove_prefix(1);
    }
    while (!sv.empty() && std::isspace(static_cast<unsigned char>(sv.back()))) {
        sv.remove_suffix(1);
    }
    return sv;
}

bool is_break_char(unsigned char ch) {
    switch (ch) {
    case ' ': case '\t': case '\n': case '\r':
    case '.': case ',': case '!': case '?': case ';': case ':':
    case '(': case ')': case '[': case ']': case '{': case '}':
    case '"': case '\'': case '/': case '\\': case '-':
        return true;
    default:
        return false;
    }
}

bool parse_bool_str(std::string_view v, bool fallback) {
    const std::string lower = lowercase_ascii(trim_sv(v));
    if (lower == "1" || lower == "true" || lower == "yes" || lower == "on") {
        return true;
    }
    if (lower == "0" || lower == "false" || lower == "no" || lower == "off") {
        return false;
    }
    return fallback;
}

std::string json_escape(std::string_view input) {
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

std::string read_json_str(const std::string &json, std::size_t &pos) {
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

std::optional<std::size_t> find_section(const std::string &json, std::string_view key, char opener) {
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

std::vector<std::pair<std::string, std::string>> parse_map(const std::string &json, std::string_view key) {
    std::vector<std::pair<std::string, std::string>> out;
    const auto start = find_section(json, key, '{');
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
        std::string k = read_json_str(json, pos);
        while (pos < json.size() && (json[pos] == ' ' || json[pos] == ':')) {
            ++pos;
        }
        if (pos < json.size() && json[pos] == '"') {
            std::string v = read_json_str(json, pos);
            out.emplace_back(std::move(k), std::move(v));
        }
    }
    return out;
}

std::vector<std::string> parse_array(const std::string &json, std::string_view key) {
    std::vector<std::string> out;
    const auto start = find_section(json, key, '[');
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
        out.push_back(read_json_str(json, pos));
    }
    return out;
}

std::uint32_t common_prefix_cp(std::string_view a, std::string_view b, std::size_t &byte_prefix) {
    std::size_t i = 0;
    const std::size_t lim = std::min(a.size(), b.size());
    while (i < lim && a[i] == b[i]) {
        ++i;
    }
    while (i > 0 && i < a.size() && is_utf8_cont(static_cast<unsigned char>(a[i]))) {
        --i;
    }
    while (i > 0 && i < b.size() && is_utf8_cont(static_cast<unsigned char>(b[i]))) {
        --i;
    }
    byte_prefix = i;
    return utf8_codepoint_count(a.substr(0, i));
}

} // namespace

IbusConfig IbusConfig::with_defaults() {
    IbusConfig cfg;
    cfg.excluded_apps = default_excluded_apps();
    return cfg;
}

std::uint32_t utf8_codepoint_count(std::string_view text) {
    std::uint32_t count = 0;
    for (unsigned char b : text) {
        if (!is_utf8_cont(b)) {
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
        if (!is_utf8_cont(static_cast<unsigned char>(text[i]))) {
            if (seen == count) {
                return text.substr(0, i);
            }
            ++seen;
        }
    }
    return text;
}

std::string extract_trailing_word_utf8(std::string_view before_caret) {
    std::size_t start = before_caret.size();
    while (start > 0) {
        const auto ch = static_cast<unsigned char>(before_caret[start - 1]);
        if (ch < 0x80u && is_break_char(ch)) {
            break;
        }
        --start;
    }
    return std::string(before_caret.substr(start));
}

std::string lowercase_ascii(std::string_view text) {
    std::string out(text);
    for (char &c : out) {
        if (c >= 'A' && c <= 'Z') {
            c = static_cast<char>(c - 'A' + 'a');
        }
    }
    return out;
}

std::string program_basename(std::string_view path_or_name) {
    const std::size_t slash = path_or_name.find_last_of('/');
    const std::string_view base = (slash == std::string_view::npos)
        ? path_or_name
        : path_or_name.substr(slash + 1);
    return lowercase_ascii(base);
}

IbusConfig parse_ibus_config_ini(std::string_view content, IbusConfig cfg) {
    std::size_t pos = 0;
    while (pos < content.size()) {
        std::size_t nl = content.find('\n', pos);
        if (nl == std::string_view::npos) {
            nl = content.size();
        }
        std::string_view line = trim_sv(content.substr(pos, nl - pos));
        pos = nl + 1;
        if (line.empty() || line.front() == '#' || line.front() == ';' || line.front() == '[') {
            continue;
        }
        const std::size_t eq = line.find('=');
        if (eq == std::string_view::npos) {
            continue;
        }
        const std::string key = lowercase_ascii(trim_sv(line.substr(0, eq)));
        const std::string_view val = trim_sv(line.substr(eq + 1));
        const std::string vlow = lowercase_ascii(val);
        if (key == "inputmethod") {
            cfg.input_method = (vlow == "vni") ? VITEK_INPUT_VNI : VITEK_INPUT_TELEX;
        } else if (key == "autodetectmethod") {
            cfg.automatically_detects_method = parse_bool_str(val, cfg.automatically_detects_method);
        } else if (key == "tonestyle") {
            cfg.tone_style = (vlow == "traditional") ? VITEK_TONE_TRADITIONAL : VITEK_TONE_MODERN;
        } else if (key == "spellcheck") {
            cfg.spell_check = parse_bool_str(val, cfg.spell_check);
        } else if (key == "restoreinvalidwords") {
            cfg.restore_invalid_words = parse_bool_str(val, cfg.restore_invalid_words);
        } else if (key == "quicktelexw") {
            cfg.quick_telex_w = parse_bool_str(val, cfg.quick_telex_w);
        } else if (key == "smarttyporecovery") {
            cfg.smart_typo_recovery = parse_bool_str(val, cfg.smart_typo_recovery);
        } else if (key == "keepenglishwords") {
            cfg.keep_english_words = parse_bool_str(val, cfg.keep_english_words);
        } else if (key == "autonormalizeteencode") {
            cfg.auto_normalize_teencode = parse_bool_str(val, cfg.auto_normalize_teencode);
        } else if (key == "shortcutsinenglishmode") {
            cfg.shortcuts_in_english_mode = parse_bool_str(val, cfg.shortcuts_in_english_mode);
        } else if (key == "showsuggestions") {
            cfg.show_suggestions = parse_bool_str(val, cfg.show_suggestions);
        } else if (key == "suggestionacceptkey") {
            if (vlow == "taborspace") {
                cfg.suggestion_accept_mode = SuggestionAcceptMode::TabOrSpace;
            } else if (vlow == "altspace" || vlow == "optionspace") {
                cfg.suggestion_accept_mode = SuggestionAcceptMode::AltSpace;
            } else {
                cfg.suggestion_accept_mode = SuggestionAcceptMode::Tab;
            }
        } else if (key == "editpreviousword") {
            cfg.edit_previous_word = parse_bool_str(val, cfg.edit_previous_word);
        } else if (key == "smartpunctuation") {
            cfg.smart_punctuation = parse_bool_str(val, cfg.smart_punctuation);
        } else if (key == "doublespaceperiod") {
            cfg.double_space_period = parse_bool_str(val, cfg.double_space_period);
        } else if (key == "rememberappmode") {
            cfg.remember_app_mode = parse_bool_str(val, cfg.remember_app_mode);
        } else if (key == "usepreeditunderline") {
            cfg.use_preedit_underline = parse_bool_str(val, cfg.use_preedit_underline);
        } else if (key == "vocabularypacks") {
            cfg.vocabulary_packs_csv = std::string(val);
        }
    }
    return cfg;
}

std::vector<std::pair<std::string, std::string>> parse_shortcut_file(std::string_view content) {
    std::vector<std::pair<std::string, std::string>> out;
    std::size_t pos = 0;
    while (pos < content.size()) {
        std::size_t nl = content.find('\n', pos);
        if (nl == std::string_view::npos) {
            nl = content.size();
        }
        std::string_view line = trim_sv(content.substr(pos, nl - pos));
        pos = nl + 1;
        if (line.empty() || line.front() == '#') {
            continue;
        }
        std::size_t sep = line.find('\t');
        if (sep == std::string_view::npos) {
            sep = line.find(':');
        }
        if (sep == std::string_view::npos) {
            sep = line.find(',');
        }
        if (sep == std::string_view::npos) {
            continue;
        }
        const std::string_view abbr = trim_sv(line.substr(0, sep));
        const std::string_view exp = trim_sv(line.substr(sep + 1));
        if (!abbr.empty() && abbr.find(' ') == std::string_view::npos && !exp.empty()) {
            out.emplace_back(std::string(abbr), std::string(exp));
        }
    }
    return out;
}

std::vector<std::string> parse_word_list_file(std::string_view content) {
    std::vector<std::string> out;
    std::size_t pos = 0;
    while (pos < content.size()) {
        std::size_t nl = content.find('\n', pos);
        if (nl == std::string_view::npos) {
            nl = content.size();
        }
        std::string_view line = trim_sv(content.substr(pos, nl - pos));
        pos = nl + 1;
        if (!line.empty() && line.front() != '#') {
            out.emplace_back(line);
        }
    }
    return out;
}

VitekIbusAdapter::VitekIbusAdapter(IbusConfig config)
    : config_(std::move(config)) {
    const VitekOptions opts = make_core_options();
    handle_.reset(vitek_session_create(&opts));
    vitek_session_set_vocabulary_packs(handle_.get(), config_.vocabulary_packs_csv.c_str());
    for (const auto &app : config_.excluded_apps) {
        excluded_set_.insert(program_basename(app));
    }
    std::array<VitekCommand, 8> cmds{};
    vitek_session_set_vietnamese(handle_.get(), config_.vietnamese_enabled, cmds.data(), 8);
}

VitekOptions VitekIbusAdapter::make_core_options() const {
    VitekOptions opts = vitek_options_default();
    opts.input_method = config_.input_method;
    opts.tone_style = config_.tone_style;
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

void VitekIbusAdapter::set_config(const IbusConfig &config) {
    config_ = config;
    const VitekOptions opts = make_core_options();
    vitek_session_set_options(handle_.get(), &opts);
    vitek_session_set_vocabulary_packs(handle_.get(), config_.vocabulary_packs_csv.c_str());
    excluded_set_.clear();
    for (const auto &app : config_.excluded_apps) {
        excluded_set_.insert(program_basename(app));
    }
    std::array<VitekCommand, 8> cmds{};
    vitek_session_set_vietnamese(handle_.get(), config_.vietnamese_enabled, cmds.data(), 8);
}

void VitekIbusAdapter::set_shortcuts(const std::vector<std::pair<std::string, std::string>> &entries) {
    shortcuts_ = entries;
    if (entries.empty()) {
        vitek_session_set_shortcuts(handle_.get(), nullptr, nullptr, 0);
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
    vitek_session_set_shortcuts(handle_.get(), abbrs.data(), exps.data(), static_cast<std::int32_t>(entries.size()));
}

void VitekIbusAdapter::set_custom_english_words(const std::vector<std::string> &words) {
    custom_english_words_ = words;
    if (words.empty()) {
        vitek_session_set_custom_english_words(handle_.get(), nullptr, 0);
        return;
    }
    std::vector<const char *> ptrs;
    ptrs.reserve(words.size());
    for (const auto &w : words) {
        ptrs.push_back(w.c_str());
    }
    vitek_session_set_custom_english_words(handle_.get(), ptrs.data(), static_cast<std::int32_t>(words.size()));
}

bool VitekIbusAdapter::is_excluded_program(const IbusFocusContext &focus) const {
    if (focus.is_password || focus.is_pin || focus.is_terminal) {
        return true;
    }
    const std::string base = program_basename(focus.program);
    return !base.empty() && excluded_set_.find(base) != excluded_set_.end();
}

bool VitekIbusAdapter::effective_vietnamese(const IbusFocusContext &focus) const {
    if (is_excluded_program(focus)) {
        return false;
    }
    if (config_.remember_app_mode) {
        const std::string base = program_basename(focus.program);
        if (!base.empty()) {
            const auto it = per_app_modes_.find(base);
            if (it != per_app_modes_.end()) {
                return it->second;
            }
        }
    }
    return config_.vietnamese_enabled;
}

bool VitekIbusAdapter::is_vietnamese() const {
    return vitek_session_is_vietnamese(handle_.get());
}

bool VitekIbusAdapter::is_composing() const {
    return vitek_session_is_composing(handle_.get());
}

void VitekIbusAdapter::sync_core_mode(bool enabled, IbusAdapterResponse &resp) {
    if (vitek_session_is_vietnamese(handle_.get()) == enabled) {
        return;
    }
    std::array<VitekCommand, 8> cmds{};
    const std::int32_t n = vitek_session_set_vietnamese(handle_.get(), enabled, cmds.data(), 8);
    apply_commands(cmds.data(), n, false, resp);
    resp.status_changed = true;
}

void VitekIbusAdapter::apply_focus_mode(const IbusFocusContext &focus, IbusAdapterResponse &resp) {
    const std::string app = program_basename(focus.program);
    if (app != last_program_) {
        last_program_ = app;
        typed_context_.clear();
        clear_candidates(resp);
    }
    sync_core_mode(effective_vietnamese(focus), resp);
}

IbusAdapterResponse VitekIbusAdapter::toggle_vietnamese(const IbusFocusContext &focus) {
    IbusAdapterResponse resp;
    if (focus.is_password || focus.is_pin) {
        return resp;
    }
    const bool next = !effective_vietnamese(focus);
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

void VitekIbusAdapter::apply_commands(
    const VitekCommand *cmds,
    std::int32_t count,
    bool direct_mode,
    IbusAdapterResponse &resp
) {
    const std::int32_t safe_count = std::min<std::int32_t>(count, 8);
    for (std::int32_t i = 0; i < safe_count; ++i) {
        const VitekCommand &cmd = cmds[i];
        if (cmd.kind == VITEK_CMD_MARK) {
            const std::string next(cmd.text_utf8 != nullptr ? cmd.text_utf8 : "", cmd.text_len);
            if (direct_mode) {
                std::size_t byte_prefix = 0;
                const std::uint32_t common_cp = common_prefix_cp(displayed_direct_, next, byte_prefix);
                const std::uint32_t old_cp = utf8_codepoint_count(displayed_direct_);
                if (old_cp > common_cp) {
                    resp.delete_surrounding_chars += (old_cp - common_cp);
                }
                if (byte_prefix < next.size()) {
                    resp.commit_text.append(next.substr(byte_prefix));
                }
                displayed_direct_ = next;
                preedit_ = next;
            } else {
                preedit_ = next;
                resp.set_preedit = preedit_;
                resp.preedit_underlined = config_.use_preedit_underline;
            }
        } else if (cmd.kind == VITEK_CMD_INSERT) {
            const std::string_view text(cmd.text_utf8 != nullptr ? cmd.text_utf8 : "", cmd.text_len);
            if (direct_mode) {
                std::size_t byte_prefix = 0;
                const std::uint32_t common_cp = common_prefix_cp(displayed_direct_, text, byte_prefix);
                const std::uint32_t old_cp = utf8_codepoint_count(displayed_direct_);
                if (old_cp > common_cp) {
                    resp.delete_surrounding_chars += (old_cp - common_cp);
                }
                if (byte_prefix < text.size()) {
                    resp.commit_text.append(text.substr(byte_prefix));
                }
                displayed_direct_.clear();
                preedit_.clear();
                append_context(text);
            } else {
                if (!preedit_.empty()) {
                    preedit_.clear();
                    resp.set_preedit = std::string{};
                }
                if (!text.empty()) {
                    resp.commit_text.append(text);
                    append_context(text);
                }
            }
        } else if (cmd.kind == VITEK_CMD_MOVE_CARET_LEFT) {
            resp.move_caret_left_chars += cmd.back_chars;
        }
    }
}

bool VitekIbusAdapter::composing_with_marks() const {
    return std::any_of(preedit_.begin(), preedit_.end(), [](char ch) {
        return static_cast<unsigned char>(ch) >= 0x80u;
    });
}

bool VitekIbusAdapter::can_accept_with_space() const {
    if (config_.suggestion_accept_mode != SuggestionAcceptMode::TabOrSpace || candidates_.empty()) {
        return false;
    }
    const std::size_t idx = std::min(selected_candidate_, candidates_.size() - 1);
    const IbusCandidate &cand = candidates_[idx];
    if (cand.source == VITEK_CANDIDATE_IDENTIFIER || cand.source == VITEK_CANDIDATE_KEYWORD) {
        return false;
    }
    if (did_cycle_selection_) {
        return true;
    }
    const bool is_inline_utility =
        cand.replacement_utf16_len >= 0 && !ends_with(cand.expected_suffix, " ");
    return is_inline_utility || is_composing();
}

std::string VitekIbusAdapter::compute_primary_badge() const {
    switch (config_.suggestion_accept_mode) {
    case SuggestionAcceptMode::AltSpace: return "⌥␣";
    case SuggestionAcceptMode::Tab: return "⇥";
    case SuggestionAcceptMode::TabOrSpace: return can_accept_with_space() ? "⇥/␣" : "⇥";
    }
    return "⇥";
}

void VitekIbusAdapter::clear_candidates(IbusAdapterResponse &resp) {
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

bool VitekIbusAdapter::evaluate_candidate_shortcut(
    const IbusKeyInput &key,
    const IbusSurroundingSnapshot &surrounding,
    IbusAdapterResponse &resp
) {
    if (candidates_.empty()) {
        return false;
    }
    const std::size_t count = candidates_.size();
    const std::size_t active = std::min(selected_candidate_, count - 1);
    const bool no_mods = !key.shift && !key.ctrl && !key.alt && !key.super_key;
    const bool only_alt = key.alt && !key.ctrl && !key.shift && !key.super_key;
    const bool only_ctrl = key.ctrl && !key.alt && !key.shift && !key.super_key;

    if (only_alt && key.special == IbusSpecialKey::Digit && key.digit_value >= 1 && key.digit_value <= 5) {
        const auto idx = static_cast<std::size_t>(key.digit_value - 1);
        if (idx < count) {
            resp = accept_candidate(idx, surrounding);
            return true;
        }
        return false;
    }
    if (only_alt && key.special == IbusSpecialKey::Space) {
        resp = accept_candidate(active, surrounding);
        return true;
    }
    if ((only_alt && key.special == IbusSpecialKey::Tab) ||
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
    if ((key.alt && key.shift && !key.ctrl && !key.super_key && key.special == IbusSpecialKey::Tab) ||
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
    if (key.shift && !key.ctrl && !key.alt && !key.super_key && key.special == IbusSpecialKey::Tab) {
        return false;
    }
    if (no_mods && key.special == IbusSpecialKey::Tab &&
        (config_.suggestion_accept_mode == SuggestionAcceptMode::Tab ||
         config_.suggestion_accept_mode == SuggestionAcceptMode::TabOrSpace)) {
        resp = accept_candidate(active, surrounding);
        return true;
    }
    if (no_mods && key.special == IbusSpecialKey::Space && can_accept_with_space()) {
        resp = accept_candidate(active, surrounding);
        return true;
    }
    if (no_mods && key.special == IbusSpecialKey::Return && did_cycle_selection_) {
        resp = accept_candidate(active, surrounding);
        return true;
    }
    if (no_mods && key.special == IbusSpecialKey::Escape) {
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

bool VitekIbusAdapter::is_mark_key(std::uint32_t scalar) const {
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

IbusAdapterResponse VitekIbusAdapter::handle_key(
    const IbusKeyInput &key,
    const IbusFocusContext &focus,
    const IbusSurroundingSnapshot &surrounding
) {
    IbusAdapterResponse resp;
    if (focus.is_password || focus.is_pin) {
        vitek_session_discard(handle_.get());
        preedit_.clear();
        displayed_direct_.clear();
        typed_context_.clear();
        last_was_space_ = false;
        clear_candidates(resp);
        sync_core_mode(false, resp);
        resp.pass_through = true;
        return resp;
    }

    const bool direct_mode = !config_.use_preedit_underline && focus.supports_surrounding && surrounding.valid;
    if (direct_mode && !displayed_direct_.empty()) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);
        if (surrounding.cursor_cp != surrounding.anchor_cp || !ends_with(before, displayed_direct_)) {
            vitek_session_discard(handle_.get());
            displayed_direct_.clear();
            preedit_.clear();
            clear_candidates(resp);
        }
    }

    apply_focus_mode(focus, resp);

    if (evaluate_candidate_shortcut(key, surrounding, resp)) {
        return resp;
    }

    const bool has_cmd_mod = key.ctrl || key.alt || key.super_key;
    const bool no_mods = !key.shift && !has_cmd_mod;

    if (no_mods && key.special == IbusSpecialKey::Escape && is_composing()) {
        std::array<VitekCommand, 8> cmds{};
        const std::int32_t n = vitek_session_restore_raw_keys(handle_.get(), cmds.data(), 8);
        if (n > 0) {
            apply_commands(cmds.data(), n, direct_mode, resp);
            preedit_.clear();
            displayed_direct_.clear();
            if (!direct_mode) {
                resp.set_preedit = std::string{};
            }
            clear_candidates(resp);
            resp.pass_through = false;
            last_was_space_ = false;
            return resp;
        }
    }

    if (has_cmd_mod || key.special == IbusSpecialKey::Navigation ||
        key.special == IbusSpecialKey::Return || key.special == IbusSpecialKey::Tab ||
        key.special == IbusSpecialKey::Escape) {
        std::array<VitekCommand, 8> cmds{};
        bool pass = true;
        const std::int32_t n = vitek_session_handle_key(handle_.get(), 0, VITEK_EVENT_BOUNDARY, &pass, cmds.data(), 8);
        apply_commands(cmds.data(), n, direct_mode, resp);
        clear_candidates(resp);
        if (key.special == IbusSpecialKey::Navigation || has_cmd_mod) {
            typed_context_.clear();
        } else if (key.special == IbusSpecialKey::Return) {
            append_context("\n");
        }
        last_was_space_ = false;
        resp.pass_through = true;
        return resp;
    }

    if (key.special == IbusSpecialKey::Backspace) {
        std::array<VitekCommand, 8> cmds{};
        bool pass = true;
        const std::int32_t n = vitek_session_handle_key(handle_.get(), 0, VITEK_EVENT_BACKSPACE, &pass, cmds.data(), 8);
        apply_commands(cmds.data(), n, direct_mode, resp);
        if (pass) {
            pop_context_codepoint();
        }
        last_was_space_ = false;
        resp.pass_through = pass;
        refresh_candidates(surrounding, resp);
        return resp;
    }

    const std::uint32_t scalar = (key.special == IbusSpecialKey::Space) ? ' ' : key.unicode_scalar;
    if (scalar == 0) {
        resp.pass_through = true;
        return resp;
    }

    const bool has_clean_surrounding =
        focus.supports_surrounding && surrounding.valid && surrounding.cursor_cp == surrounding.anchor_cp;

    if (is_vietnamese() && !is_composing() && has_clean_surrounding && config_.smart_punctuation) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);
        if (config_.double_space_period && key.special == IbusSpecialKey::Space &&
            last_was_space_ && ends_with(before, " ") && before.size() >= 2) {
            const std::string_view clause_sv = before.substr(0, before.size() - 1);
            if (!is_break_char(static_cast<unsigned char>(clause_sv.back()))) {
                const std::string clause(clause_sv);
                std::array<char, 16> punct_buf{};
                const std::int32_t len = vitek_smart_double_space_punctuation(clause.c_str(), punct_buf.data(), 16);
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

    if (config_.edit_previous_word && is_vietnamese() && !is_composing() &&
        has_clean_surrounding && is_mark_key(scalar)) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);
        const std::string word = extract_trailing_word_utf8(before);
        if (!word.empty() && vitek_session_resume(handle_.get(), word.c_str())) {
            preedit_ = word;
            if (direct_mode) {
                displayed_direct_ = word;
            }
            std::array<VitekCommand, 8> cmds{};
            bool pass = true;
            const std::int32_t n = vitek_session_handle_key(handle_.get(), scalar, VITEK_EVENT_CHARACTER, &pass, cmds.data(), 8);
            IbusAdapterResponse resumed;
            apply_commands(cmds.data(), n, direct_mode, resumed);
            const bool changed = !pass && !preedit_.empty() && preedit_ != word;
            if (changed) {
                if (!direct_mode) {
                    resumed.delete_surrounding_chars = utf8_codepoint_count(word);
                }
                resumed.pass_through = false;
                last_was_space_ = false;
                const std::uint32_t del_cp = utf8_codepoint_count(word);
                for (std::uint32_t i = 0; i < del_cp; ++i) {
                    pop_context_codepoint();
                }
                refresh_candidates(surrounding, resumed);
                return resumed;
            }
            vitek_session_discard(handle_.get());
            preedit_.clear();
            displayed_direct_.clear();
        }
    }

    std::array<VitekCommand, 8> cmds{};
    bool pass = true;
    const std::int32_t n = vitek_session_handle_key(handle_.get(), scalar, VITEK_EVENT_CHARACTER, &pass, cmds.data(), 8);
    apply_commands(cmds.data(), n, direct_mode, resp);
    resp.pass_through = pass;
    if (pass) {
        const std::string ch_utf8 = encode_utf8_scalar(scalar);
        append_context(ch_utf8);
        last_was_space_ = (scalar == ' ');
        refresh_candidates(surrounding, resp, ch_utf8);
    } else {
        last_was_space_ = false;
        refresh_candidates(surrounding, resp, resp.commit_text);
    }
    return resp;
}

std::string VitekIbusAdapter::build_context_before_caret(const IbusSurroundingSnapshot &surrounding) const {
    if (surrounding.valid && surrounding.cursor_cp == surrounding.anchor_cp) {
        const std::string_view before = utf8_prefix_by_codepoints(surrounding.text_utf8, surrounding.cursor_cp);
        return utf8_suffix_by_codepoints(before, kMaxContextCodepoints);
    }
    return typed_context_;
}

void VitekIbusAdapter::refresh_candidates(
    const IbusSurroundingSnapshot &surrounding,
    IbusAdapterResponse &resp,
    std::string_view pending_suffix
) {
    if (!config_.show_suggestions || !is_vietnamese()) {
        clear_candidates(resp);
        return;
    }
    std::string ctx = build_context_before_caret(surrounding);
    if (!pending_suffix.empty() && surrounding.valid && surrounding.cursor_cp == surrounding.anchor_cp) {
        ctx.append(pending_suffix);
    }
    if (!preedit_.empty() && displayed_direct_.empty()) {
        ctx.append(preedit_);
    }
    if (ctx.empty()) {
        clear_candidates(resp);
        return;
    }

    std::array<VitekCandidate, 5> raw{};
    const std::int32_t n = vitek_session_suggest_ex(
        handle_.get(),
        ctx.c_str(),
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
        IbusCandidate c;
        c.text.assign(raw[i].text_utf8 != nullptr ? raw[i].text_utf8 : "", raw[i].text_len);
        if (raw[i].expected_suffix_utf8 != nullptr && raw[i].expected_suffix_len > 0) {
            c.expected_suffix.assign(raw[i].expected_suffix_utf8, raw[i].expected_suffix_len);
        }
        c.source = raw[i].source;
        c.score = raw[i].score;
        c.replacement_utf16_len = raw[i].replacement_utf16_len;
        c.appends_space = (raw[i].appends_space != 0);
        candidates_.push_back(std::move(c));
    }
    selected_candidate_ = 0;
    did_cycle_selection_ = false;
    resp.update_candidates = true;
    resp.candidates = candidates_;
    resp.selected_candidate = 0;
    resp.primary_key_badge = compute_primary_badge();
}

IbusAdapterResponse VitekIbusAdapter::accept_candidate(
    std::size_t index,
    const IbusSurroundingSnapshot &surrounding
) {
    IbusAdapterResponse resp;
    if (index >= candidates_.size()) {
        return resp;
    }
    const IbusCandidate cand = candidates_[index];
    std::string insertion = cand.text;
    if (cand.appends_space) {
        insertion.push_back(' ');
    }

    if (!cand.expected_suffix.empty() && cand.replacement_utf16_len >= 0) {
        const std::string before = build_context_before_caret(surrounding);
        const std::string combined = (preedit_.empty() || !displayed_direct_.empty()) ? before : (before + preedit_);
        if (!ends_with(combined, cand.expected_suffix)) {
            clear_candidates(resp);
            return resp;
        }
        const std::uint32_t suf_cp = utf8_codepoint_count(cand.expected_suffix);
        if (!displayed_direct_.empty()) {
            resp.delete_surrounding_chars = suf_cp;
            displayed_direct_.clear();
            preedit_.clear();
            vitek_session_discard(handle_.get());
        } else if (!preedit_.empty()) {
            const std::uint32_t pre_cp = utf8_codepoint_count(preedit_);
            if (suf_cp > pre_cp) {
                resp.delete_surrounding_chars = suf_cp - pre_cp;
            }
            vitek_session_discard(handle_.get());
            preedit_.clear();
            resp.set_preedit = std::string{};
        } else {
            resp.delete_surrounding_chars = suf_cp;
        }
        resp.commit_text = insertion;
        for (std::uint32_t i = 0; i < suf_cp; ++i) {
            pop_context_codepoint();
        }
        append_context(insertion);
        last_was_space_ = cand.appends_space;
        clear_candidates(resp);
        resp.pass_through = false;
        return resp;
    }

    vitek_session_discard(handle_.get());
    if (!displayed_direct_.empty()) {
        resp.delete_surrounding_chars = utf8_codepoint_count(displayed_direct_);
        displayed_direct_.clear();
        preedit_.clear();
    } else if (!preedit_.empty()) {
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

IbusAdapterResponse VitekIbusAdapter::flush() {
    IbusAdapterResponse resp;
    const bool direct_mode = !displayed_direct_.empty();
    std::array<VitekCommand, 8> cmds{};
    const std::int32_t n = vitek_session_flush(handle_.get(), cmds.data(), 8);
    apply_commands(cmds.data(), n, direct_mode, resp);
    if (!preedit_.empty() && !direct_mode) {
        resp.set_preedit = std::string{};
    }
    preedit_.clear();
    displayed_direct_.clear();
    clear_candidates(resp);
    last_was_space_ = false;
    return resp;
}

void VitekIbusAdapter::reset() {
    vitek_session_discard(handle_.get());
    preedit_.clear();
    displayed_direct_.clear();
    typed_context_.clear();
    candidates_.clear();
    selected_candidate_ = 0;
    did_cycle_selection_ = false;
    last_was_space_ = false;
}

IbusAdapterResponse VitekIbusAdapter::deactivate() {
    IbusAdapterResponse resp = flush();
    typed_context_.clear();
    return resp;
}

void VitekIbusAdapter::append_context(std::string_view text) {
    typed_context_.append(text);
    if (utf8_codepoint_count(typed_context_) > kMaxContextCodepoints) {
        typed_context_ = utf8_suffix_by_codepoints(typed_context_, kMaxContextCodepoints);
    }
}

void VitekIbusAdapter::pop_context_codepoint() {
    while (!typed_context_.empty()) {
        const auto b = static_cast<unsigned char>(typed_context_.back());
        typed_context_.pop_back();
        if (!is_utf8_cont(b)) {
            break;
        }
    }
}

std::string VitekIbusAdapter::export_backup_json(std::int64_t exported_at_epoch) const {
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
    raw.append("    \"vocabularyPacks\": \"" + json_escape(config_.vocabulary_packs_csv) + "\"\n");
    raw.append("  },\n  \"shortcuts\": {");
    for (std::size_t i = 0; i < shortcuts_.size(); ++i) {
        if (i > 0) raw.append(",");
        raw.append("\"" + json_escape(shortcuts_[i].first) + "\":\"" + json_escape(shortcuts_[i].second) + "\"");
    }
    raw.append("},\n  \"customEnglishWords\": [");
    for (std::size_t i = 0; i < custom_english_words_.size(); ++i) {
        if (i > 0) raw.append(",");
        raw.append("\"" + json_escape(custom_english_words_[i]) + "\"");
    }
    raw.append("],\n  \"pinnedClipboard\": []\n}\n");

    const std::int32_t needed = vitek_backup_validate_and_normalize(raw.c_str(), nullptr, 0);
    if (needed < 0) return {};
    std::string normalized(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_validate_and_normalize(raw.c_str(), normalized.data(), needed + 1);
    return normalized;
}

bool VitekIbusAdapter::import_and_merge_backup_json(
    const std::string &incoming_json,
    std::string *merged_out
) {
    const std::string local_json = export_backup_json(0);
    if (local_json.empty()) return false;
    const std::int32_t needed = vitek_backup_merge(local_json.c_str(), incoming_json.c_str(), nullptr, 0);
    if (needed < 0) return false;
    std::string merged(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_merge(local_json.c_str(), incoming_json.c_str(), merged.data(), needed + 1);

    IbusConfig next_cfg = config_;
    for (const auto &[k, v] : parse_map(merged, "settings")) {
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
            if (v == "tabOrSpace") next_cfg.suggestion_accept_mode = SuggestionAcceptMode::TabOrSpace;
            else if (v == "optionSpace") next_cfg.suggestion_accept_mode = SuggestionAcceptMode::AltSpace;
            else next_cfg.suggestion_accept_mode = SuggestionAcceptMode::Tab;
        } else if (k == "vocabularyPacks") {
            next_cfg.vocabulary_packs_csv = v;
        }
    }
    set_config(next_cfg);
    set_shortcuts(parse_map(merged, "shortcuts"));
    set_custom_english_words(parse_array(merged, "customEnglishWords"));
    if (merged_out != nullptr) *merged_out = std::move(merged);
    return true;
}

std::string VitekIbusAdapter::export_encrypted_backup_json(
    const std::string &passphrase,
    std::int64_t exported_at_epoch,
    std::uint32_t iterations
) const {
    if (passphrase.empty()) return {};
    const std::string plain = export_backup_json(exported_at_epoch);
    if (plain.empty()) return {};
    const std::int32_t needed = vitek_backup_encrypt(plain.c_str(), passphrase.c_str(), iterations, nullptr, 0);
    if (needed < 0) return {};
    std::string out(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_encrypt(plain.c_str(), passphrase.c_str(), iterations, out.data(), needed + 1);
    return out;
}

bool VitekIbusAdapter::import_and_merge_encrypted_backup_json(
    const std::string &envelope_json,
    const std::string &passphrase,
    std::string *merged_out
) {
    if (passphrase.empty() || envelope_json.empty()) return false;
    const std::int32_t needed = vitek_backup_decrypt(envelope_json.c_str(), passphrase.c_str(), nullptr, 0);
    if (needed < 0) return false;
    std::string plain(static_cast<std::size_t>(needed), '\0');
    (void)vitek_backup_decrypt(envelope_json.c_str(), passphrase.c_str(), plain.data(), needed + 1);
    return import_and_merge_backup_json(plain, merged_out);
}

bool VitekIbusAdapter::sync_encrypted_folder(
    const std::string &sync_dir,
    const std::string &passphrase,
    std::int64_t exported_at_epoch,
    std::uint32_t iterations,
    std::string *merged_out
) {
    namespace fs = std::filesystem;
    if (sync_dir.empty() || passphrase.empty()) return false;
    std::error_code ec;
    const fs::path dir(sync_dir);
    fs::create_directories(dir, ec);
    if (ec) return false;
    const fs::path target = dir / "viTek-sync.viteksync";
    if (fs::exists(target, ec) && !ec) {
        std::ifstream ifs(target, std::ios::binary);
        if (!ifs.is_open()) return false;
        std::ostringstream oss;
        oss << ifs.rdbuf();
        if (!import_and_merge_encrypted_backup_json(oss.str(), passphrase, merged_out)) {
            return false;
        }
    } else if (merged_out != nullptr) {
        *merged_out = export_backup_json(exported_at_epoch);
    }
    const std::string env = export_encrypted_backup_json(passphrase, exported_at_epoch, iterations);
    if (env.empty()) return false;
    const fs::path tmp = dir / "viTek-sync.viteksync.tmp";
    {
        std::ofstream ofs(tmp, std::ios::binary | std::ios::trunc);
        if (!ofs.is_open()) return false;
        ofs.write(env.data(), static_cast<std::streamsize>(env.size()));
        ofs.flush();
        if (!ofs.good()) return false;
    }
    fs::rename(tmp, target, ec);
    if (ec) {
        fs::remove(tmp, ec);
        return false;
    }
    return true;
}

} // namespace vitek::ibus_host
