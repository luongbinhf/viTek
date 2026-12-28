#include "tsf_guids.hpp"
#include "tsf_settings_store.hpp"
#include "vitek_core.h"

#include <windows.h>
#include <commctrl.h>
#include <commdlg.h>
#include <dwmapi.h>
#include <shlobj.h>

#include <array>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif
#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif
#ifndef DWMSBT_MAINWINDOW
#define DWMSBT_MAINWINDOW 2
#endif

namespace {

using vitek::tsf_host::SuggestionAcceptMode;
using vitek::tsf_host::TsfConfig;
using vitek::tsf_host::TsfSettingsStore;
using vitek::tsf_host::VitekTsfAdapter;

enum CtrlId : int {
    IDC_METHOD_COMBO = 101,
    IDC_TONE_COMBO = 102,
    IDC_SPELL_CHECK = 103,
    IDC_RESTORE_INVALID = 104,
    IDC_KEEP_ENGLISH = 105,
    IDC_SMART_TYPO = 106,
    IDC_SMART_PUNCT = 107,
    IDC_SHOW_SUGGESTIONS = 108,
    IDC_ACCEPT_KEY_COMBO = 109,
    IDC_PACK_TECH = 120,
    IDC_PACK_FINANCE = 121,
    IDC_PACK_LEGAL = 122,
    IDC_PACK_MEDICAL = 123,
    IDC_SYNC_DIR_EDIT = 140,
    IDC_SYNC_BROWSE = 141,
    IDC_SYNC_PASS_EDIT = 142,
    IDC_SYNC_NOW = 143,
    IDC_EXPORT_BACKUP = 150,
    IDC_IMPORT_BACKUP = 151,
    IDC_SAVE_BTN = 160,
    IDC_STATUS_TEXT = 170,
};

struct AppState {
    VitekTsfAdapter adapter;
    TsfSettingsStore store;
    HFONT font = nullptr;
    HFONT title_font = nullptr;
    HWND status_label = nullptr;
};

std::wstring to_wide(const std::string &utf8) {
    const std::u16string u16 = vitek::tsf_host::utf8_to_utf16(utf8);
    return std::wstring(reinterpret_cast<const wchar_t *>(u16.data()), u16.size());
}

std::string to_utf8(const std::wstring &w) {
    return vitek::tsf_host::utf16_to_utf8(
        std::u16string_view(reinterpret_cast<const char16_t *>(w.data()), w.size())
    );
}

std::string get_window_text_utf8(HWND hwnd) {
    const int len = GetWindowTextLengthW(hwnd);
    if (len <= 0) return {};
    std::wstring buf(static_cast<std::size_t>(len) + 1, L'\0');
    GetWindowTextW(hwnd, buf.data(), len + 1);
    buf.resize(static_cast<std::size_t>(len));
    return to_utf8(buf);
}

std::string default_settings_path() {
    std::array<wchar_t, MAX_PATH> appdata{};
    const DWORD len = GetEnvironmentVariableW(L"APPDATA", appdata.data(), static_cast<DWORD>(appdata.size()));
    if (len == 0 || len >= appdata.size()) return {};
    std::wstring p(appdata.data(), len);
    p.append(L"\\viTek\\settings.vitekbackup");
    return to_utf8(p);
}

bool is_tsf_registered() {
    std::array<wchar_t, 64> guid{};
    StringFromGUID2(CLSID_VitekTextService, guid.data(), static_cast<int>(guid.size()));
    const std::wstring key = std::wstring(L"CLSID\\") + guid.data();
    HKEY hkey = nullptr;
    if (RegOpenKeyExW(HKEY_CLASSES_ROOT, key.c_str(), 0, KEY_READ, &hkey) == ERROR_SUCCESS) {
        RegCloseKey(hkey);
        return true;
    }
    return false;
}

bool is_dark_mode() {
    DWORD val = 1;
    DWORD size = sizeof(val);
    HKEY key = nullptr;
    if (RegOpenKeyExW(
            HKEY_CURRENT_USER,
            L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
            0, KEY_READ, &key
        ) == ERROR_SUCCESS) {
        (void)RegQueryValueExW(key, L"AppsUseLightTheme", nullptr, nullptr, reinterpret_cast<LPBYTE>(&val), &size);
        RegCloseKey(key);
    }
    return val == 0;
}

bool has_pack(const std::string &csv, const std::string &id) {
    std::size_t pos = 0;
    while (pos < csv.size()) {
        std::size_t comma = csv.find(',', pos);
        if (comma == std::string::npos) comma = csv.size();
        if (csv.substr(pos, comma - pos) == id) return true;
        pos = comma + 1;
    }
    return false;
}

void set_status(AppState *st, const std::wstring &msg) {
    if (st != nullptr && st->status_label != nullptr) {
        SetWindowTextW(st->status_label, msg.c_str());
    }
}

void apply_ui_from_config(HWND hwnd, const TsfConfig &cfg) {
    const int method_idx = cfg.automatically_detects_method ? 0 : (cfg.input_method == VITEK_INPUT_VNI ? 2 : 1);
    SendDlgItemMessageW(hwnd, IDC_METHOD_COMBO, CB_SETCURSEL, method_idx, 0);
    SendDlgItemMessageW(hwnd, IDC_TONE_COMBO, CB_SETCURSEL, cfg.tone_style == VITEK_TONE_TRADITIONAL ? 1 : 0, 0);
    CheckDlgButton(hwnd, IDC_SPELL_CHECK, cfg.spell_check ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_RESTORE_INVALID, cfg.restore_invalid_words ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_KEEP_ENGLISH, cfg.keep_english_words ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_SMART_TYPO, cfg.smart_typo_recovery ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_SMART_PUNCT, cfg.smart_punctuation ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_SHOW_SUGGESTIONS, cfg.show_suggestions ? BST_CHECKED : BST_UNCHECKED);
    int accept_idx = 0;
    if (cfg.suggestion_accept_mode == SuggestionAcceptMode::TabOrSpace) accept_idx = 1;
    else if (cfg.suggestion_accept_mode == SuggestionAcceptMode::AltSpace) accept_idx = 2;
    SendDlgItemMessageW(hwnd, IDC_ACCEPT_KEY_COMBO, CB_SETCURSEL, accept_idx, 0);

    CheckDlgButton(hwnd, IDC_PACK_TECH, has_pack(cfg.vocabulary_packs_csv, "tech") ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_PACK_FINANCE, has_pack(cfg.vocabulary_packs_csv, "finance") ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_PACK_LEGAL, has_pack(cfg.vocabulary_packs_csv, "legal") ? BST_CHECKED : BST_UNCHECKED);
    CheckDlgButton(hwnd, IDC_PACK_MEDICAL, has_pack(cfg.vocabulary_packs_csv, "medical") ? BST_CHECKED : BST_UNCHECKED);
}

void read_config_from_ui(HWND hwnd, AppState *st) {
    TsfConfig cfg = st->adapter.config();
    const LRESULT m = SendDlgItemMessageW(hwnd, IDC_METHOD_COMBO, CB_GETCURSEL, 0, 0);
    if (m == 0) {
        cfg.automatically_detects_method = true;
        cfg.input_method = VITEK_INPUT_TELEX;
    } else if (m == 2) {
        cfg.automatically_detects_method = false;
        cfg.input_method = VITEK_INPUT_VNI;
    } else {
        cfg.automatically_detects_method = false;
        cfg.input_method = VITEK_INPUT_TELEX;
    }
    const LRESULT t = SendDlgItemMessageW(hwnd, IDC_TONE_COMBO, CB_GETCURSEL, 0, 0);
    cfg.tone_style = (t == 1) ? VITEK_TONE_TRADITIONAL : VITEK_TONE_MODERN;
    cfg.spell_check = (IsDlgButtonChecked(hwnd, IDC_SPELL_CHECK) == BST_CHECKED);
    cfg.restore_invalid_words = (IsDlgButtonChecked(hwnd, IDC_RESTORE_INVALID) == BST_CHECKED);
    cfg.keep_english_words = (IsDlgButtonChecked(hwnd, IDC_KEEP_ENGLISH) == BST_CHECKED);
    cfg.smart_typo_recovery = (IsDlgButtonChecked(hwnd, IDC_SMART_TYPO) == BST_CHECKED);
    cfg.smart_punctuation = (IsDlgButtonChecked(hwnd, IDC_SMART_PUNCT) == BST_CHECKED);
    cfg.double_space_period = cfg.smart_punctuation;
    cfg.show_suggestions = (IsDlgButtonChecked(hwnd, IDC_SHOW_SUGGESTIONS) == BST_CHECKED);

    const LRESULT a = SendDlgItemMessageW(hwnd, IDC_ACCEPT_KEY_COMBO, CB_GETCURSEL, 0, 0);
    if (a == 1) cfg.suggestion_accept_mode = SuggestionAcceptMode::TabOrSpace;
    else if (a == 2) cfg.suggestion_accept_mode = SuggestionAcceptMode::AltSpace;
    else cfg.suggestion_accept_mode = SuggestionAcceptMode::Tab;

    std::vector<std::string> packs;
    if (IsDlgButtonChecked(hwnd, IDC_PACK_TECH) == BST_CHECKED) packs.push_back("tech");
    if (IsDlgButtonChecked(hwnd, IDC_PACK_FINANCE) == BST_CHECKED) packs.push_back("finance");
    if (IsDlgButtonChecked(hwnd, IDC_PACK_LEGAL) == BST_CHECKED) packs.push_back("legal");
    if (IsDlgButtonChecked(hwnd, IDC_PACK_MEDICAL) == BST_CHECKED) packs.push_back("medical");
    cfg.vocabulary_packs_csv.clear();
    for (std::size_t i = 0; i < packs.size(); ++i) {
        if (i > 0) cfg.vocabulary_packs_csv.push_back(',');
        cfg.vocabulary_packs_csv.append(packs[i]);
    }
    st->adapter.set_config(cfg);
}

HWND add_ctrl(HWND parent, HFONT font, const wchar_t *cls, const wchar_t *text,
              DWORD style, int x, int y, int w, int h, int id = 0) {
    HWND c = CreateWindowExW(
        0, cls, text, WS_CHILD | WS_VISIBLE | style,
        x, y, w, h, parent,
        id == 0 ? nullptr : reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),
        GetModuleHandleW(nullptr), nullptr
    );
    SendMessageW(c, WM_SETFONT, reinterpret_cast<WPARAM>(font), TRUE);
    return c;
}

void build_controls(HWND hwnd, AppState *st) {
    const HFONT f = st->font;
    int y = 18;

    HWND hdr = add_ctrl(hwnd, st->title_font, L"STATIC", L"viTek — Cài đặt Bộ gõ Windows (TSF)", 0, 24, y, 520, 30);
    (void)hdr;
    y += 32;

    const std::wstring ver = L"Lõi Rust v" + to_wide(vitek_core_version()) +
        L" (ABI v" + std::to_wstring(vitek_core_abi_version()) + L")  •  TSF: " +
        (is_tsf_registered() ? L"Đã đăng ký" : L"Chưa đăng ký");
    add_ctrl(hwnd, f, L"STATIC", ver.c_str(), 0, 24, y, 520, 22);
    y += 32;

    add_ctrl(hwnd, f, L"STATIC", L"Kiểu gõ:", 0, 24, y + 3, 140, 22);
    HWND method = add_ctrl(hwnd, f, L"COMBOBOX", L"", CBS_DROPDOWNLIST | WS_VSCROLL, 170, y, 220, 120, IDC_METHOD_COMBO);
    SendMessageW(method, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Tự động Telex / VNI"));
    SendMessageW(method, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Telex"));
    SendMessageW(method, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"VNI"));
    y += 32;

    add_ctrl(hwnd, f, L"STATIC", L"Kiểu đặt dấu:", 0, 24, y + 3, 140, 22);
    HWND tone = add_ctrl(hwnd, f, L"COMBOBOX", L"", CBS_DROPDOWNLIST | WS_VSCROLL, 170, y, 220, 100, IDC_TONE_COMBO);
    SendMessageW(tone, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Kiểu mới (hoà, thuý)"));
    SendMessageW(tone, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Kiểu cũ (hòa, thúy)"));
    y += 36;

    add_ctrl(hwnd, f, L"BUTTON", L"Kiểm tra chính tả tiếng Việt", BS_AUTOCHECKBOX, 24, y, 250, 22, IDC_SPELL_CHECK);
    add_ctrl(hwnd, f, L"BUTTON", L"Khôi phục phím từ sai", BS_AUTOCHECKBOX, 290, y, 240, 22, IDC_RESTORE_INVALID);
    y += 26;
    add_ctrl(hwnd, f, L"BUTTON", L"Bảo vệ từ tiếng Anh", BS_AUTOCHECKBOX, 24, y, 250, 22, IDC_KEEP_ENGLISH);
    add_ctrl(hwnd, f, L"BUTTON", L"Sửa đảo phím >100 WPM", BS_AUTOCHECKBOX, 290, y, 240, 22, IDC_SMART_TYPO);
    y += 26;
    add_ctrl(hwnd, f, L"BUTTON", L"Dấu câu thông minh (2×Space)", BS_AUTOCHECKBOX, 24, y, 250, 22, IDC_SMART_PUNCT);
    add_ctrl(hwnd, f, L"BUTTON", L"Hiện gợi ý (không gạch chân)", BS_AUTOCHECKBOX, 290, y, 240, 22, IDC_SHOW_SUGGESTIONS);
    y += 32;

    add_ctrl(hwnd, f, L"STATIC", L"Phím nhận gợi ý:", 0, 24, y + 3, 140, 22);
    HWND acc = add_ctrl(hwnd, f, L"COMBOBOX", L"", CBS_DROPDOWNLIST | WS_VSCROLL, 170, y, 220, 120, IDC_ACCEPT_KEY_COMBO);
    SendMessageW(acc, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Tab"));
    SendMessageW(acc, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Tab hoặc Space"));
    SendMessageW(acc, CB_ADDSTRING, 0, reinterpret_cast<LPARAM>(L"Alt + Space"));
    y += 38;

    add_ctrl(hwnd, f, L"STATIC", L"Gói từ vựng chuyên ngành (tuỳ chọn):", 0, 24, y, 420, 20);
    y += 24;
    add_ctrl(hwnd, f, L"BUTTON", L"Công nghệ & DevOps (tech)", BS_AUTOCHECKBOX, 24, y, 240, 22, IDC_PACK_TECH);
    add_ctrl(hwnd, f, L"BUTTON", L"Tài chính & Kế toán (finance)", BS_AUTOCHECKBOX, 290, y, 240, 22, IDC_PACK_FINANCE);
    y += 26;
    add_ctrl(hwnd, f, L"BUTTON", L"Pháp lý & Hành chính (legal)", BS_AUTOCHECKBOX, 24, y, 240, 22, IDC_PACK_LEGAL);
    add_ctrl(hwnd, f, L"BUTTON", L"Y tế & Sức khoẻ (medical)", BS_AUTOCHECKBOX, 290, y, 240, 22, IDC_PACK_MEDICAL);
    y += 38;

    add_ctrl(hwnd, f, L"STATIC", L"Thư mục đồng bộ E2EE (.viteksync):", 0, 24, y, 300, 20);
    y += 22;
    add_ctrl(hwnd, f, L"EDIT", L"", WS_BORDER | ES_AUTOHSCROLL, 24, y, 405, 26, IDC_SYNC_DIR_EDIT);
    add_ctrl(hwnd, f, L"BUTTON", L"Chọn…", 0, 438, y, 90, 26, IDC_SYNC_BROWSE);
    y += 34;

    add_ctrl(hwnd, f, L"STATIC", L"Mật khẩu E2EE:", 0, 24, y + 3, 120, 20);
    add_ctrl(hwnd, f, L"EDIT", L"", WS_BORDER | ES_PASSWORD | ES_AUTOHSCROLL, 148, y, 281, 26, IDC_SYNC_PASS_EDIT);
    add_ctrl(hwnd, f, L"BUTTON", L"Đồng bộ", 0, 438, y, 90, 26, IDC_SYNC_NOW);
    y += 40;

    add_ctrl(hwnd, f, L"BUTTON", L"Xuất .vitekbackup…", 0, 24, y, 160, 32, IDC_EXPORT_BACKUP);
    add_ctrl(hwnd, f, L"BUTTON", L"Nhập & Gộp .vitekbackup…", 0, 194, y, 190, 32, IDC_IMPORT_BACKUP);
    add_ctrl(hwnd, f, L"BUTTON", L"Lưu cài đặt", BS_DEFPUSHBUTTON, 394, y, 134, 32, IDC_SAVE_BTN);
    y += 42;

    st->status_label = add_ctrl(hwnd, f, L"STATIC", L"Sẵn sàng. Tự động áp dụng cho các ứng dụng đang mở sau khi lưu.", 0, 24, y, 504, 24, IDC_STATUS_TEXT);
    apply_ui_from_config(hwnd, st->adapter.config());
}

void on_export_backup(HWND hwnd, AppState *st) {
    read_config_from_ui(hwnd, st);
    std::array<wchar_t, MAX_PATH> file{L"viTek-backup.vitekbackup"};
    OPENFILENAMEW ofn{};
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = hwnd;
    ofn.lpstrFilter = L"viTek Backup (*.vitekbackup;*.json)\0*.vitekbackup;*.json\0All Files\0*.*\0";
    ofn.lpstrFile = file.data();
    ofn.nMaxFile = static_cast<DWORD>(file.size());
    ofn.Flags = OFN_OVERWRITEPROMPT;
    if (!GetSaveFileNameW(&ofn)) return;
    const std::string json = st->adapter.export_backup_json(0);
    std::ofstream ofs(std::filesystem::path(file.data()), std::ios::binary | std::ios::trunc);
    if (!ofs.is_open()) {
        set_status(st, L"Không thể ghi tệp sao lưu.");
        return;
    }
    ofs.write(json.data(), static_cast<std::streamsize>(json.size()));
    set_status(st, L"Đã xuất tệp .vitekbackup thành công.");
}

void on_import_backup(HWND hwnd, AppState *st) {
    std::array<wchar_t, MAX_PATH> file{};
    OPENFILENAMEW ofn{};
    ofn.lStructSize = sizeof(ofn);
    ofn.hwndOwner = hwnd;
    ofn.lpstrFilter = L"viTek Backup (*.vitekbackup;*.json)\0*.vitekbackup;*.json\0All Files\0*.*\0";
    ofn.lpstrFile = file.data();
    ofn.nMaxFile = static_cast<DWORD>(file.size());
    ofn.Flags = OFN_FILEMUSTEXIST;
    if (!GetOpenFileNameW(&ofn)) return;
    std::ifstream ifs(std::filesystem::path(file.data()), std::ios::binary);
    if (!ifs.is_open()) {
        set_status(st, L"Không thể đọc tệp sao lưu.");
        return;
    }
    std::ostringstream oss;
    oss << ifs.rdbuf();
    if (!st->adapter.import_and_merge_backup_json(oss.str())) {
        set_status(st, L"Tệp .vitekbackup không hợp lệ.");
        return;
    }
    apply_ui_from_config(hwnd, st->adapter.config());
    (void)st->store.save_from_adapter(st->adapter, 0);
    set_status(st, L"Đã nhập & gộp tệp .vitekbackup thành công.");
}

void on_browse_sync_dir(HWND hwnd) {
    BROWSEINFOW bi{};
    bi.hwndOwner = hwnd;
    bi.lpszTitle = L"Chọn thư mục đồng bộ E2EE (.viteksync)";
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE;
    PIDLIST_ABSOLUTE pidl = SHBrowseForFolderW(&bi);
    if (pidl != nullptr) {
        std::array<wchar_t, MAX_PATH> path{};
        if (SHGetPathFromIDListW(pidl, path.data())) {
            SetDlgItemTextW(hwnd, IDC_SYNC_DIR_EDIT, path.data());
        }
        CoTaskMemFree(pidl);
    }
}

void on_sync_e2ee(HWND hwnd, AppState *st) {
    read_config_from_ui(hwnd, st);
    const std::string dir = get_window_text_utf8(GetDlgItem(hwnd, IDC_SYNC_DIR_EDIT));
    const std::string pass = get_window_text_utf8(GetDlgItem(hwnd, IDC_SYNC_PASS_EDIT));
    if (dir.empty() || pass.empty()) {
        set_status(st, L"Vui lòng chọn thư mục và nhập mật khẩu E2EE.");
        return;
    }
    if (!st->store.sync_encrypted_folder_and_save(st->adapter, dir, pass, 0, 0)) {
        set_status(st, L"Đồng bộ E2EE thất bại (kiểm tra mật khẩu hoặc tệp).");
        return;
    }
    apply_ui_from_config(hwnd, st->adapter.config());
    set_status(st, L"Đã đồng bộ mã hoá E2EE (.viteksync) thành công.");
}

LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    auto *st = reinterpret_cast<AppState *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    switch (msg) {
    case WM_NCCREATE: {
        auto *cs = reinterpret_cast<CREATESTRUCTW *>(lp);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
        return TRUE;
    }
    case WM_CREATE:
        st = reinterpret_cast<AppState *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        build_controls(hwnd, st);
        return 0;
    case WM_COMMAND:
        if (st == nullptr) break;
        switch (LOWORD(wp)) {
        case IDC_SAVE_BTN:
            read_config_from_ui(hwnd, st);
            if (st->store.save_from_adapter(st->adapter, 0)) {
                SendNotifyMessageW(HWND_BROADCAST, WM_SETTINGCHANGE, 0, reinterpret_cast<LPARAM>(L"viTek"));
                set_status(st, L"Đã lưu cài đặt vào %APPDATA%\\viTek\\settings.vitekbackup.");
            } else {
                set_status(st, L"Không thể lưu cài đặt.");
            }
            return 0;
        case IDC_EXPORT_BACKUP: on_export_backup(hwnd, st); return 0;
        case IDC_IMPORT_BACKUP: on_import_backup(hwnd, st); return 0;
        case IDC_SYNC_BROWSE: on_browse_sync_dir(hwnd); return 0;
        case IDC_SYNC_NOW: on_sync_e2ee(hwnd, st); return 0;
        default: break;
        }
        break;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    default:
        break;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int run_headless_check() {
    if (vitek_core_abi_version() != VITEK_CORE_ABI_VERSION) {
        return 2;
    }
    namespace fs = std::filesystem;
    const fs::path tmp = fs::temp_directory_path() / "vitek-settings-headless.vitekbackup";
    std::error_code ec;
    fs::remove(tmp, ec);
    TsfSettingsStore store(tmp.string());
    VitekTsfAdapter adapter;
    if (!store.save_from_adapter(adapter, 123)) {
        return 3;
    }
    VitekTsfAdapter reloaded;
    if (!store.load(reloaded)) {
        fs::remove(tmp, ec);
        return 4;
    }
    fs::remove(tmp, ec);
    return 0;
}

} // namespace

int WINAPI wWinMain(HINSTANCE hinst, HINSTANCE, PWSTR cmd_line, int show_cmd) {
    if (cmd_line != nullptr && wcsstr(cmd_line, L"--check-headless") != nullptr) {
        return run_headless_check();
    }

    INITCOMMONCONTROLSEX icc{sizeof(icc), ICC_STANDARD_CLASSES | ICC_WIN95_CLASSES};
    InitCommonControlsEx(&icc);
    (void)CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

    AppState state;
    state.store.set_path(default_settings_path());
    (void)state.store.load(state.adapter);
    state.font = CreateFontW(-14, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                             DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                             CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
    state.title_font = CreateFontW(-20, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
                                   DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                                   CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");

    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = wnd_proc;
    wc.hInstance = hinst;
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = L"viTekSettingsWindow";
    RegisterClassExW(&wc);

    HWND hwnd = CreateWindowExW(
        0,
        wc.lpszClassName,
        L"viTek — Cài đặt",
        WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX,
        CW_USEDEFAULT, CW_USEDEFAULT, 570, 565,
        nullptr, nullptr, hinst, &state
    );
    if (hwnd != nullptr) {
        const BOOL dark = is_dark_mode() ? TRUE : FALSE;
        (void)DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, sizeof(dark));
        const DWORD corner = DWMWCP_ROUND;
        (void)DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));
        const DWORD backdrop = DWMSBT_MAINWINDOW;
        (void)DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, &backdrop, sizeof(backdrop));
        ShowWindow(hwnd, show_cmd);
        UpdateWindow(hwnd);
    }

    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }

    DeleteObject(state.font);
    DeleteObject(state.title_font);
    CoUninitialize();
    return static_cast<int>(msg.wParam);
}
