#include "vitek_tsf_adapter.hpp"
#include "tsf_settings_store.hpp"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>

using namespace vitek::tsf_host;

namespace {

#define VITEK_CHECK(cond)                                                               \
    do {                                                                                \
        if (!(cond)) {                                                                  \
            std::cerr << "FAIL " << __FILE__ << ":" << __LINE__ << ": " #cond << "\n"; \
            std::abort();                                                               \
        }                                                                               \
    } while (0)

TsfKeyInput char_key(std::uint32_t scalar) {
    TsfKeyInput k;
    k.unicode_scalar = scalar;
    if (scalar == ' ') {
        k.special = TsfSpecialKey::Space;
    } else if (scalar >= '0' && scalar <= '9') {
        k.special = TsfSpecialKey::Digit;
        k.digit_value = static_cast<int>(scalar - '0');
    }
    return k;
}

std::u16string type_ascii(VitekTsfAdapter &adapter, const std::string &keys, const WindowsFocusContext &focus) {
    std::u16string out;
    TsfSurroundingSnapshot empty;
    for (unsigned char ch : keys) {
        const auto plan = adapter.handle_key(char_key(ch), focus, empty);
        if (plan.delete_before_caret_utf16 > 0 && plan.delete_before_caret_utf16 <= out.size()) {
            out.erase(out.size() - plan.delete_before_caret_utf16);
        }
        out.append(plan.commit_utf16);
        if (!plan.eat_key) {
            out.push_back(static_cast<char16_t>(ch));
        }
    }
    out.append(adapter.flush().commit_utf16);
    return out;
}

void test_utf16_surrogate_pair_roundtrip() {
    const std::string emoji_utf8 = "Xin chào 😂 Việt Nam";
    const std::u16string u16 = utf8_to_utf16(emoji_utf8);
    // "😂" = 2 UTF-16 code units (surrogate pair)
    VITEK_CHECK(utf16_code_unit_count("😂") == 2);
    VITEK_CHECK(utf16_to_utf8(u16) == emoji_utf8);
}

void test_telex_and_vni_auto_detect() {
    VitekTsfAdapter adapter;
    WindowsFocusContext focus{.exe_name = "notepad.exe"};
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "Tooi yeeu tieengs Vieetj Nam ", focus)) == "Tôi yêu tiếng Việt Nam ");
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "Tie6ng1 Vie65t ", focus)) == "Tiếng Việt ");
}

void test_password_and_readonly_bypass() {
    VitekTsfAdapter adapter;
    WindowsFocusContext pwd{.exe_name = "msedge.exe", .is_password = true};
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "vieetj ", pwd)) == "vieetj ");
    VITEK_CHECK(!adapter.is_vietnamese());

    WindowsFocusContext ro{.exe_name = "notepad.exe", .is_read_only = true};
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "vieetj ", ro)) == "vieetj ");
}

void test_terminal_auto_en_and_per_app_memory() {
    VitekTsfAdapter adapter;
    WindowsFocusContext wt{.exe_name = "C:\\Windows\\WindowsTerminal.exe"};
    WindowsFocusContext pwsh{.exe_name = "pwsh.exe"};
    WindowsFocusContext word{.exe_name = "WINWORD.EXE"};
    WindowsFocusContext vscode{.exe_name = "Code.exe"};

    VITEK_CHECK(!adapter.effective_vietnamese(wt));
    VITEK_CHECK(!adapter.effective_vietnamese(pwsh));
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "vieetj ", wt)) == "vieetj ");

    VITEK_CHECK(adapter.effective_vietnamese(word));
    auto tog = adapter.toggle_vietnamese(vscode);
    VITEK_CHECK(tog.status_changed);
    VITEK_CHECK(!adapter.effective_vietnamese(vscode));
    VITEK_CHECK(adapter.effective_vietnamese(word));
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "vieetj ", vscode)) == "vieetj ");
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "vieetj ", word)) == "việt ");
}

void test_escape_restores_raw_keys() {
    VitekTsfAdapter adapter;
    WindowsFocusContext focus{.exe_name = "notepad.exe"};
    for (char ch : std::string("vieetj")) {
        auto p = adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, TsfSurroundingSnapshot{});
        VITEK_CHECK(p.eat_key);
        VITEK_CHECK(!p.update_composition_utf16.has_value());
    }
    VITEK_CHECK(adapter.current_composition_utf8() == "việt");

    TsfKeyInput esc;
    esc.special = TsfSpecialKey::Escape;
    auto p = adapter.handle_key(esc, focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(p.eat_key && !p.update_composition_utf16.has_value());
    // Minimal diff: "việt" -> "vieetj" preserves common prefix "vi" (2 UTF-16 units).
    VITEK_CHECK(p.delete_before_caret_utf16 == 2);
    VITEK_CHECK(utf16_to_utf8(p.commit_utf16) == "eetj");
}

void test_default_zero_underline_and_no_suggestions() {
    VitekTsfAdapter adapter;
    VITEK_CHECK(!adapter.config().use_composition_underline);
    VITEK_CHECK(!adapter.config().show_suggestions);
    WindowsFocusContext focus{.exe_name = "notepad.exe"};
    std::u16string doc;
    for (unsigned char ch : std::string("Tooi yeeu tieengs Vieetj ")) {
        const auto plan = adapter.handle_key(char_key(ch), focus, TsfSurroundingSnapshot{});
        VITEK_CHECK(!plan.update_composition_utf16.has_value());
        VITEK_CHECK(!plan.end_composition);
        VITEK_CHECK(!adapter.has_candidates());
        if (plan.delete_before_caret_utf16 > 0 && plan.delete_before_caret_utf16 <= doc.size()) {
            doc.erase(doc.size() - plan.delete_before_caret_utf16);
        }
        doc.append(plan.commit_utf16);
        if (!plan.eat_key) {
            doc.push_back(static_cast<char16_t>(ch));
        }
    }
    VITEK_CHECK(utf16_to_utf8(doc) == "Tôi yêu tiếng Việt ");
}

void test_direct_committed_external_caret_move_safety() {
    VitekTsfAdapter adapter;
    WindowsFocusContext focus{.exe_name = "notepad.exe"};
    (void)adapter.handle_key(char_key('v'), focus, TsfSurroundingSnapshot{});
    (void)adapter.handle_key(char_key('i'), focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(adapter.is_composing());
    // Caret moved elsewhere: surrounding no longer ends with "vi"
    TsfSurroundingSnapshot moved{.valid = true, .before_caret_utf16 = utf8_to_utf16("other ")};
    auto p = adapter.handle_key(char_key('e'), focus, moved);
    VITEK_CHECK(p.delete_before_caret_utf16 == 0);
    VITEK_CHECK(utf16_to_utf8(p.commit_utf16) == "e");
}

void test_shortcut_cursor_utf16_backtrack() {
    VitekTsfAdapter adapter;
    adapter.set_shortcuts({{"md", "[{{cursor}}](url)"}});
    WindowsFocusContext focus{.exe_name = "obsidian.exe"};
    (void)adapter.handle_key(char_key('m'), focus, TsfSurroundingSnapshot{});
    (void)adapter.handle_key(char_key('d'), focus, TsfSurroundingSnapshot{});
    auto p = adapter.handle_key(char_key(' '), focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(p.eat_key);
    VITEK_CHECK(utf16_to_utf8(p.commit_utf16) == "[](url) ");
    VITEK_CHECK(p.move_caret_left_utf16 == 7);
}

void test_tab_accept_and_shift_tab_passthrough() {
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "winword.exe"};
    TsfSurroundingSnapshot snap{.valid = true, .before_caret_utf16 = utf8_to_utf16("cơ sở dữ ")};

    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());

    TsfKeyInput shift_tab;
    shift_tab.special = TsfSpecialKey::Tab;
    shift_tab.shift = true;
    VITEK_CHECK(!adapter.handle_key(shift_tab, focus, snap).eat_key);
    VITEK_CHECK(!adapter.has_candidates());

    (void)adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(adapter.has_candidates());
    TsfKeyInput tab;
    tab.special = TsfSpecialKey::Tab;
    auto acc = adapter.handle_key(tab, focus, snap);
    VITEK_CHECK(acc.eat_key);
    VITEK_CHECK(utf16_to_utf8(acc.commit_utf16) == "liệu ");
}

void test_inline_calculator_dual_output_and_cycle() {
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "excel.exe"};
    for (char ch : std::string("=45k*1")) {
        (void)adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, TsfSurroundingSnapshot{});
    }
    auto last = adapter.handle_key(char_key('2'), focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(last.update_candidates && last.candidates.size() >= 2);
    VITEK_CHECK(last.candidates[0].text_utf8 == "540.000");
    VITEK_CHECK(last.candidates[1].text_utf8 == "Năm trăm bốn mươi nghìn");

    TsfKeyInput ctrl_n;
    ctrl_n.ctrl = true;
    ctrl_n.unicode_scalar = 'n';
    auto moved = adapter.handle_key(ctrl_n, focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(moved.eat_key && moved.selected_candidate == 1);

    TsfKeyInput ret;
    ret.special = TsfSpecialKey::Return;
    auto acc = adapter.handle_key(ret, focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(acc.eat_key && acc.delete_before_caret_utf16 == 7);
    VITEK_CHECK(utf16_to_utf8(acc.commit_utf16) == "Năm trăm bốn mươi nghìn");
}

void test_tab_or_space_policy() {
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    cfg.suggestion_accept_mode = SuggestionAcceptMode::TabOrSpace;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "notepad.exe"};

    for (char ch : std::string("ng")) {
        (void)adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, TsfSurroundingSnapshot{});
    }
    auto sp = adapter.handle_key(char_key(' '), focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(sp.eat_key && !sp.commit_utf16.empty());

    adapter.reset();
    TsfSurroundingSnapshot snap{.valid = true, .before_caret_utf16 = utf8_to_utf16("cơ sở dữ ")};
    (void)adapter.handle_key(char_key(' '), focus, snap);
    auto sp2 = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(sp2.delete_before_caret_utf16 == 1 && utf16_to_utf8(sp2.commit_utf16) == ". ");
}

void test_inline_emoji_utf16_surrogate_replace() {
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "discord.exe"};
    for (char ch : std::string(":cuoi")) {
        (void)adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, TsfSurroundingSnapshot{});
    }
    VITEK_CHECK(adapter.has_candidates());
    TsfKeyInput tab;
    tab.special = TsfSpecialKey::Tab;
    auto acc = adapter.handle_key(tab, focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(acc.eat_key);
    VITEK_CHECK(acc.delete_before_caret_utf16 == 5); // ":cuoi"
    VITEK_CHECK(acc.commit_utf16.size() == 3);       // "😂" (2 UTF-16 units) + ' ' (1 unit)
}

void test_homophone_correction_utf16_replace() {
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "winword.exe"};
    const std::u16string before = utf8_to_utf16("chỉnh chu ");
    TsfSurroundingSnapshot snap{.valid = true, .before_caret_utf16 = before};
    (void)adapter.handle_key(char_key(' '), focus, snap);
    TsfKeyInput alt1;
    alt1.alt = true;
    alt1.special = TsfSpecialKey::Digit;
    alt1.digit_value = 1;
    auto acc = adapter.handle_key(alt1, focus, snap);
    VITEK_CHECK(acc.eat_key);
    VITEK_CHECK(acc.delete_before_caret_utf16 == before.size());
    VITEK_CHECK(utf16_to_utf8(acc.commit_utf16) == "chỉn chu ");
}

void test_smart_punctuation_and_edit_previous_word() {
    VitekTsfAdapter adapter;
    WindowsFocusContext focus{.exe_name = "notepad.exe"};
    TsfSurroundingSnapshot snap{.valid = true, .before_caret_utf16 = utf8_to_utf16("chào bạn ")};
    auto r = adapter.handle_key(char_key(','), focus, snap);
    VITEK_CHECK(r.eat_key && r.delete_before_caret_utf16 == 1 && utf16_to_utf8(r.commit_utf16) == ", ");

    adapter.reset();
    TsfSurroundingSnapshot s_vi{.valid = true, .before_caret_utf16 = utf8_to_utf16("viêt")};
    auto r_vi = adapter.handle_key(char_key('j'), focus, s_vi);
    VITEK_CHECK(r_vi.eat_key && !r_vi.update_composition_utf16.has_value());
    // Minimal diff: "viêt" -> "việt" keeps "vi", replaces only "êt" (2 UTF-16 units) with "ệt".
    VITEK_CHECK(r_vi.delete_before_caret_utf16 == 2);
    VITEK_CHECK(utf16_to_utf8(r_vi.commit_utf16) == "ệt");

    adapter.reset();
    TsfSurroundingSnapshot s_en{.valid = true, .before_caret_utf16 = utf8_to_utf16("test")};
    auto r_en = adapter.handle_key(char_key('s'), focus, s_en);
    VITEK_CHECK(r_en.delete_before_caret_utf16 == 0);
}

void test_composition_terminated_cleanup() {
    VitekTsfAdapter adapter;
    WindowsFocusContext focus{.exe_name = "chrome.exe"};
    (void)adapter.handle_key(char_key('v'), focus, TsfSurroundingSnapshot{});
    (void)adapter.handle_key(char_key('i'), focus, TsfSurroundingSnapshot{});
    VITEK_CHECK(adapter.is_composing());
    adapter.on_composition_terminated();
    VITEK_CHECK(!adapter.is_composing());
    VITEK_CHECK(!adapter.has_candidates());
}

void test_complete_phrases_opt_in() {
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "winword.exe"};
    TsfSurroundingSnapshot snap{.valid = true, .before_caret_utf16 = utf8_to_utf16("cơ sở ")};
    auto plan = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(plan.update_candidates);
    bool found = false;
    for (const auto &c : plan.candidates) {
        if (c.text_utf8 == "dữ liệu") found = true;
    }
    VITEK_CHECK(found);
}

void test_backup_export_and_merge_roundtrip() {
    VitekTsfAdapter adapter;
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
    auto cfg = TsfConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekTsfAdapter adapter(cfg);
    WindowsFocusContext focus{.exe_name = "winword.exe"};
    TsfSurroundingSnapshot snap{.valid = true, .before_caret_utf16 = utf8_to_utf16("bảng cân đối ")};

    auto off_plan = adapter.handle_key(char_key(' '), focus, snap);
    bool found_off = false;
    for (const auto &c : off_plan.candidates) {
        if (c.text_utf8 == "kế toán") found_off = true;
    }
    VITEK_CHECK(!found_off);
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "offshore ", focus)) == "ofshore ");

    const std::string incoming =
        "{\"formatVersion\":1,\"exportedAt\":300,"
        "\"settings\":{\"vocabularyPacks\":\"finance,legal\"}}";
    std::string merged;
    VITEK_CHECK(adapter.import_and_merge_backup_json(incoming, &merged));
    VITEK_CHECK(adapter.config().vocabulary_packs_csv == "finance,legal");
    VITEK_CHECK(merged.find("\"vocabularyPacks\": \"finance,legal\"") != std::string::npos);

    auto on_plan = adapter.handle_key(char_key(' '), focus, snap);
    bool found_on = false;
    for (const auto &c : on_plan.candidates) {
        if (c.text_utf8 == "kế toán") found_on = true;
    }
    VITEK_CHECK(found_on);
    VITEK_CHECK(utf16_to_utf8(type_ascii(adapter, "offshore affidavit ", focus)) == "offshore affidavit ");
}

void test_e2ee_encrypted_folder_sync() {
    namespace fs = std::filesystem;
    const fs::path dir = fs::temp_directory_path() / "vitek-tsf-e2ee-test";
    std::error_code ec;
    fs::remove_all(dir, ec);

    VitekTsfAdapter a;
    a.set_shortcuts({{"ko", "không"}});
    a.set_custom_english_words({"winui"});
    std::string merged_a;
    VITEK_CHECK(a.sync_encrypted_folder(dir.string(), "tsf-sync-pw", 100, 10000, &merged_a));
    const fs::path sync_file = dir / "viTek-sync.viteksync";
    VITEK_CHECK(fs::exists(sync_file));

    std::string before_bad;
    {
        std::ifstream ifs(sync_file);
        before_bad.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
    }
    VitekTsfAdapter bad;
    VITEK_CHECK(!bad.sync_encrypted_folder(dir.string(), "wrong-pw", 200, 10000));
    std::string after_bad;
    {
        std::ifstream ifs(sync_file);
        after_bad.assign(std::istreambuf_iterator<char>(ifs), std::istreambuf_iterator<char>());
    }
    VITEK_CHECK(before_bad == after_bad);

    VitekTsfAdapter b;
    b.set_shortcuts({{"dc", "được"}});
    std::string merged_b;
    VITEK_CHECK(b.sync_encrypted_folder(dir.string(), "tsf-sync-pw", 200, 10000, &merged_b));
    VITEK_CHECK(merged_b.find("\"ko\": \"không\"") != std::string::npos);
    VITEK_CHECK(merged_b.find("\"dc\": \"được\"") != std::string::npos);
    VITEK_CHECK(merged_b.find("\"winui\"") != std::string::npos);

    fs::remove_all(dir, ec);
}

void test_e2ee_export_and_settings_store_hot_reload() {
    namespace fs = std::filesystem;
    const fs::path dir = fs::temp_directory_path() / "vitek-tsf-store-test";
    std::error_code ec;
    fs::remove_all(dir, ec);
    fs::create_directories(dir, ec);
    const fs::path file = dir / "settings.vitekbackup";

    vitek::tsf_host::TsfSettingsStore store(file.string());
    VitekTsfAdapter a;
    auto cfg = a.config();
    cfg.tone_style = VITEK_TONE_TRADITIONAL;
    cfg.vocabulary_packs_csv = "tech,finance";
    a.set_config(cfg);
    a.set_shortcuts({{"ko", "không"}});
    VITEK_CHECK(store.save_from_adapter(a, 500));

    VitekTsfAdapter b;
    vitek::tsf_host::TsfSettingsStore reader_store(file.string());
    VITEK_CHECK(reader_store.load_if_changed(b));
    VITEK_CHECK(b.config().tone_style == VITEK_TONE_TRADITIONAL);
    VITEK_CHECK(b.config().vocabulary_packs_csv == "tech,finance");
    // Unchanged file must skip redundant reload.
    VITEK_CHECK(!reader_store.load_if_changed(b));

    fs::remove_all(dir, ec);
}

} // namespace

int main() {
    test_utf16_surrogate_pair_roundtrip();
    test_default_zero_underline_and_no_suggestions();
    test_direct_committed_external_caret_move_safety();
    test_telex_and_vni_auto_detect();
    test_password_and_readonly_bypass();
    test_terminal_auto_en_and_per_app_memory();
    test_escape_restores_raw_keys();
    test_shortcut_cursor_utf16_backtrack();
    test_tab_accept_and_shift_tab_passthrough();
    test_inline_calculator_dual_output_and_cycle();
    test_tab_or_space_policy();
    test_inline_emoji_utf16_surrogate_replace();
    test_homophone_correction_utf16_replace();
    test_smart_punctuation_and_edit_previous_word();
    test_composition_terminated_cleanup();
    test_complete_phrases_opt_in();
    test_backup_export_and_merge_roundtrip();
    test_domain_vocabulary_packs_and_backup_sync();
    test_e2ee_encrypted_folder_sync();
    test_e2ee_export_and_settings_store_hot_reload();

    std::cout << "PASS tsf_adapter_test (20/20 scenarios)\n";
    return 0;
}
