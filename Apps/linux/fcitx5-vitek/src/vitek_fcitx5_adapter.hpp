#ifndef VITEK_FCITX5_ADAPTER_HPP
#define VITEK_FCITX5_ADAPTER_HPP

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

namespace vitek::fcitx5_host {

enum class SuggestionAcceptMode {
    Tab,
    TabOrSpace,
    AltSpace,
};

struct AdapterConfig {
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
    bool show_suggestions = false;
    SuggestionAcceptMode suggestion_accept_mode = SuggestionAcceptMode::Tab;
    bool edit_previous_word = true;
    bool smart_punctuation = true;
    bool double_space_period = true;
    std::vector<std::string> excluded_apps;
    std::string vocabulary_packs_csv;

    static AdapterConfig with_defaults();
};

struct SurroundingSnapshot {
    bool valid = false;
    std::string text_utf8;
    std::uint32_t cursor_cp = 0; // Unicode codepoint index (Fcitx5 convention)
    std::uint32_t anchor_cp = 0; // Unicode codepoint index (Fcitx5 convention)
};

struct FocusContext {
    std::string program;
    bool is_password = false;
    bool is_terminal = false;
    bool supports_surrounding = false;
};

enum class SpecialKey {
    None,
    Backspace,
    Tab,
    Return,
    Escape,
    Space,
    Navigation,
    Digit,
};

struct KeyInput {
    std::uint32_t unicode_scalar = 0;
    SpecialKey special = SpecialKey::None;
    int digit_value = -1; // 0..9 when special == Digit
    bool shift = false;
    bool ctrl = false;
    bool alt = false;
    bool super_key = false;
};

struct AdapterCandidate {
    std::string text;
    std::string expected_suffix;
    std::uint32_t source = VITEK_CANDIDATE_DICTIONARY;
    std::int32_t score = 0;
    std::int32_t replacement_utf16_len = -1;
    bool appends_space = false;
};

struct AdapterResponse {
    bool pass_through = true;
    std::optional<std::string> set_preedit; // empty string clears preedit
    std::uint32_t delete_surrounding_chars = 0; // UTF-8 codepoint count before caret
    std::string commit_text;
    std::uint32_t move_caret_left_chars = 0;
    bool update_candidates = false;
    std::vector<AdapterCandidate> candidates;
    std::size_t selected_candidate = 0;
    std::string primary_key_badge;
    bool status_changed = false;
};

// Pure UTF-8 / text helpers shared with tests and Fcitx5 shell.
std::uint32_t utf8_codepoint_count(std::string_view text);
std::string_view utf8_prefix_by_codepoints(std::string_view text, std::uint32_t count);
std::string extract_trailing_word_utf8(std::string_view before_caret);
std::string lowercase_ascii(std::string_view text);
std::string program_basename(std::string_view path_or_name);
std::vector<std::pair<std::string, std::string>> parse_shortcut_file(std::string_view content);
std::vector<std::string> parse_word_list_file(std::string_view content);

class VitekFcitx5Adapter {
public:
    explicit VitekFcitx5Adapter(AdapterConfig config = AdapterConfig::with_defaults());
    ~VitekFcitx5Adapter() = default;

    VitekFcitx5Adapter(const VitekFcitx5Adapter &) = delete;
    VitekFcitx5Adapter &operator=(const VitekFcitx5Adapter &) = delete;
    VitekFcitx5Adapter(VitekFcitx5Adapter &&) noexcept = default;
    VitekFcitx5Adapter &operator=(VitekFcitx5Adapter &&) noexcept = default;

    void set_config(const AdapterConfig &config);
    const AdapterConfig &config() const { return config_; }

    void set_shortcuts(const std::vector<std::pair<std::string, std::string>> &entries);
    void set_custom_english_words(const std::vector<std::string> &words);

    // Cross-platform `.vitekbackup` v1 JSON export/import & tombstone-safe merge via C11 ABI.
    std::string export_backup_json(std::int64_t exported_at_epoch = 0) const;
    bool import_and_merge_backup_json(const std::string &incoming_json, std::string *merged_out = nullptr);

    // Cross-platform `.viteksync` v1 E2EE (PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305) via C11 ABI.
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

    bool effective_vietnamese(const FocusContext &focus) const;
    bool is_vietnamese() const;
    bool is_composing() const;
    bool has_candidates() const { return !candidates_.empty(); }
    const std::string &current_preedit() const { return preedit_; }

    AdapterResponse toggle_vietnamese(const FocusContext &focus);
    AdapterResponse handle_key(
        const KeyInput &key,
        const FocusContext &focus,
        const SurroundingSnapshot &surrounding
    );
    AdapterResponse accept_candidate(std::size_t index, const SurroundingSnapshot &surrounding);
    AdapterResponse flush();
    void reset();
    AdapterResponse deactivate();

private:
    struct SessionDeleter {
        void operator()(VitekSessionHandle *ptr) const noexcept {
            if (ptr != nullptr) {
                vitek_session_destroy(ptr);
            }
        }
    };

    VitekOptions make_core_options() const;
    void apply_focus_mode(const FocusContext &focus, AdapterResponse &resp);
    void sync_core_mode(bool enabled, AdapterResponse &resp);
    void apply_commands(const VitekCommand *cmds, std::int32_t count, AdapterResponse &resp);
    bool evaluate_candidate_shortcut(
        const KeyInput &key,
        const SurroundingSnapshot &surrounding,
        AdapterResponse &resp
    );
    void clear_candidates(AdapterResponse &resp);
    void refresh_candidates(const SurroundingSnapshot &surrounding, AdapterResponse &resp);
    void append_context(std::string_view text);
    void pop_context_codepoint();
    std::string build_context_before_caret(const SurroundingSnapshot &surrounding) const;
    bool can_accept_with_space() const;
    std::string compute_primary_badge() const;
    bool is_mark_key(std::uint32_t scalar) const;
    bool is_excluded_program(const FocusContext &focus) const;
    bool composing_with_marks() const;

    static constexpr std::size_t kMaxContextCodepoints = 512;

    AdapterConfig config_;
    std::unique_ptr<VitekSessionHandle, SessionDeleter> handle_;
    std::unordered_set<std::string> excluded_set_;
    std::unordered_map<std::string, bool> per_app_modes_;
    std::vector<std::pair<std::string, std::string>> shortcuts_;
    std::vector<std::string> custom_english_words_;
    std::string last_program_;
    std::string preedit_;
    std::string typed_context_;
    std::vector<AdapterCandidate> candidates_;
    std::size_t selected_candidate_ = 0;
    bool did_cycle_selection_ = false;
    bool last_was_space_ = false;
};

} // namespace vitek::fcitx5_host

#endif // VITEK_FCITX5_ADAPTER_HPP
