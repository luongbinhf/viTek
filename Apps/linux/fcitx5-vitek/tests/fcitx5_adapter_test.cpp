#include "vitek_fcitx5_adapter.hpp"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>

using namespace vitek::fcitx5_host;

namespace {

#define VITEK_CHECK(cond)                                                               \
    do {                                                                                \
        if (!(cond)) {                                                                  \
            std::cerr << "FAIL " << __FILE__ << ":" << __LINE__ << ": " #cond << "\n"; \
            std::abort();                                                               \
        }                                                                               \
    } while (0)

KeyInput char_key(std::uint32_t scalar) {
    KeyInput k;
    k.unicode_scalar = scalar;
    if (scalar == ' ') {
        k.special = SpecialKey::Space;
    } else if (scalar >= '0' && scalar <= '9') {
        k.special = SpecialKey::Digit;
        k.digit_value = static_cast<int>(scalar - '0');
    }
    return k;
}

std::string type_ascii(VitekFcitx5Adapter &adapter, const std::string &keys, const FocusContext &focus) {
    std::string out;
    SurroundingSnapshot empty;
    for (unsigned char ch : keys) {
        const auto resp = adapter.handle_key(char_key(ch), focus, empty);
        if (resp.delete_surrounding_chars > 0) {
            for (std::uint32_t i = 0; i < resp.delete_surrounding_chars && !out.empty(); ++i) {
                while (!out.empty()) {
                    const auto b = static_cast<unsigned char>(out.back());
                    out.pop_back();
                    if ((b & 0xC0u) != 0x80u) break;
                }
            }
        }
        out.append(resp.commit_text);
        if (resp.pass_through) {
            out.push_back(static_cast<char>(ch));
        }
    }
    const auto tail = adapter.flush();
    out.append(tail.commit_text);
    return out;
}

void test_telex_and_vni_auto_detect() {
    VitekFcitx5Adapter adapter;
    FocusContext focus{.program = "gedit"};
    VITEK_CHECK(type_ascii(adapter, "Tooi yeeu tieengs Vieetj Nam ", focus) == "Tôi yêu tiếng Việt Nam ");
    VITEK_CHECK(type_ascii(adapter, "Tie6ng1 Vie65t ", focus) == "Tiếng Việt ");
}

void test_password_field_passthrough() {
    VitekFcitx5Adapter adapter;
    FocusContext focus{.program = "firefox", .is_password = true};
    VITEK_CHECK(type_ascii(adapter, "vieetj ", focus) == "vieetj ");
    VITEK_CHECK(!adapter.is_vietnamese());
    VITEK_CHECK(!adapter.has_candidates());
}

void test_terminal_auto_en_and_per_app_memory() {
    VitekFcitx5Adapter adapter;
    FocusContext kitty{.program = "kitty"};
    FocusContext alacritty{.program = "/usr/bin/alacritty"};
    FocusContext firefox{.program = "firefox"};
    FocusContext vscode{.program = "code"};

    VITEK_CHECK(!adapter.effective_vietnamese(kitty));
    VITEK_CHECK(!adapter.effective_vietnamese(alacritty));
    VITEK_CHECK(type_ascii(adapter, "vieetj ", kitty) == "vieetj ");

    VITEK_CHECK(adapter.effective_vietnamese(firefox));
    VITEK_CHECK(type_ascii(adapter, "vieetj ", firefox) == "việt ");

    // Toggle VS Code to EN; Firefox must stay VI.
    VITEK_CHECK(adapter.effective_vietnamese(vscode));
    auto tog = adapter.toggle_vietnamese(vscode);
    VITEK_CHECK(tog.status_changed);
    VITEK_CHECK(!adapter.effective_vietnamese(vscode));
    VITEK_CHECK(type_ascii(adapter, "vieetj ", vscode) == "vieetj ");
    VITEK_CHECK(adapter.effective_vietnamese(firefox));
    VITEK_CHECK(type_ascii(adapter, "vieetj ", firefox) == "việt ");
}

void test_escape_restores_raw_keys() {
    VitekFcitx5Adapter adapter;
    FocusContext focus{.program = "kate"};
    SurroundingSnapshot snap;
    for (char ch : std::string("vieetj")) {
        auto r = adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, snap);
        VITEK_CHECK(!r.pass_through);
    }
    VITEK_CHECK(adapter.current_preedit() == "việt");

    // If candidate bar is visible while composing with marks, first Esc dismisses bar (passes through? no, wait:
    // our policy lets Esc fall through to raw-key restore when composing with marks).
    KeyInput esc;
    esc.special = SpecialKey::Escape;
    auto r = adapter.handle_key(esc, focus, snap);
    VITEK_CHECK(!r.pass_through);
    VITEK_CHECK(r.commit_text == "vieetj");
    VITEK_CHECK(!adapter.is_composing());
}

void test_shortcuts_file_and_cursor_marker() {
    const auto parsed = parse_shortcut_file(
        "# comment\n"
        "; another comment\n"
        "ko\tkhông\n"
        "md:[{{cursor}}](url)\n"
        "\"hi\",\"Xin chào\\nBạn\"\n"
    );
    VITEK_CHECK(parsed.size() == 3);
    VITEK_CHECK(parsed[0].first == "ko" && parsed[0].second == "không");
    VITEK_CHECK(parsed[1].first == "md" && parsed[1].second == "[{{cursor}}](url)");
    VITEK_CHECK(parsed[2].first == "hi" && parsed[2].second == "Xin chào\nBạn");

    VitekFcitx5Adapter adapter;
    adapter.set_shortcuts(parsed);
    FocusContext focus{.program = "obsidian"};
    SurroundingSnapshot snap;
    (void)adapter.handle_key(char_key('m'), focus, snap);
    (void)adapter.handle_key(char_key('d'), focus, snap);
    const auto trigger = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(!trigger.pass_through);
    VITEK_CHECK(trigger.commit_text == "[](url) ");
    VITEK_CHECK(trigger.move_caret_left_chars == 7);
}

void test_suggestions_off_by_default() {
    VitekFcitx5Adapter adapter;
    VITEK_CHECK(!adapter.config().show_suggestions);
    FocusContext focus{.program = "gedit", .supports_surrounding = true};
    SurroundingSnapshot snap{.valid = true, .text_utf8 = "cơ sở dữ ", .cursor_cp = 9, .anchor_cp = 9};
    auto resp = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(resp.pass_through);
    VITEK_CHECK(!adapter.has_candidates());
}

void test_tab_accept_and_shift_tab_passthrough() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "gedit"};
    SurroundingSnapshot snap;
    snap.valid = true;
    snap.text_utf8 = "cơ sở dữ ";
    snap.cursor_cp = utf8_codepoint_count(snap.text_utf8);
    snap.anchor_cp = snap.cursor_cp;
    focus.supports_surrounding = true;

    // Seed candidates by completing a space after "cơ sở dữ".
    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());

    // Shift+Tab always passes through to host app (and clears the stale bar as a focus boundary).
    KeyInput shift_tab;
    shift_tab.special = SpecialKey::Tab;
    shift_tab.shift = true;
    VITEK_CHECK(adapter.handle_key(shift_tab, focus, snap).pass_through);
    VITEK_CHECK(!adapter.has_candidates());

    // Re-seed and verify plain Tab accepts #1 candidate ("liệu ").
    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());
    KeyInput tab;
    tab.special = SpecialKey::Tab;
    auto acc = adapter.handle_key(tab, focus, snap);
    VITEK_CHECK(!acc.pass_through);
    VITEK_CHECK(acc.commit_text == "liệu ");
    VITEK_CHECK(!adapter.has_candidates());
}

void test_cycling_ctrl_n_and_return_accept() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "gedit", .supports_surrounding = true};
    SurroundingSnapshot snap{.valid = true, .text_utf8 = "=45k*12", .cursor_cp = 7, .anchor_cp = 7};

    // Trigger suggestion refresh on '=' expression.
    (void)adapter.handle_key(char_key('2'), focus, snap);
    // Reset cleanly and test via direct inline calc surrounding:
    adapter.reset();
    std::string typed = "=45k*1";
    for (char ch : typed) {
        (void)adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, SurroundingSnapshot{});
    }
    auto last = adapter.handle_key(char_key('2'), focus, SurroundingSnapshot{});
    VITEK_CHECK(last.update_candidates);
    VITEK_CHECK(last.candidates.size() >= 2);
    VITEK_CHECK(last.candidates[0].text == "540.000");
    VITEK_CHECK(last.candidates[1].text == "Năm trăm bốn mươi nghìn");

    // Cycle to #2 via Ctrl+N, then accept with Return.
    KeyInput ctrl_n;
    ctrl_n.ctrl = true;
    ctrl_n.unicode_scalar = 'n';
    auto moved = adapter.handle_key(ctrl_n, focus, SurroundingSnapshot{});
    VITEK_CHECK(!moved.pass_through);
    VITEK_CHECK(moved.selected_candidate == 1);

    KeyInput ret;
    ret.special = SpecialKey::Return;
    auto acc = adapter.handle_key(ret, focus, SurroundingSnapshot{});
    VITEK_CHECK(!acc.pass_through);
    VITEK_CHECK(acc.commit_text == "Năm trăm bốn mươi nghìn");
}

void test_tab_or_space_policy() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    cfg.suggestion_accept_mode = SuggestionAcceptMode::TabOrSpace;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "gedit", .supports_surrounding = true};

    // Mid-word completion accepts on Space.
    for (char ch : std::string("ng")) {
        (void)adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, SurroundingSnapshot{});
    }
    VITEK_CHECK(adapter.has_candidates());
    auto sp = adapter.handle_key(char_key(' '), focus, SurroundingSnapshot{});
    VITEK_CHECK(!sp.pass_through);
    VITEK_CHECK(!sp.commit_text.empty());

    // Post-space next-word prediction does NOT hijack plain Space (double-space period fires instead).
    adapter.reset();
    SurroundingSnapshot snap{.valid = true, .text_utf8 = "cơ sở dữ ", .cursor_cp = utf8_codepoint_count("cơ sở dữ "), .anchor_cp = utf8_codepoint_count("cơ sở dữ ")};
    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());
    auto post_sp = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(post_sp.commit_text == ". " && post_sp.delete_surrounding_chars == 1);

    // And with double-space disabled, Space passes straight through to the host app.
    cfg.double_space_period = false;
    adapter.set_config(cfg);
    adapter.reset();
    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());
    auto raw_sp = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(raw_sp.pass_through);
}

void test_inline_emoji_shortcode_replace() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "discord", .supports_surrounding = true};
    SurroundingSnapshot empty;
    for (char ch : std::string(":cuoi")) {
        (void)adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, empty);
    }
    VITEK_CHECK(adapter.has_candidates());
    VITEK_CHECK(adapter.current_preedit().empty());
    KeyInput tab;
    tab.special = SpecialKey::Tab;
    auto acc = adapter.handle_key(tab, focus, empty);
    VITEK_CHECK(!acc.pass_through);
    VITEK_CHECK(acc.commit_text.find("😂") != std::string::npos);
    // ":" enters technical-token bypass so all 5 chars ":cuoi" were passed through to the app.
    VITEK_CHECK(acc.delete_surrounding_chars == 5);
}

void test_homophone_correction_surrounding_replace() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "libreoffice", .supports_surrounding = true};
    const std::string text = "chỉnh chu ";
    SurroundingSnapshot snap{
        .valid = true,
        .text_utf8 = text,
        .cursor_cp = utf8_codepoint_count(text),
        .anchor_cp = utf8_codepoint_count(text),
    };
    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());

    KeyInput alt1;
    alt1.alt = true;
    alt1.special = SpecialKey::Digit;
    alt1.digit_value = 1;
    auto acc = adapter.handle_key(alt1, focus, snap);
    VITEK_CHECK(!acc.pass_through);
    VITEK_CHECK(acc.delete_surrounding_chars == utf8_codepoint_count("chỉnh chu "));
    VITEK_CHECK(acc.commit_text == "chỉn chu ");
}

void test_smart_punctuation_snap_and_double_space() {
    VitekFcitx5Adapter adapter;
    FocusContext focus{.program = "gedit", .supports_surrounding = true};

    // Left snap: "chào bạn " + "," -> delete 1 space, commit ", "
    const std::string s1 = "chào bạn ";
    SurroundingSnapshot snap1{.valid = true, .text_utf8 = s1, .cursor_cp = utf8_codepoint_count(s1), .anchor_cp = utf8_codepoint_count(s1)};
    auto r1 = adapter.handle_key(char_key(','), focus, snap1);
    VITEK_CHECK(!r1.pass_through);
    VITEK_CHECK(r1.delete_surrounding_chars == 1);
    VITEK_CHECK(r1.commit_text == ", ");

    // Double space question: "bạn khỏe không" + " " + " " -> "? "
    adapter.reset();
    const std::string q_base = "bạn khỏe không";
    SurroundingSnapshot q0{.valid = true, .text_utf8 = q_base, .cursor_cp = utf8_codepoint_count(q_base), .anchor_cp = utf8_codepoint_count(q_base)};
    auto first_sp = adapter.handle_key(char_key(' '), focus, q0);
    VITEK_CHECK(first_sp.pass_through);

    const std::string q_sp = "bạn khỏe không ";
    SurroundingSnapshot q1{.valid = true, .text_utf8 = q_sp, .cursor_cp = utf8_codepoint_count(q_sp), .anchor_cp = utf8_codepoint_count(q_sp)};
    auto second_sp = adapter.handle_key(char_key(' '), focus, q1);
    VITEK_CHECK(!second_sp.pass_through);
    VITEK_CHECK(second_sp.delete_surrounding_chars == 1);
    VITEK_CHECK(second_sp.commit_text == "? ");
}

void test_edit_previous_word_and_english_safety() {
    VitekFcitx5Adapter adapter;
    FocusContext focus{.program = "gedit", .supports_surrounding = true};

    // "viêt" + 'j' -> resume & replace 4 codepoints with preedit "việt"
    SurroundingSnapshot s_vi{.valid = true, .text_utf8 = "viêt", .cursor_cp = 4, .anchor_cp = 4};
    auto r_vi = adapter.handle_key(char_key('j'), focus, s_vi);
    VITEK_CHECK(!r_vi.pass_through);
    VITEK_CHECK(r_vi.delete_surrounding_chars == 4);
    VITEK_CHECK(r_vi.set_preedit.has_value() && *r_vi.set_preedit == "việt");

    // "test" + 's' -> English word must NOT be mangled.
    adapter.reset();
    SurroundingSnapshot s_en{.valid = true, .text_utf8 = "test", .cursor_cp = 4, .anchor_cp = 4};
    auto r_en = adapter.handle_key(char_key('s'), focus, s_en);
    VITEK_CHECK(r_en.delete_surrounding_chars == 0);
}

void test_word_list_file_parser() {
    const auto words = parse_word_list_file("# custom\n  vitek \n\nfastlane\n");
    VITEK_CHECK(words.size() == 2);
    VITEK_CHECK(words[0] == "vitek" && words[1] == "fastlane");
}

void test_complete_phrases_and_calm_suppression() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "gedit", .supports_surrounding = true};

    const std::string ctx = "cơ sở ";
    SurroundingSnapshot snap{.valid = true, .text_utf8 = ctx, .cursor_cp = utf8_codepoint_count(ctx), .anchor_cp = utf8_codepoint_count(ctx)};
    auto r = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(r.update_candidates);
    bool found = false;
    for (const auto &c : r.candidates) {
        if (c.text == "dữ liệu") found = true;
    }
    VITEK_CHECK(found);
}

void test_backup_export_and_merge_roundtrip() {
    VitekFcitx5Adapter adapter;
    adapter.set_shortcuts({{"ko", "không"}, {"old", "cũ"}});
    adapter.set_custom_english_words({"vitek"});
    const std::string exported = adapter.export_backup_json(100);
    VITEK_CHECK(!exported.empty());
    VITEK_CHECK(exported.find("\"ko\": \"không\"") != std::string::npos);

    const std::string incoming =
        "{\"formatVersion\":1,\"exportedAt\":200,"
        "\"settings\":{\"toneStyle\":\"traditional\",\"autoNormalizeTeencode\":\"1\"},"
        "\"shortcuts\":{\"brb\":\"be right back\"},"
        "\"customEnglishWords\":[\"rust\"],"
        "\"deletedShortcuts\":{\"old\":150}}";
    std::string merged;
    VITEK_CHECK(adapter.import_and_merge_backup_json(incoming, &merged));
    VITEK_CHECK(adapter.config().tone_style == VITEK_TONE_TRADITIONAL);
    VITEK_CHECK(adapter.config().auto_normalize_teencode);
    VITEK_CHECK(merged.find("\"old\": \"cũ\"") == std::string::npos);
    VITEK_CHECK(merged.find("\"deletedShortcuts\"") != std::string::npos);
    VITEK_CHECK(merged.find("\"brb\": \"be right back\"") != std::string::npos);
    VITEK_CHECK(merged.find("\"rust\"") != std::string::npos);
    VITEK_CHECK(!adapter.import_and_merge_backup_json("{\"formatVersion\":99}"));
}

void test_domain_vocabulary_packs_and_backup_sync() {
    auto cfg = AdapterConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekFcitx5Adapter adapter(cfg);
    FocusContext focus{.program = "gedit", .supports_surrounding = true};
    SurroundingSnapshot snap{.valid = true, .text_utf8 = "triển khai lên ", .cursor_cp = utf8_codepoint_count("triển khai lên "), .anchor_cp = utf8_codepoint_count("triển khai lên ")};

    // Pack off: specialist phrase is absent and "terraform " is mangled.
    auto off_r = adapter.handle_key(char_key(' '), focus, snap);
    bool found_off = false;
    for (const auto &c : off_r.candidates) {
        if (c.text == "production") found_off = true;
    }
    VITEK_CHECK(!found_off);
    VITEK_CHECK(type_ascii(adapter, "terraform ", focus) == "teraform ");

    // Enable tech,medical via .vitekbackup merge.
    const std::string incoming =
        "{\"formatVersion\":1,\"exportedAt\":300,"
        "\"settings\":{\"vocabularyPacks\":\"tech,medical\"}}";
    std::string merged;
    VITEK_CHECK(adapter.import_and_merge_backup_json(incoming, &merged));
    VITEK_CHECK(adapter.config().vocabulary_packs_csv == "tech,medical");
    VITEK_CHECK(merged.find("\"vocabularyPacks\": \"tech,medical\"") != std::string::npos);

    auto on_r = adapter.handle_key(char_key(' '), focus, snap);
    bool found_on = false;
    for (const auto &c : on_r.candidates) {
        if (c.text == "production") found_on = true;
    }
    VITEK_CHECK(found_on);
    VITEK_CHECK(type_ascii(adapter, "terraform arrhythmia ", focus) == "terraform arrhythmia ");
}

void test_e2ee_encrypted_folder_sync() {
    namespace fs = std::filesystem;
    const fs::path dir = fs::temp_directory_path() / "vitek-fcitx5-e2ee-test";
    std::error_code ec;
    fs::remove_all(dir, ec);

    VitekFcitx5Adapter a;
    a.set_shortcuts({{"ko", "không"}});
    a.set_custom_english_words({"linux"});
    std::string merged_a;
    VITEK_CHECK(a.sync_encrypted_folder(dir.string(), "fcitx-sync-pw", 100, 10000, &merged_a));
    const fs::path sync_file = dir / "viTek-sync.viteksync";
    VITEK_CHECK(fs::exists(sync_file));

    // Wrong passphrase must fail without overwriting remote file.
    VitekFcitx5Adapter bad;
    std::string before_bad;
    {
        std::ifstream ifs(sync_file);
        before_bad.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
    }
    VITEK_CHECK(!bad.sync_encrypted_folder(dir.string(), "wrong-pw", 200, 10000));
    std::string after_bad;
    {
        std::ifstream ifs(sync_file);
        after_bad.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
    }
    VITEK_CHECK(before_bad == after_bad);

    // Second node merges cleanly and receives shortcuts & words.
    VitekFcitx5Adapter b;
    b.set_shortcuts({{"dc", "được"}});
    std::string merged_b;
    VITEK_CHECK(b.sync_encrypted_folder(dir.string(), "fcitx-sync-pw", 200, 10000, &merged_b));
    VITEK_CHECK(merged_b.find("\"ko\": \"không\"") != std::string::npos);
    VITEK_CHECK(merged_b.find("\"dc\": \"được\"") != std::string::npos);
    VITEK_CHECK(merged_b.find("\"linux\"") != std::string::npos);

    fs::remove_all(dir, ec);
}

void test_e2ee_export_and_import_reject_tamper() {
    VitekFcitx5Adapter a;
    a.set_shortcuts({{"mn", "mọi người"}});
    const std::string env = a.export_encrypted_backup_json("pw-12345", 100, 10000);
    VITEK_CHECK(!env.empty());
    VITEK_CHECK(env.find("mọi người") == std::string::npos);
    VITEK_CHECK(!a.import_and_merge_encrypted_backup_json(env, "wrong"));
    const std::string tampered = env.substr(0, env.size() - 6) + "X\n}\n";
    VITEK_CHECK(!a.import_and_merge_encrypted_backup_json(tampered, "pw-12345"));
    VitekFcitx5Adapter b;
    std::string merged;
    VITEK_CHECK(b.import_and_merge_encrypted_backup_json(env, "pw-12345", &merged));
    VITEK_CHECK(merged.find("\"mn\": \"mọi người\"") != std::string::npos);
}

} // namespace

int main() {
    test_telex_and_vni_auto_detect();
    test_suggestions_off_by_default();
    test_password_field_passthrough();
    test_terminal_auto_en_and_per_app_memory();
    test_escape_restores_raw_keys();
    test_shortcuts_file_and_cursor_marker();
    test_tab_accept_and_shift_tab_passthrough();
    test_cycling_ctrl_n_and_return_accept();
    test_tab_or_space_policy();
    test_inline_emoji_shortcode_replace();
    test_homophone_correction_surrounding_replace();
    test_smart_punctuation_snap_and_double_space();
    test_edit_previous_word_and_english_safety();
    test_word_list_file_parser();
    test_complete_phrases_and_calm_suppression();
    test_backup_export_and_merge_roundtrip();
    test_domain_vocabulary_packs_and_backup_sync();
    test_e2ee_encrypted_folder_sync();
    test_e2ee_export_and_import_reject_tamper();

    std::cout << "PASS fcitx5_adapter_test (19/19 scenarios)\n";
    return 0;
}
