#ifndef VITEK_TSF_CANDIDATE_OVERLAY_HPP
#define VITEK_TSF_CANDIDATE_OVERLAY_HPP

#include "vitek_tsf_adapter.hpp"

#include <windows.h>

#include <cstddef>
#include <string>
#include <vector>

namespace vitek::win {

/// Lightweight, non-activating Win32 floating candidate strip (`WS_EX_NOACTIVATE`)
/// with Windows 11 rounded corners and automatic Light/Dark theme detection.
class CandidateOverlay {
public:
    CandidateOverlay() = default;
    ~CandidateOverlay();

    CandidateOverlay(const CandidateOverlay &) = delete;
    CandidateOverlay &operator=(const CandidateOverlay &) = delete;

    void update(
        const std::vector<vitek::tsf_host::TsfCandidate> &candidates,
        std::size_t selected,
        const std::string &primary_badge,
        const RECT &anchor_rect
    );
    void hide();
    void destroy();

private:
    bool ensure_window();
    void paint(HDC hdc, const RECT &client);
    static bool is_light_theme();
    static LRESULT CALLBACK wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);

    HWND hwnd_ = nullptr;
    HFONT font_ = nullptr;
    HFONT badge_font_ = nullptr;
    std::vector<vitek::tsf_host::TsfCandidate> candidates_;
    std::size_t selected_ = 0;
    std::string primary_badge_;
    bool light_theme_ = true;
};

} // namespace vitek::win

#endif // VITEK_TSF_CANDIDATE_OVERLAY_HPP
