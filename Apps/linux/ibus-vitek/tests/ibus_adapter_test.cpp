#include "vitek_ibus_adapter.hpp"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>

#define VITEK_CHECK(cond)                                                                      \
    do {                                                                                       \
        if (!(cond)) {                                                                         \
            std::cerr << "FAIL line " << __LINE__ << ": " #cond << "\n";                       \
            std::exit(1);                                                                      \
        }                                                                                      \
    } while (0)

namespace {

using vitek::ibus_host::IbusConfig;
using vitek::ibus_host::IbusFocusContext;
using vitek::ibus_host::IbusKeyInput;
using vitek::ibus_host::IbusSpecialKey;
using vitek::ibus_host::IbusSurroundingSnapshot;
using vitek::ibus_host::SuggestionAcceptMode;
using vitek::ibus_host::VitekIbusAdapter;

IbusKeyInput char_key(std::uint32_t cp) {
    IbusKeyInput k;
    k.unicode_scalar = cp;
    k.special = (cp == ' ') ? IbusSpecialKey::Space : IbusSpecialKey::None;
    return k;
}

std::string type_ascii(
    VitekIbusAdapter &adapter,
    const std::string &keys,
    const IbusFocusContext &focus
) {
    std::string doc;
    std::string preedit;
    for (char ch : keys) {
        IbusSurroundingSnapshot snap;
        if (focus.supports_surrounding) {
            snap.valid = true;
            snap.text_utf8 = doc;
            snap.cursor_cp = vitek::ibus_host::utf8_codepoint_count(doc);
            snap.anchor_cp = snap.cursor_cp;
        }
        auto r = adapter.handle_key(char_key(static_cast<unsigned char>(ch)), focus, snap);
        if (r.delete_surrounding_chars > 0) {
            std::uint32_t rem = r.delete_surrounding_chars;
            while (rem > 0 && !doc.empty()) {
                auto b = static_cast<unsigned char>(doc.back());
                doc.pop_back();
                if ((b & 0xC0u) != 0x80u) --rem;
            }
        }
        if (!r.commit_text.empty()) {
            doc.append(r.commit_text);
        }
        if (r.set_preedit.has_value()) {
            preedit = *r.set_preedit;
        }
        if (r.pass_through) {
            doc.push_back(ch);
        }
    }
    auto fl = adapter.flush();
    if (!fl.commit_text.empty()) {
        doc.append(fl.commit_text);
    }
    return doc;
}

void test_telex_vni_auto_detect_direct_mode() {
    VitekIbusAdapter adapter;
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = true};
    VITEK_CHECK(type_ascii(adapter, "Tooi yeeu tieengs Vieetj Nam ", focus) == "Tôi yêu tiếng Việt Nam ");
    VITEK_CHECK(type_ascii(adapter, "Tie6ng1 Vie65t ", focus) == "Tiếng Việt ");
}

void test_no_underline_and_suggestions_off_by_default() {
    VitekIbusAdapter adapter;
    VITEK_CHECK(!adapter.config().use_preedit_underline);
    VITEK_CHECK(!adapter.config().show_suggestions);
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = false};
    IbusSurroundingSnapshot snap{};
    auto r = adapter.handle_key(char_key('v'), focus, snap);
    VITEK_CHECK(r.set_preedit.has_value() && !r.preedit_underlined);
    VITEK_CHECK(!r.update_candidates);
}

void test_password_pin_and_terminal_bypass() {
    VitekIbusAdapter adapter;
    IbusFocusContext pw{.program = "firefox", .is_password = true, .supports_surrounding = true};
    VITEK_CHECK(type_ascii(adapter, "vieetj ", pw) == "vieetj ");
    IbusFocusContext pin{.program = "gnome-control-center", .is_pin = true};
    VITEK_CHECK(type_ascii(adapter, "vie65t ", pin) == "vie65t ");
    IbusFocusContext term{.program = "gnome-terminal-server", .is_terminal = true};
    VITEK_CHECK(type_ascii(adapter, "tieengs ", term) == "tieengs ");
}

void test_per_app_mode_and_toggle() {
    VitekIbusAdapter adapter;
    IbusFocusContext gedit{.program = "gedit", .supports_surrounding = true};
    IbusFocusContext code{.program = "code", .supports_surrounding = true};
    auto t = adapter.toggle_vietnamese(code);
    VITEK_CHECK(!t.pass_through && t.status_changed);
    VITEK_CHECK(type_ascii(adapter, "vieetj ", code) == "vieetj ");
    VITEK_CHECK(type_ascii(adapter, "vieetj ", gedit) == "việt ");
}

void test_escape_restores_raw_keys() {
    VitekIbusAdapter adapter;
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = true};
    std::string doc;
    for (char ch : std::string("vieetj")) {
        IbusSurroundingSnapshot snap{.valid = true, .text_utf8 = doc, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(doc), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(doc)};
        auto r = adapter.handle_key(char_key(ch), focus, snap);
        if (r.delete_surrounding_chars > 0) {
            std::uint32_t rem = r.delete_surrounding_chars;
            while (rem > 0 && !doc.empty()) {
                auto b = static_cast<unsigned char>(doc.back());
                doc.pop_back();
                if ((b & 0xC0u) != 0x80u) --rem;
            }
        }
        doc.append(r.commit_text);
    }
    VITEK_CHECK(doc == "việt");
    IbusKeyInput esc;
    esc.special = IbusSpecialKey::Escape;
    IbusSurroundingSnapshot snap{.valid = true, .text_utf8 = doc, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(doc), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(doc)};
    auto re = adapter.handle_key(esc, focus, snap);
    VITEK_CHECK(!re.pass_through);
    if (re.delete_surrounding_chars > 0) {
        std::uint32_t rem = re.delete_surrounding_chars;
        while (rem > 0 && !doc.empty()) {
            auto b = static_cast<unsigned char>(doc.back());
            doc.pop_back();
            if ((b & 0xC0u) != 0x80u) --rem;
        }
    }
    doc.append(re.commit_text);
    VITEK_CHECK(doc == "vieetj");
}

void test_shortcut_with_cursor_marker() {
    VitekIbusAdapter adapter;
    adapter.set_shortcuts({{"md", "[{{cursor}}](url)"}});
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = true};
    IbusSurroundingSnapshot snap{};
    adapter.handle_key(char_key('m'), focus, snap);
    adapter.handle_key(char_key('d'), focus, snap);
    auto r = adapter.handle_key(char_key(' '), focus, snap);
    VITEK_CHECK(r.commit_text.find("[](url) ") != std::string::npos);
    VITEK_CHECK(r.move_caret_left_chars == 7);
}

void test_smart_punctuation_and_edit_previous_word() {
    VitekIbusAdapter adapter;
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = true};
    // Smart comma snap left
    std::string ctx = "chào bạn ";
    IbusSurroundingSnapshot snap{.valid = true, .text_utf8 = ctx, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(ctx), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(ctx)};
    auto r = adapter.handle_key(char_key(','), focus, snap);
    VITEK_CHECK(!r.pass_through && r.delete_surrounding_chars == 1 && r.commit_text == ", ");

    // Edit previous word on mark key
    std::string prev = "viêt";
    IbusSurroundingSnapshot psnap{.valid = true, .text_utf8 = prev, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(prev), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(prev)};
    auto rp = adapter.handle_key(char_key('j'), focus, psnap);
    VITEK_CHECK(!rp.pass_through);
    VITEK_CHECK(rp.delete_surrounding_chars >= 1 && !rp.commit_text.empty());
}

void test_suggestions_calc_emoji_and_tab_accept() {
    auto cfg = IbusConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekIbusAdapter adapter(cfg);
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = true};

    std::string ctx = "=45k*1";
    IbusSurroundingSnapshot snap{.valid = true, .text_utf8 = ctx, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(ctx), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(ctx)};
    auto r = adapter.handle_key(char_key('2'), focus, snap);
    VITEK_CHECK(r.update_candidates && r.candidates.size() >= 2);
    VITEK_CHECK(r.candidates[0].text == "540.000");

    IbusKeyInput tab;
    tab.special = IbusSpecialKey::Tab;
    std::string full_ctx = "=45k*12";
    IbusSurroundingSnapshot fsnap{.valid = true, .text_utf8 = full_ctx, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(full_ctx), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(full_ctx)};
    auto acc = adapter.handle_key(tab, focus, fsnap);
    VITEK_CHECK(!acc.pass_through && acc.commit_text == "540.000");
}

void test_complete_phrases_and_domain_packs() {
    auto cfg = IbusConfig::with_defaults();
    cfg.show_suggestions = true;
    VitekIbusAdapter adapter(cfg);
    IbusFocusContext focus{.program = "gedit", .supports_surrounding = true};

    std::string ctx = "triển khai lên ";
    IbusSurroundingSnapshot snap{.valid = true, .text_utf8 = ctx, .cursor_cp = vitek::ibus_host::utf8_codepoint_count(ctx), .anchor_cp = vitek::ibus_host::utf8_codepoint_count(ctx)};
    auto off = adapter.handle_key(char_key(' '), focus, snap);
    bool has_prod_off = false;
    for (const auto &c : off.candidates) if (c.text == "production") has_prod_off = true;
    VITEK_CHECK(!has_prod_off);
    VITEK_CHECK(type_ascii(adapter, "terraform ", focus) == "teraform ");

    cfg.vocabulary_packs_csv = "tech,finance";
    adapter.set_config(cfg);
    auto on = adapter.handle_key(char_key(' '), focus, snap);
    bool has_prod_on = false;
    for (const auto &c : on.candidates) if (c.text == "production") has_prod_on = true;
    VITEK_CHECK(has_prod_on);
    VITEK_CHECK(type_ascii(adapter, "terraform offshore ", focus) == "terraform offshore ");
}

void test_ini_config_parser() {
    const std::string ini =
        "# viTek IBus config\n"
        "InputMethod = vni\n"
        "ToneStyle = traditional\n"
        "ShowSuggestions = true\n"
        "SuggestionAcceptKey = TabOrSpace\n"
        "VocabularyPacks = tech,legal\n"
        "UsePreeditUnderline = false\n";
    auto cfg = vitek::ibus_host::parse_ibus_config_ini(ini);
    VITEK_CHECK(cfg.input_method == VITEK_INPUT_VNI);
    VITEK_CHECK(cfg.tone_style == VITEK_TONE_TRADITIONAL);
    VITEK_CHECK(cfg.show_suggestions);
    VITEK_CHECK(cfg.suggestion_accept_mode == SuggestionAcceptMode::TabOrSpace);
    VITEK_CHECK(cfg.vocabulary_packs_csv == "tech,legal");
    VITEK_CHECK(!cfg.use_preedit_underline);
}

void test_backup_and_e2ee_folder_sync() {
    namespace fs = std::filesystem;
    const fs::path dir = fs::temp_directory_path() / "vitek-ibus-e2ee-test";
    std::error_code ec;
    fs::remove_all(dir, ec);

    VitekIbusAdapter a;
    a.set_shortcuts({{"ko", "không"}});
    a.set_custom_english_words({"gnome"});
    std::string m1;
    VITEK_CHECK(a.sync_encrypted_folder(dir.string(), "ibus-pw-2026", 100, 10000, &m1));

    VitekIbusAdapter bad;
    VITEK_CHECK(!bad.sync_encrypted_folder(dir.string(), "wrong-pw", 200, 10000));

    VitekIbusAdapter b;
    b.set_shortcuts({{"dc", "được"}});
    std::string m2;
    VITEK_CHECK(b.sync_encrypted_folder(dir.string(), "ibus-pw-2026", 200, 10000, &m2));
    VITEK_CHECK(m2.find("\"ko\": \"không\"") != std::string::npos);
    VITEK_CHECK(m2.find("\"dc\": \"được\"") != std::string::npos);
    VITEK_CHECK(m2.find("\"gnome\"") != std::string::npos);

    fs::remove_all(dir, ec);
}

} // namespace

int main() {
    test_telex_vni_auto_detect_direct_mode();
    test_no_underline_and_suggestions_off_by_default();
    test_password_pin_and_terminal_bypass();
    test_per_app_mode_and_toggle();
    test_escape_restores_raw_keys();
    test_shortcut_with_cursor_marker();
    test_smart_punctuation_and_edit_previous_word();
    test_suggestions_calc_emoji_and_tab_accept();
    test_complete_phrases_and_domain_packs();
    test_ini_config_parser();
    test_backup_and_e2ee_folder_sync();

    std::cout << "PASS ibus_adapter_test (11/11 scenarios)\n";
    return 0;
}
