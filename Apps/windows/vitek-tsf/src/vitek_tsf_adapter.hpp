#ifndef VITEK_TSF_ADAPTER_HPP
#define VITEK_TSF_ADAPTER_HPP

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

namespace vitek::tsf_host {

enum class SuggestionAcceptMode {
    Tab,
    TabOrSpace,
    AltSpace,
};

struct TsfConfig {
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
    bool use_composition_underline = false;
    bool show_suggestions = false;
    SuggestionAcceptMode suggestion_accept_mode = SuggestionAcceptMode::Tab;
    bool edit_previous_word = true;
    bool smart_punctuation = true;
    bool double_space_period = true;
    std::vector<std::string> excluded_exes;
    std::string vocabulary_packs_csv;

    static TsfConfig with_defaults();
};

struct WindowsFocusContext {
    std::string exe_name;
    bool is_password = false;
    bool is_read_only = false;
    bool supports_readback = true;
};

struct TsfSurroundingSnapshot {
    bool valid = false;
    std::u16string before_caret_utf16;
    bool has_selection = false;
};

enum class TsfSpecialKey {
    None,
    Backspace,
    Tab,
    Return,
    Escape,
    Space,
    Navigation,
    Digit,
};

struct TsfKeyInput {
    std::uint32_t unicode_scalar = 0;
    TsfSpecialKey special = TsfSpecialKey::None;
    int digit_value = -1; // 0..9 when special == Digit
    bool shift = false;
    bool ctrl = false;
    bool alt = false;
    bool win = false;
};

struct TsfCandidate {
    std::u16string text_utf16;
    std::string text_utf8;
    std::string expected_suffix_utf8;
    std::uint32_t source = VITEK_CANDIDATE_DICTIONARY;
    std::int32_t score = 0;
    std::int32_t replacement_utf16_len = -1;
    bool appends_space = false;
};

// Pure edit plan executed inside an ITfEditSession (TF_ES_READWRITE | TF_ES_SYNC).
// Zero SendInput(VK_BACK) calls: every edit operates strictly through ITfRange UTF-16 offsets.
struct TsfEditPlan {
    bool eat_key = false;
    std::optional<std::u16string> update_composition_utf16;
    bool end_composition = false;
    std::uint32_t delete_before_caret_utf16 = 0;
    std::u16string commit_utf16;
    std::uint32_t move_caret_left_utf16 = 0;
    bool update_candidates = false;
    std::vector<TsfCandidate> candidates;
    std::size_t selected_candidate = 0;
    std::string primary_key_badge;
    bool status_changed = false;
};

// UTF-8 <-> UTF-16 conversion helpers with full surrogate-pair support.
std::u16string utf8_to_utf16(std::string_view utf8);
std::string utf16_to_utf8(std::u16string_view utf16);
std::uint32_t utf16_code_unit_count(std::string_view utf8);
std::string exe_basename_lower(std::string_view path_or_name);
std::string extract_trailing_word_utf8(std::string_view before_caret);

class VitekTsfAdapter {
public:
    explicit VitekTsfAdapter(TsfConfig config = TsfConfig::with_defaults());
    ~VitekTsfAdapter() = default;

    VitekTsfAdapter(const VitekTsfAdapter &) = delete;
    VitekTsfAdapter &operator=(const VitekTsfAdapter &) = delete;
    VitekTsfAdapter(VitekTsfAdapter &&) noexcept = default;
    VitekTsfAdapter &operator=(VitekTsfAdapter &&) noexcept = default;

    void set_config(const TsfConfig &config);
    const TsfConfig &config() const { return config_; }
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

    bool effective_vietnamese(const WindowsFocusContext &focus) const;
    bool is_vietnamese() const;
    bool is_composing() const;
    bool has_candidates() const { return !candidates_.empty(); }
    const std::string &current_composition_utf8() const { return composition_utf8_; }

    TsfEditPlan toggle_vietnamese(const WindowsFocusContext &focus);
    TsfEditPlan handle_key(
        const TsfKeyInput &key,
        const WindowsFocusContext &focus,
        const TsfSurroundingSnapshot &surrounding
    );
    TsfEditPlan accept_candidate(std::size_t index, const TsfSurroundingSnapshot &surrounding);
    TsfEditPlan flush();
    void on_composition_terminated();
    void reset();

private:
    struct SessionDeleter {
        void operator()(VitekSessionHandle *ptr) const noexcept {
            if (ptr != nullptr) {
                vitek_session_destroy(ptr);
            }
        }
    };

    VitekOptions make_core_options() const;
    void apply_focus_mode(const WindowsFocusContext &focus, TsfEditPlan &plan);
    void sync_core_mode(bool enabled, TsfEditPlan &plan);
    void apply_commands(const VitekCommand *cmds, std::int32_t count, TsfEditPlan &plan);
    bool evaluate_candidate_shortcut(
        const TsfKeyInput &key,
        const TsfSurroundingSnapshot &surrounding,
        TsfEditPlan &plan
    );
    void clear_candidates(TsfEditPlan &plan);
    void refresh_candidates(const TsfSurroundingSnapshot &surrounding, TsfEditPlan &plan);
    void append_context(std::string_view utf8);
    void pop_context_codepoint();
    std::string build_context_utf8(const TsfSurroundingSnapshot &surrounding) const;
    bool can_accept_with_space() const;
    std::string compute_primary_badge() const;
    bool is_mark_key(std::uint32_t scalar) const;
    bool is_excluded_exe(const WindowsFocusContext &focus) const;
    bool composing_with_marks() const;

    static constexpr std::size_t kMaxContextCodepoints = 512;

    TsfConfig config_;
    std::unique_ptr<VitekSessionHandle, SessionDeleter> handle_;
    std::unordered_set<std::string> excluded_set_;
    std::unordered_map<std::string, bool> per_app_modes_;
    std::vector<std::pair<std::string, std::string>> shortcuts_;
    std::vector<std::string> custom_english_words_;
    std::string last_exe_;
    std::string composition_utf8_;
    std::u16string displayed_utf16_;
    std::string typed_context_utf8_;
    std::vector<TsfCandidate> candidates_;
    std::size_t selected_candidate_ = 0;
    bool did_cycle_selection_ = false;
    bool last_was_space_ = false;
};

} // namespace vitek::tsf_host

#endif // VITEK_TSF_ADAPTER_HPP
