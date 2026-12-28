#ifndef VITEK_IBUS_ADAPTER_HPP
#define VITEK_IBUS_ADAPTER_HPP

#include "vitek_core.h"

#include <cstddef>
#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace vitek::ibus_host {

enum class SuggestionAcceptMode {
    Tab,
    TabOrSpace,
    AltSpace,
};

struct IbusConfig {
    VitekInputMethod input_method = VITEK_INPUT_TELEX;
    VitekToneStyle tone_style = VITEK_TONE_MODERN;
    bool automatically_detects_method = true;
    bool spell_check = true;
    bool restore_invalid_words = true;
    bool standalone_w = true;
    bool bracket_vowels = false;
    bool quick_start_consonants = false;
    bool quick_end_consonants = false;
    bool keep_english_words = true;
    bool quick_telex_w = true;
    bool smart_typo_recovery = true;
    bool shortcuts_in_english_mode = false;
    bool auto_normalize_teencode = false;

    bool vietnamese_enabled = true;
    bool remember_app_mode = true;
    bool use_preedit_underline = false;
    bool show_suggestions = false;
    SuggestionAcceptMode suggestion_accept_mode = SuggestionAcceptMode::Tab;
    bool edit_previous_word = true;
    bool smart_punctuation = true;
    bool double_space_period = true;
    std::vector<std::string> excluded_apps;
    std::string vocabulary_packs_csv;

    static IbusConfig with_defaults();
};

struct IbusFocusContext {
    std::string program;
    bool is_password = false;
    bool is_pin = false;
    bool is_terminal = false;
    bool supports_surrounding = false;
};

struct IbusSurroundingSnapshot {
    bool valid = false;
    std::string text_utf8;
    std::uint32_t cursor_cp = 0;
    std::uint32_t anchor_cp = 0;
};

enum class IbusSpecialKey {
    None,
    Backspace,
    Tab,
    Return,
    Escape,
    Space,
    Navigation,
    Digit,
};

struct IbusKeyInput {
    std::uint32_t unicode_scalar = 0;
    IbusSpecialKey special = IbusSpecialKey::None;
    int digit_value = -1;
    bool shift = false;
    bool ctrl = false;
    bool alt = false;
    bool super_key = false;
};

struct IbusCandidate {
    std::string text;
    std::string expected_suffix;
    std::uint32_t source = VITEK_CANDIDATE_DICTIONARY;
    std::int32_t score = 0;
    std::int32_t replacement_utf16_len = -1;
    bool appends_space = false;
};

struct IbusAdapterResponse {
    bool pass_through = true;
    std::optional<std::string> set_preedit; // empty clears preedit
    bool preedit_underlined = false;
    std::uint32_t delete_surrounding_chars = 0; // UTF-8 codepoint count before caret
    std::string commit_text;
    std::uint32_t move_caret_left_chars = 0;
    bool update_candidates = false;
    std::vector<IbusCandidate> candidates;
    std::size_t selected_candidate = 0;
    std::string primary_key_badge;
    bool status_changed = false;
};

// Pure helpers shared between adapter, IBus shell, and unit tests.
std::uint32_t utf8_codepoint_count(std::string_view text);
std::string_view utf8_prefix_by_codepoints(std::string_view text, std::uint32_t count);
std::string extract_trailing_word_utf8(std::string_view before_caret);
std::string lowercase_ascii(std::string_view text);
std::string program_basename(std::string_view path_or_name);
IbusConfig parse_ibus_config_ini(std::string_view content, IbusConfig base = IbusConfig::with_defaults());
std::vector<std::pair<std::string, std::string>> parse_shortcut_file(std::string_view content);
std::vector<std::string> parse_word_list_file(std::string_view content);

class VitekIbusAdapter {
public:
    explicit VitekIbusAdapter(IbusConfig config = IbusConfig::with_defaults());
    ~VitekIbusAdapter() = default;

    VitekIbusAdapter(const VitekIbusAdapter &) = delete;
    VitekIbusAdapter &operator=(const VitekIbusAdapter &) = delete;
    VitekIbusAdapter(VitekIbusAdapter &&) noexcept = default;
    VitekIbusAdapter &operator=(VitekIbusAdapter &&) noexcept = default;

    void set_config(const IbusConfig &config);
    const IbusConfig &config() const { return config_; }

    void set_shortcuts(const std::vector<std::pair<std::string, std::string>> &entries);
    void set_custom_english_words(const std::vector<std::string> &words);

    std::string export_backup_json(std::int64_t exported_at_epoch = 0) const;
    bool import_and_merge_backup_json(const std::string &incoming_json, std::string *merged_out = nullptr);

    std::string export_encrypted_backup_json(
        const std::string &passphrase,
        std::int64_t exported_at_epoch = 0,
        std::uint32_t iterations = 0
    ) const;
    bool import_and_merge_encrypted_backup_json(
        const std::string &envelope_json,
        const std::string &passphrase,
        std::string *merged_out = nullptr
    );
    bool sync_encrypted_folder(
        const std::string &sync_dir,
        const std::string &passphrase,
        std::int64_t exported_at_epoch = 0,
        std::uint32_t iterations = 0,
        std::string *merged_out = nullptr
    );

    bool effective_vietnamese(const IbusFocusContext &focus) const;
    bool is_vietnamese() const;
    bool is_composing() const;
    bool has_candidates() const { return !candidates_.empty(); }
    const std::string &current_preedit() const { return preedit_; }

    IbusAdapterResponse toggle_vietnamese(const IbusFocusContext &focus);
    IbusAdapterResponse handle_key(
        const IbusKeyInput &key,
        const IbusFocusContext &focus,
        const IbusSurroundingSnapshot &surrounding
    );
    IbusAdapterResponse accept_candidate(std::size_t index, const IbusSurroundingSnapshot &surrounding);
    IbusAdapterResponse flush();
    void reset();
    IbusAdapterResponse deactivate();

private:
    struct SessionDeleter {
        void operator()(VitekSessionHandle *ptr) const noexcept {
            if (ptr != nullptr) {
                vitek_session_destroy(ptr);
            }
        }
    };

    VitekOptions make_core_options() const;
    void apply_focus_mode(const IbusFocusContext &focus, IbusAdapterResponse &resp);
    void sync_core_mode(bool enabled, IbusAdapterResponse &resp);
    void apply_commands(const VitekCommand *cmds, std::int32_t count, bool direct_mode, IbusAdapterResponse &resp);
    bool evaluate_candidate_shortcut(
        const IbusKeyInput &key,
        const IbusSurroundingSnapshot &surrounding,
        IbusAdapterResponse &resp
    );
    void clear_candidates(IbusAdapterResponse &resp);
    void refresh_candidates(const IbusSurroundingSnapshot &surrounding, IbusAdapterResponse &resp, std::string_view pending_suffix = {});
    void append_context(std::string_view text);
    void pop_context_codepoint();
    std::string build_context_before_caret(const IbusSurroundingSnapshot &surrounding) const;
    bool can_accept_with_space() const;
    std::string compute_primary_badge() const;
    bool is_mark_key(std::uint32_t scalar) const;
    bool is_excluded_program(const IbusFocusContext &focus) const;
    bool composing_with_marks() const;

    static constexpr std::size_t kMaxContextCodepoints = 512;

    IbusConfig config_;
    std::unique_ptr<VitekSessionHandle, SessionDeleter> handle_;
    std::unordered_set<std::string> excluded_set_;
    std::unordered_map<std::string, bool> per_app_modes_;
    std::vector<std::pair<std::string, std::string>> shortcuts_;
    std::vector<std::string> custom_english_words_;
    std::string last_program_;
    std::string preedit_;
    std::string displayed_direct_;
    std::string typed_context_;
    std::vector<IbusCandidate> candidates_;
    std::size_t selected_candidate_ = 0;
    bool did_cycle_selection_ = false;
    bool last_was_space_ = false;
};

} // namespace vitek::ibus_host

#endif // VITEK_IBUS_ADAPTER_HPP
