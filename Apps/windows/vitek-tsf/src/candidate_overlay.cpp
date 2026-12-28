#include "candidate_overlay.hpp"

#include <dwmapi.h>

#include <algorithm>
#include <array>

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif

namespace vitek::win {

namespace {

constexpr wchar_t kOverlayClassName[] = L"viTekCandidateOverlayClass";
bool g_class_registered = false;

std::wstring to_wstring_utf8(const std::string &utf8) {
    const std::u16string u16 = vitek::tsf_host::utf8_to_utf16(utf8);
    return std::wstring(reinterpret_cast<const wchar_t *>(u16.data()), u16.size());
}

} // namespace

CandidateOverlay::~CandidateOverlay() {
    destroy();
}

bool CandidateOverlay::is_light_theme() {
    DWORD val = 1;
    DWORD size = sizeof(val);
    HKEY key = nullptr;
    if (RegOpenKeyExW(
            HKEY_CURRENT_USER,
            L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
            0,
            KEY_READ,
            &key
        ) == ERROR_SUCCESS) {
        (void)RegQueryValueExW(key, L"AppsUseLightTheme", nullptr, nullptr, reinterpret_cast<LPBYTE>(&val), &size);
        RegCloseKey(key);
    }
    return val != 0;
}

bool CandidateOverlay::ensure_window() {
    if (hwnd_ != nullptr) {
        return true;
    }
    HINSTANCE hinst = GetModuleHandleW(nullptr);
    if (!g_class_registered) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = wnd_proc;
        wc.hInstance = hinst;
        wc.lpszClassName = kOverlayClassName;
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        if (RegisterClassExW(&wc) != 0 || GetLastError() == ERROR_CLASS_ALREADY_EXISTS) {
            g_class_registered = true;
        }
    }
    hwnd_ = CreateWindowExW(
        WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE,
        kOverlayClassName,
        L"",
        WS_POPUP,
        0, 0, 10, 10,
        nullptr,
        nullptr,
        hinst,
        this
    );
    if (hwnd_ == nullptr) {
        return false;
    }
    const DWORD corner = DWMWCP_ROUND;
    (void)DwmSetWindowAttribute(hwnd_, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));

    font_ = CreateFontW(-15, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                        DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                        CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
    badge_font_ = CreateFontW(-12, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
                              DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                              CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
    return true;
}

void CandidateOverlay::update(
    const std::vector<vitek::tsf_host::TsfCandidate> &candidates,
    std::size_t selected,
    const std::string &primary_badge,
    const RECT &anchor_rect
) {
    if (candidates.empty()) {
        hide();
        return;
    }
    if (!ensure_window()) {
        return;
    }
    light_theme_ = is_light_theme();
    candidates_ = candidates;
    selected_ = std::min(selected, candidates_.size() - 1);
    primary_badge_ = primary_badge;

    HDC hdc = GetDC(hwnd_);
    int total_w = 16;
    const int height = 38;
    HGDIOBJ old_font = SelectObject(hdc, font_);
    for (std::size_t i = 0; i < candidates_.size(); ++i) {
        std::wstring badge = (i == selected_ && !primary_badge_.empty())
            ? to_wstring_utf8(primary_badge_)
            : std::to_wstring(i + 1);
        std::wstring label = to_wstring_utf8(candidates_[i].text_utf8);
        SIZE sz_badge{};
        SIZE sz_text{};
        SelectObject(hdc, badge_font_);
        GetTextExtentPoint32W(hdc, badge.c_str(), static_cast<int>(badge.size()), &sz_badge);
        SelectObject(hdc, font_);
        GetTextExtentPoint32W(hdc, label.c_str(), static_cast<int>(label.size()), &sz_text);
        total_w += 22 + sz_badge.cx + sz_text.cx + 12;
    }
    SelectObject(hdc, old_font);
    ReleaseDC(hwnd_, hdc);

    total_w = std::clamp(total_w, 120, 960);

    POINT pt{anchor_rect.left, anchor_rect.bottom + 6};
    HMONITOR mon = MonitorFromPoint(pt, MONITOR_DEFAULTTONEAREST);
    MONITORINFO mi{};
    mi.cbSize = sizeof(mi);
    if (GetMonitorInfoW(mon, &mi)) {
        if (pt.x + total_w > mi.rcWork.right - 8) {
            pt.x = mi.rcWork.right - total_w - 8;
        }
        if (pt.x < mi.rcWork.left + 8) {
            pt.x = mi.rcWork.left + 8;
        }
        if (pt.y + height > mi.rcWork.bottom - 8) {
            pt.y = anchor_rect.top - height - 6;
        }
    }

    SetWindowPos(hwnd_, HWND_TOPMOST, pt.x, pt.y, total_w, height,
                 SWP_NOACTIVATE | SWP_SHOWWINDOW);
    InvalidateRect(hwnd_, nullptr, TRUE);
}

void CandidateOverlay::hide() {
    if (hwnd_ != nullptr && IsWindowVisible(hwnd_)) {
        ShowWindow(hwnd_, SW_HIDE);
    }
}

void CandidateOverlay::destroy() {
    if (hwnd_ != nullptr) {
        DestroyWindow(hwnd_);
        hwnd_ = nullptr;
    }
    if (font_ != nullptr) {
        DeleteObject(font_);
        font_ = nullptr;
    }
    if (badge_font_ != nullptr) {
        DeleteObject(badge_font_);
        badge_font_ = nullptr;
    }
}

void CandidateOverlay::paint(HDC hdc, const RECT &client) {
    const COLORREF bg = light_theme_ ? RGB(248, 250, 252) : RGB(28, 32, 40);
    const COLORREF border = light_theme_ ? RGB(214, 222, 232) : RGB(58, 66, 82);
    const COLORREF sel_bg = light_theme_ ? RGB(224, 240, 255) : RGB(36, 82, 130);
    const COLORREF fg = light_theme_ ? RGB(17, 24, 39) : RGB(243, 246, 250);
    const COLORREF badge_fg = light_theme_ ? RGB(2, 106, 198) : RGB(125, 211, 252);

    HBRUSH bg_brush = CreateSolidBrush(bg);
    FillRect(hdc, &client, bg_brush);
    DeleteObject(bg_brush);

    HPEN border_pen = CreatePen(PS_SOLID, 1, border);
    HGDIOBJ old_pen = SelectObject(hdc, border_pen);
    HGDIOBJ old_brush = SelectObject(hdc, GetStockObject(NULL_BRUSH));
    RoundRect(hdc, client.left, client.top, client.right, client.bottom, 10, 10);
    SelectObject(hdc, old_brush);
    SelectObject(hdc, old_pen);
    DeleteObject(border_pen);

    SetBkMode(hdc, TRANSPARENT);
    int x = 8;
    for (std::size_t i = 0; i < candidates_.size(); ++i) {
        const bool is_sel = (i == selected_);
        std::wstring badge = (is_sel && !primary_badge_.empty())
            ? to_wstring_utf8(primary_badge_)
            : std::to_wstring(i + 1);
        std::wstring label = to_wstring_utf8(candidates_[i].text_utf8);

        SIZE sz_b{};
        SIZE sz_t{};
        SelectObject(hdc, badge_font_);
        GetTextExtentPoint32W(hdc, badge.c_str(), static_cast<int>(badge.size()), &sz_b);
        SelectObject(hdc, font_);
        GetTextExtentPoint32W(hdc, label.c_str(), static_cast<int>(label.size()), &sz_t);

        const int pill_w = 18 + sz_b.cx + sz_t.cx + 8;
        RECT pill{x, 5, x + pill_w, client.bottom - 5};
        if (is_sel) {
            HBRUSH sb = CreateSolidBrush(sel_bg);
            HPEN sp = CreatePen(PS_SOLID, 1, sel_bg);
            HGDIOBJ op = SelectObject(hdc, sp);
            HGDIOBJ ob = SelectObject(hdc, sb);
            RoundRect(hdc, pill.left, pill.top, pill.right, pill.bottom, 8, 8);
            SelectObject(hdc, ob);
            SelectObject(hdc, op);
            DeleteObject(sp);
            DeleteObject(sb);
        }

        SelectObject(hdc, badge_font_);
        SetTextColor(hdc, badge_fg);
        RECT rb{x + 7, pill.top, x + 7 + sz_b.cx, pill.bottom};
        DrawTextW(hdc, badge.c_str(), static_cast<int>(badge.size()), &rb, DT_SINGLELINE | DT_VCENTER);

        SelectObject(hdc, font_);
        SetTextColor(hdc, fg);
        RECT rt{x + 12 + sz_b.cx, pill.top, pill.right - 6, pill.bottom};
        DrawTextW(hdc, label.c_str(), static_cast<int>(label.size()), &rt, DT_SINGLELINE | DT_VCENTER);

        x += pill_w + 6;
    }
}

LRESULT CALLBACK CandidateOverlay::wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    auto *self = reinterpret_cast<CandidateOverlay *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_NCCREATE) {
        auto *cs = reinterpret_cast<CREATESTRUCTW *>(lp);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
        return TRUE;
    }
    if (msg == WM_PAINT && self != nullptr) {
        PAINTSTRUCT ps{};
        HDC hdc = BeginPaint(hwnd, &ps);
        RECT rc{};
        GetClientRect(hwnd, &rc);
        self->paint(hdc, rc);
        EndPaint(hwnd, &ps);
        return 0;
    }
    if (msg == WM_MOUSEACTIVATE) {
        return MA_NOACTIVATE;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

} // namespace vitek::win
