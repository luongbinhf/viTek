#ifndef VITEK_CORE_H
#define VITEK_CORE_H

#include <stdbool.h>
#include <stdint.h>

#if defined(_WIN32)
  #if defined(VITEK_CORE_BUILD)
    #define VITEK_API __declspec(dllexport)
  #else
    #define VITEK_API __declspec(dllimport)
  #endif
#elif defined(__GNUC__) || defined(__clang__)
  #define VITEK_API __attribute__((visibility("default")))
#else
  #define VITEK_API
#endif

#define VITEK_CORE_ABI_VERSION 1u

#ifdef __cplusplus
extern "C" {
#endif

typedef enum VitekInputMethod {
    VITEK_INPUT_TELEX = 0,
    VITEK_INPUT_VNI = 1
} VitekInputMethod;

typedef enum VitekToneStyle {
    VITEK_TONE_MODERN = 0,
    VITEK_TONE_TRADITIONAL = 1
} VitekToneStyle;

typedef enum VitekEventKind {
    VITEK_EVENT_CHARACTER = 0,
    VITEK_EVENT_BACKSPACE = 1,
    VITEK_EVENT_BOUNDARY = 2
} VitekEventKind;

typedef enum VitekCommandKind {
    VITEK_CMD_NONE = 0,
    VITEK_CMD_MARK = 1,
    VITEK_CMD_INSERT = 2,
    VITEK_CMD_MOVE_CARET_LEFT = 3
} VitekCommandKind;

typedef enum VitekLanguageHint {
    VITEK_LANG_HINT_AUTOMATIC = 0,
    VITEK_LANG_HINT_VIETNAMESE = 1,
    VITEK_LANG_HINT_ENGLISH = 2
} VitekLanguageHint;

typedef enum VitekCandidateSource {
    VITEK_CANDIDATE_DICTIONARY = 0,
    VITEK_CANDIDATE_PHRASE = 1,
    VITEK_CANDIDATE_IDENTIFIER = 2,
    VITEK_CANDIDATE_KEYWORD = 3,
    VITEK_CANDIDATE_SYSTEM = 4,
    VITEK_CANDIDATE_EMOJI = 5,
    VITEK_CANDIDATE_CALCULATION = 6,
    VITEK_CANDIDATE_CORRECTION = 7
} VitekCandidateSource;

typedef enum VitekConvertMode {
    VITEK_CONVERT_AUTO_TO_UNICODE = 0,
    VITEK_CONVERT_NFD_TO_NFC = 1,
    VITEK_CONVERT_STRIP_ACCENTS = 2,
    VITEK_CONVERT_VNI_WINDOWS = 3,
    VITEK_CONVERT_TCVN3 = 4,
    VITEK_CONVERT_UPPERCASE = 5,
    VITEK_CONVERT_LOWERCASE = 6,
    VITEK_CONVERT_TITLE_CASE = 7,
    VITEK_CONVERT_NORMALIZE_TEENCODE = 8,
    VITEK_CONVERT_AUTO_PUNCTUATE = 9,
    VITEK_CONVERT_RESTORE_DIACRITICS_OFFLINE = 10,
    VITEK_CONVERT_RETRO_CONVERT_TELEX_VNI = 11,
    VITEK_CONVERT_CLEAN_FORMATTING = 12,
    VITEK_CONVERT_MODERN_TONE_STYLE = 13,
    VITEK_CONVERT_TRADITIONAL_TONE_STYLE = 14,
    VITEK_CONVERT_URL_SLUG = 15,
    VITEK_CONVERT_NUMBER_TO_VIETNAMESE_WORDS = 16,
    VITEK_CONVERT_PROOFREAD_SPELLING = 17,
    VITEK_CONVERT_POLISH_VIETNAMESE = 18
} VitekConvertMode;

typedef struct VitekSessionHandle VitekSessionHandle;

typedef struct VitekOptions {
    uint32_t struct_size;
    uint32_t input_method;
    uint32_t tone_style;
    uint8_t  automatically_detects_method;
    uint8_t  spell_check;
    uint8_t  restore_invalid_words;
    uint8_t  standalone_w;
    uint8_t  bracket_vowels;
    uint8_t  quick_start_consonants;
    uint8_t  quick_end_consonants;
    uint8_t  keep_english_words;
    uint8_t  quick_telex_w;
    uint8_t  smart_typo_recovery;
    uint8_t  shortcuts_in_english_mode;
    uint8_t  auto_normalize_teencode;
} VitekOptions;

typedef struct VitekCommand {
    uint32_t    kind;
    const char *text_utf8;
    uint32_t    text_len;
    uint32_t    back_utf16;
    uint32_t    back_chars;
} VitekCommand;

typedef struct VitekCandidate {
    const char *text_utf8;
    uint32_t    text_len;
    const char *expected_suffix_utf8;
    uint32_t    expected_suffix_len;
    uint32_t    source;
    int32_t     score;
    int32_t     replacement_utf16_len;
    uint8_t     appends_space;
} VitekCandidate;

/* Version & Options */
VITEK_API uint32_t     vitek_core_abi_version(void);
VITEK_API const char  *vitek_core_version(void);
VITEK_API VitekOptions vitek_options_default(void);

/* Session Lifecycle */
VITEK_API VitekSessionHandle *vitek_session_create(const VitekOptions *options);
VITEK_API void vitek_session_destroy(VitekSessionHandle *handle);
VITEK_API void vitek_session_set_options(VitekSessionHandle *handle, const VitekOptions *options);
VITEK_API void vitek_session_set_context_hint(VitekSessionHandle *handle, uint32_t hint);
VITEK_API int32_t vitek_session_set_vietnamese(
    VitekSessionHandle *handle,
    bool enabled,
    VitekCommand *out_cmds,
    int32_t cmd_cap
);
VITEK_API bool vitek_session_is_vietnamese(const VitekSessionHandle *handle);
VITEK_API bool vitek_session_is_composing(const VitekSessionHandle *handle);

/* Dictionaries & Shortcuts */
VITEK_API int32_t vitek_session_set_shortcuts(
    VitekSessionHandle *handle,
    const char *const *abbrs,
    const char *const *exps,
    int32_t count
);
VITEK_API int32_t vitek_session_set_custom_english_words(
    VitekSessionHandle *handle,
    const char *const *words,
    int32_t count
);
/* Enables opt-in domain vocabulary packs via CSV IDs (e.g. "tech,finance,legal,medical").
 * Returns the active bitmask (tech=1, finance=2, legal=4, medical=8). */
VITEK_API uint32_t vitek_session_set_vocabulary_packs(
    VitekSessionHandle *handle,
    const char *pack_ids_csv
);

/* Keystroke & Editing Protocol
 * Returned `text_utf8` pointers remain valid until the next mutating call on the same handle.
 * Returns total command count (may exceed `cmd_cap` if caller buffer is too small).
 */
VITEK_API int32_t vitek_session_handle_key(
    VitekSessionHandle *handle,
    uint32_t unicode_scalar,
    uint32_t event_kind,
    bool *out_pass_through,
    VitekCommand *out_cmds,
    int32_t cmd_cap
);
VITEK_API int32_t vitek_session_restore_raw_keys(
    VitekSessionHandle *handle,
    VitekCommand *out_cmds,
    int32_t cmd_cap
);
VITEK_API int32_t vitek_session_flush(
    VitekSessionHandle *handle,
    VitekCommand *out_cmds,
    int32_t cmd_cap
);
VITEK_API void vitek_session_discard(VitekSessionHandle *handle);
VITEK_API bool vitek_session_resume(VitekSessionHandle *handle, const char *word_utf8);
VITEK_API int32_t vitek_session_composition(
    const VitekSessionHandle *handle,
    char *out_buf,
    int32_t buf_cap
);

/* Suggestions & Utilities */
VITEK_API int32_t vitek_session_suggest(
    VitekSessionHandle *handle,
    const char *context_utf8,
    const char *prefix_utf8,
    int32_t limit,
    VitekCandidate *out_candidates,
    int32_t cand_cap
);
VITEK_API int32_t vitek_session_suggest_ex(
    VitekSessionHandle *handle,
    const char *context_utf8,
    const char *prefix_utf8,
    int32_t limit,
    bool complete_phrases,
    VitekCandidate *out_candidates,
    int32_t cand_cap
);
VITEK_API int32_t vitek_convert_text(
    const char *text_utf8,
    uint32_t mode,
    char *out_buf,
    int32_t buf_cap
);
VITEK_API bool vitek_smart_should_capitalize(const char *before_utf8);
VITEK_API int32_t vitek_smart_double_space_punctuation(
    const char *clause_utf8,
    char *out_buf,
    int32_t buf_cap
);
VITEK_API bool vitek_smart_should_snap_left(uint32_t unicode_scalar, const char *before_utf8);
VITEK_API int32_t vitek_inline_calculate(
    const char *expr_utf8,
    char *out_buf,
    int32_t buf_cap
);

/* Cross-Platform `.vitekbackup` v1 Utilities
 * Validates, strips secrets/OTPs, and writes canonical `.vitekbackup` v1 JSON.
 * Returns required UTF-8 byte length (excluding NUL), or -1 if malformed / unsupported version.
 */
VITEK_API int32_t vitek_backup_validate_and_normalize(
    const char *json_utf8,
    char *out_buf,
    int32_t buf_cap
);
VITEK_API int32_t vitek_backup_merge(
    const char *local_json_utf8,
    const char *incoming_json_utf8,
    char *out_buf,
    int32_t buf_cap
);

/* Cross-Platform `.viteksync` v1 E2EE Envelope Utilities
 * Uses PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305 AEAD with OS CSPRNG salt/nonce.
 * `iterations == 0` uses the default (210000).
 * Returns required UTF-8 byte length (excluding NUL), or -1 on error / auth failure.
 */
VITEK_API int32_t vitek_backup_encrypt(
    const char *backup_json_utf8,
    const char *passphrase_utf8,
    uint32_t iterations,
    char *out_buf,
    int32_t buf_cap
);
VITEK_API int32_t vitek_backup_decrypt(
    const char *envelope_json_utf8,
    const char *passphrase_utf8,
    char *out_buf,
    int32_t buf_cap
);

#ifdef __cplusplus
}
#endif

#endif /* VITEK_CORE_H */
