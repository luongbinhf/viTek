#include "tsf_text_service.hpp"

#include <ctffunc.h>

#include <array>
#include <string>

namespace vitek::win {

namespace {

// Windows SDK declares GUID_PROP_INPUTSCOPE extern without defining it in uuid.lib.
// {1713DD5A-68E7-4A5B-9AF6-592A595C778D}
constexpr GUID kGuidPropInputScope = {
    0x1713dd5a, 0x68e7, 0x4a5b, {0x9a, 0xf6, 0x59, 0x2a, 0x59, 0x5c, 0x77, 0x8d}
};

std::string current_process_exe() {
    std::array<wchar_t, MAX_PATH> buf{};
    const DWORD len = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
    if (len == 0) {
        return {};
    }
    const std::u16string_view u16(reinterpret_cast<const char16_t *>(buf.data()), len);
    return vitek::tsf_host::exe_basename_lower(vitek::tsf_host::utf16_to_utf8(u16));
}

std::string default_settings_file_path() {
    std::array<wchar_t, MAX_PATH> appdata{};
    const DWORD len = GetEnvironmentVariableW(L"APPDATA", appdata.data(), static_cast<DWORD>(appdata.size()));
    if (len == 0 || len >= appdata.size()) {
        return {};
    }
    std::wstring path(appdata.data(), len);
    path.append(L"\\viTek\\settings.vitekbackup");
    return vitek::tsf_host::utf16_to_utf8(std::u16string_view(reinterpret_cast<const char16_t *>(path.data()), path.size()));
}

class VitekQueryCaretRectSession final : public ITfEditSession {
public:
    VitekQueryCaretRectSession(ITfContext *ctx, RECT &out_rect, bool &out_ok)
        : ctx_(ctx), rect_(out_rect), ok_(out_ok) {
        ctx_->AddRef();
    }
    ~VitekQueryCaretRectSession() { ctx_->Release(); }

    STDMETHODIMP QueryInterface(REFIID riid, void **ppvObj) override {
        if (ppvObj == nullptr) return E_POINTER;
        *ppvObj = nullptr;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_ITfEditSession)) {
            *ppvObj = static_cast<ITfEditSession *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }
    STDMETHODIMP_(ULONG) AddRef() override { return static_cast<ULONG>(InterlockedIncrement(&ref_)); }
    STDMETHODIMP_(ULONG) Release() override {
        const ULONG r = static_cast<ULONG>(InterlockedDecrement(&ref_));
        if (r == 0) delete this;
        return r;
    }

    STDMETHODIMP DoEditSession(TfEditCookie ec) override {
        TF_SELECTION sel{};
        ULONG fetched = 0;
        if (FAILED(ctx_->GetSelection(ec, TF_DEFAULT_SELECTION, 1, &sel, &fetched)) || fetched == 0 || !sel.range) {
            return S_OK;
        }
        ITfContextView *view = nullptr;
        if (SUCCEEDED(ctx_->GetActiveView(&view)) && view != nullptr) {
            BOOL clipped = FALSE;
            if (SUCCEEDED(view->GetTextExt(ec, sel.range, &rect_, &clipped))) {
                ok_ = (rect_.right > rect_.left || rect_.bottom > rect_.top);
            }
            view->Release();
        }
        sel.range->Release();
        return S_OK;
    }

private:
    LONG ref_ = 1;
    ITfContext *ctx_;
    RECT &rect_;
    bool &ok_;
};

class VitekReadSnapshotSession final : public ITfEditSession {
public:
    VitekReadSnapshotSession(
        ITfContext *ctx,
        vitek::tsf_host::TsfSurroundingSnapshot &out_snap,
        bool &out_password,
        bool &out_read_only
    ) : ctx_(ctx), snap_(out_snap), is_password_(out_password), is_read_only_(out_read_only) {
        ctx_->AddRef();
    }

    ~VitekReadSnapshotSession() {
        ctx_->Release();
    }

    STDMETHODIMP QueryInterface(REFIID riid, void **ppvObj) override {
        if (ppvObj == nullptr) return E_POINTER;
        *ppvObj = nullptr;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_ITfEditSession)) {
            *ppvObj = static_cast<ITfEditSession *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }

    STDMETHODIMP_(ULONG) AddRef() override { return static_cast<ULONG>(InterlockedIncrement(&ref_)); }
    STDMETHODIMP_(ULONG) Release() override {
        const ULONG r = static_cast<ULONG>(InterlockedDecrement(&ref_));
        if (r == 0) delete this;
        return r;
    }

    STDMETHODIMP DoEditSession(TfEditCookie ec) override {
        TF_STATUS status{};
        if (SUCCEEDED(ctx_->GetStatus(&status))) {
            is_read_only_ = (status.dwDynamicFlags & TF_SD_READONLY) != 0;
        }
        TF_SELECTION sel{};
        ULONG fetched = 0;
        if (FAILED(ctx_->GetSelection(ec, TF_DEFAULT_SELECTION, 1, &sel, &fetched)) || fetched == 0 || !sel.range) {
            return S_OK;
        }

        // Check GUID_PROP_INPUTSCOPE for IS_PASSWORD / IS_PRIVATE.
        ITfReadOnlyProperty *prop = nullptr;
        if (SUCCEEDED(ctx_->GetAppProperty(kGuidPropInputScope, &prop)) && prop != nullptr) {
            VARIANT var{};
            VariantInit(&var);
            if (SUCCEEDED(prop->GetValue(ec, sel.range, &var)) && var.vt == VT_UNKNOWN && var.punkVal != nullptr) {
                ITfInputScope *scope = nullptr;
                if (SUCCEEDED(var.punkVal->QueryInterface(IID_ITfInputScope, reinterpret_cast<void **>(&scope))) && scope) {
                    InputScope *scopes = nullptr;
                    UINT count = 0;
                    if (SUCCEEDED(scope->GetInputScopes(&scopes, &count)) && scopes != nullptr) {
                        for (UINT i = 0; i < count; ++i) {
                            if (scopes[i] == IS_PASSWORD || scopes[i] == IS_NUMERIC_PASSWORD) {
                                is_password_ = true;
                                break;
                            }
                        }
                        CoTaskMemFree(scopes);
                    }
                    scope->Release();
                }
            }
            VariantClear(&var);
            prop->Release();
        }

        BOOL empty = FALSE;
        sel.range->IsEmpty(ec, &empty);
        snap_.has_selection = (empty == FALSE);

        // Read up to 256 UTF-16 code units before the caret via ITfRange::ShiftStart.
        ITfRange *before = nullptr;
        if (SUCCEEDED(sel.range->Clone(&before)) && before != nullptr) {
            before->Collapse(ec, TF_ANCHOR_START);
            LONG shifted = 0;
            if (SUCCEEDED(before->ShiftStart(ec, -256, &shifted, nullptr))) {
                std::array<WCHAR, 257> buf{};
                ULONG cch = 0;
                if (SUCCEEDED(before->GetText(ec, 0, buf.data(), 256, &cch))) {
                    snap_.before_caret_utf16.assign(reinterpret_cast<const char16_t *>(buf.data()), cch);
                    snap_.valid = true;
                }
            }
            before->Release();
        }
        sel.range->Release();
        return S_OK;
    }

private:
    LONG ref_ = 1;
    ITfContext *ctx_;
    vitek::tsf_host::TsfSurroundingSnapshot &snap_;
    bool &is_password_;
    bool &is_read_only_;
};

// Executes TsfEditPlan strictly through ITfRange & ITfComposition (zero SendInput Backspace).
class VitekApplyPlanSession final : public ITfEditSession {
public:
    VitekApplyPlanSession(
        VitekTextService *service,
        ITfContext *ctx,
        vitek::tsf_host::TsfEditPlan plan
    ) : service_(service), ctx_(ctx), plan_(std::move(plan)) {
        service_->AddRef();
        ctx_->AddRef();
    }

    ~VitekApplyPlanSession() {
        ctx_->Release();
        service_->Release();
    }

    STDMETHODIMP QueryInterface(REFIID riid, void **ppvObj) override {
        if (ppvObj == nullptr) return E_POINTER;
        *ppvObj = nullptr;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_ITfEditSession)) {
            *ppvObj = static_cast<ITfEditSession *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }

    STDMETHODIMP_(ULONG) AddRef() override { return static_cast<ULONG>(InterlockedIncrement(&ref_)); }
    STDMETHODIMP_(ULONG) Release() override {
        const ULONG r = static_cast<ULONG>(InterlockedDecrement(&ref_));
        if (r == 0) delete this;
        return r;
    }

    STDMETHODIMP DoEditSession(TfEditCookie ec) override {
        ITfContextComposition *ctx_comp = nullptr;
        (void)ctx_->QueryInterface(IID_ITfContextComposition, reinterpret_cast<void **>(&ctx_comp));

        auto apply_caret_backtrack = [&](ITfRange *range) {
            if (plan_.move_caret_left_utf16 == 0 || range == nullptr) {
                return;
            }
            range->Collapse(ec, TF_ANCHOR_END);
            LONG shifted = 0;
            range->ShiftStart(ec, -static_cast<LONG>(plan_.move_caret_left_utf16), &shifted, nullptr);
            range->Collapse(ec, TF_ANCHOR_START);
            TF_SELECTION sel{};
            sel.range = range;
            sel.style.ase = TF_AE_NONE;
            sel.style.fInterimChar = FALSE;
            ctx_->SetSelection(ec, 1, &sel);
        };

        // 1. Delete verified UTF-16 suffix before caret (no SendInput VK_BACK).
        if (plan_.delete_before_caret_utf16 > 0 && service_->composition() == nullptr) {
            TF_SELECTION sel{};
            ULONG fetched = 0;
            if (SUCCEEDED(ctx_->GetSelection(ec, TF_DEFAULT_SELECTION, 1, &sel, &fetched)) && fetched > 0 && sel.range) {
                sel.range->Collapse(ec, TF_ANCHOR_START);
                LONG shifted = 0;
                sel.range->ShiftStart(ec, -static_cast<LONG>(plan_.delete_before_caret_utf16), &shifted, nullptr);
                sel.range->SetText(ec, 0, L"", 0);
                sel.range->Collapse(ec, TF_ANCHOR_END);
                sel.style.ase = TF_AE_NONE;
                ctx_->SetSelection(ec, 1, &sel);
                sel.range->Release();
            }
        }

        // 2. Commit text (replacing active composition if present).
        if (!plan_.commit_utf16.empty()) {
            const auto *wstr = reinterpret_cast<const WCHAR *>(plan_.commit_utf16.c_str());
            const auto wlen = static_cast<LONG>(plan_.commit_utf16.size());
            ITfComposition *comp = service_->composition();
            if (comp != nullptr) {
                ITfRange *range = nullptr;
                if (SUCCEEDED(comp->GetRange(&range)) && range != nullptr) {
                    range->SetText(ec, 0, wstr, wlen);
                    apply_caret_backtrack(range);
                    if (plan_.move_caret_left_utf16 == 0) {
                        range->Collapse(ec, TF_ANCHOR_END);
                        TF_SELECTION sel{range, {TF_AE_NONE, FALSE}};
                        ctx_->SetSelection(ec, 1, &sel);
                    }
                    range->Release();
                }
                comp->EndComposition(ec);
                service_->set_composition(nullptr);
            } else {
                ITfInsertAtSelection *ias = nullptr;
                if (SUCCEEDED(ctx_->QueryInterface(IID_ITfInsertAtSelection, reinterpret_cast<void **>(&ias))) && ias) {
                    ITfRange *inserted = nullptr;
                    if (SUCCEEDED(ias->InsertTextAtSelection(ec, 0, wstr, wlen, &inserted)) && inserted) {
                        apply_caret_backtrack(inserted);
                        if (plan_.move_caret_left_utf16 == 0) {
                            inserted->Collapse(ec, TF_ANCHOR_END);
                            TF_SELECTION sel{inserted, {TF_AE_NONE, FALSE}};
                            ctx_->SetSelection(ec, 1, &sel);
                        }
                        inserted->Release();
                    }
                    ias->Release();
                }
            }
        } else if (plan_.end_composition && service_->composition() != nullptr) {
            ITfComposition *comp = service_->composition();
            comp->EndComposition(ec);
            service_->set_composition(nullptr);
        }

        // 3. Update or start composition preedit.
        if (plan_.update_composition_utf16.has_value()) {
            const auto *wstr = reinterpret_cast<const WCHAR *>(plan_.update_composition_utf16->c_str());
            const auto wlen = static_cast<LONG>(plan_.update_composition_utf16->size());
            ITfComposition *comp = service_->composition();
            if (comp == nullptr && ctx_comp != nullptr) {
                ITfInsertAtSelection *ias = nullptr;
                if (SUCCEEDED(ctx_->QueryInterface(IID_ITfInsertAtSelection, reinterpret_cast<void **>(&ias))) && ias) {
                    ITfRange *sel_range = nullptr;
                    if (SUCCEEDED(ias->InsertTextAtSelection(ec, TF_IAS_QUERYONLY, nullptr, 0, &sel_range)) && sel_range) {
                        ITfComposition *new_comp = nullptr;
                        if (SUCCEEDED(ctx_comp->StartComposition(ec, sel_range, service_, &new_comp)) && new_comp) {
                            service_->set_composition(new_comp);
                            comp = new_comp;
                        }
                        sel_range->Release();
                    }
                    ias->Release();
                }
            }
            if (comp != nullptr) {
                ITfRange *range = nullptr;
                if (SUCCEEDED(comp->GetRange(&range)) && range != nullptr) {
                    range->SetText(ec, 0, wstr, wlen);
                    range->Collapse(ec, TF_ANCHOR_END);
                    TF_SELECTION sel{range, {TF_AE_NONE, FALSE}};
                    ctx_->SetSelection(ec, 1, &sel);
                    range->Release();
                }
            }
        }

        if (ctx_comp != nullptr) {
            ctx_comp->Release();
        }
        return S_OK;
    }

private:
    LONG ref_ = 1;
    VitekTextService *service_;
    ITfContext *ctx_;
    vitek::tsf_host::TsfEditPlan plan_;
};

} // namespace

VitekTextService::VitekTextService()
    : settings_store_(default_settings_file_path()),
      exe_name_(current_process_exe()) {}

VitekTextService::~VitekTextService() {
    overlay_.destroy();
    set_composition(nullptr);
    if (thread_mgr_ != nullptr) {
        thread_mgr_->Release();
        thread_mgr_ = nullptr;
    }
}

void VitekTextService::refresh_settings_if_changed() {
    (void)settings_store_.load_if_changed(adapter_);
}

void VitekTextService::set_composition(ITfComposition *comp) {
    if (composition_ != nullptr) {
        composition_->Release();
    }
    composition_ = comp;
    if (composition_ != nullptr) {
        composition_->AddRef();
    }
}

STDMETHODIMP VitekTextService::QueryInterface(REFIID riid, void **ppvObj) {
    if (ppvObj == nullptr) return E_POINTER;
    *ppvObj = nullptr;
    if (IsEqualIID(riid, IID_IUnknown) ||
        IsEqualIID(riid, IID_ITfTextInputProcessor) ||
        IsEqualIID(riid, IID_ITfTextInputProcessorEx)) {
        *ppvObj = static_cast<ITfTextInputProcessorEx *>(this);
    } else if (IsEqualIID(riid, IID_ITfThreadMgrEventSink)) {
        *ppvObj = static_cast<ITfThreadMgrEventSink *>(this);
    } else if (IsEqualIID(riid, IID_ITfKeyEventSink)) {
        *ppvObj = static_cast<ITfKeyEventSink *>(this);
    } else if (IsEqualIID(riid, IID_ITfCompositionSink)) {
        *ppvObj = static_cast<ITfCompositionSink *>(this);
    } else {
        return E_NOINTERFACE;
    }
    AddRef();
    return S_OK;
}

STDMETHODIMP_(ULONG) VitekTextService::AddRef() {
    return static_cast<ULONG>(++ref_count_);
}

STDMETHODIMP_(ULONG) VitekTextService::Release() {
    const ULONG r = static_cast<ULONG>(--ref_count_);
    if (r == 0) {
        delete this;
    }
    return r;
}

STDMETHODIMP VitekTextService::Activate(ITfThreadMgr *pThreadMgr, TfClientId tfClientId) {
    return ActivateEx(pThreadMgr, tfClientId, 0);
}

STDMETHODIMP VitekTextService::ActivateEx(ITfThreadMgr *pThreadMgr, TfClientId tfClientId, DWORD) {
    if (pThreadMgr == nullptr) return E_INVALIDARG;
    thread_mgr_ = pThreadMgr;
    thread_mgr_->AddRef();
    client_id_ = tfClientId;

    ITfSource *src = nullptr;
    if (SUCCEEDED(thread_mgr_->QueryInterface(IID_ITfSource, reinterpret_cast<void **>(&src))) && src) {
        src->AdviseSink(IID_ITfThreadMgrEventSink, static_cast<ITfThreadMgrEventSink *>(this), &thread_mgr_event_sink_cookie_);
        src->Release();
    }
    ITfKeystrokeMgr *km = nullptr;
    if (SUCCEEDED(thread_mgr_->QueryInterface(IID_ITfKeystrokeMgr, reinterpret_cast<void **>(&km))) && km) {
        km->AdviseKeyEventSink(client_id_, static_cast<ITfKeyEventSink *>(this), TRUE);
        km->Release();
    }
    refresh_settings_if_changed();
    return S_OK;
}

STDMETHODIMP VitekTextService::Deactivate() {
    overlay_.destroy();
    if (thread_mgr_ != nullptr) {
        ITfKeystrokeMgr *km = nullptr;
        if (SUCCEEDED(thread_mgr_->QueryInterface(IID_ITfKeystrokeMgr, reinterpret_cast<void **>(&km))) && km) {
            km->UnadviseKeyEventSink(client_id_);
            km->Release();
        }
        if (thread_mgr_event_sink_cookie_ != TF_INVALID_COOKIE) {
            ITfSource *src = nullptr;
            if (SUCCEEDED(thread_mgr_->QueryInterface(IID_ITfSource, reinterpret_cast<void **>(&src))) && src) {
                src->UnadviseSink(thread_mgr_event_sink_cookie_);
                src->Release();
            }
            thread_mgr_event_sink_cookie_ = TF_INVALID_COOKIE;
        }
        thread_mgr_->Release();
        thread_mgr_ = nullptr;
    }
    set_composition(nullptr);
    adapter_.reset();
    client_id_ = TF_CLIENTID_NULL;
    return S_OK;
}

STDMETHODIMP VitekTextService::OnInitDocumentMgr(ITfDocumentMgr *) { return S_OK; }
STDMETHODIMP VitekTextService::OnUninitDocumentMgr(ITfDocumentMgr *) { return S_OK; }
STDMETHODIMP VitekTextService::OnSetFocus(ITfDocumentMgr *, ITfDocumentMgr *) {
    refresh_settings_if_changed();
    overlay_.hide();
    return S_OK;
}
STDMETHODIMP VitekTextService::OnPushContext(ITfContext *) { return S_OK; }
STDMETHODIMP VitekTextService::OnPopContext(ITfContext *) { return S_OK; }
STDMETHODIMP VitekTextService::OnSetFocus(BOOL fForeground) {
    if (fForeground) {
        refresh_settings_if_changed();
    } else {
        overlay_.hide();
    }
    return S_OK;
}
STDMETHODIMP VitekTextService::OnTestKeyUp(ITfContext *, WPARAM, LPARAM, BOOL *pfEaten) {
    if (pfEaten) *pfEaten = FALSE;
    return S_OK;
}
STDMETHODIMP VitekTextService::OnKeyUp(ITfContext *, WPARAM, LPARAM, BOOL *pfEaten) {
    if (pfEaten) *pfEaten = FALSE;
    return S_OK;
}
STDMETHODIMP VitekTextService::OnPreservedKey(ITfContext *, REFGUID, BOOL *pfEaten) {
    if (pfEaten) *pfEaten = FALSE;
    return S_OK;
}

STDMETHODIMP VitekTextService::OnCompositionTerminated(TfEditCookie, ITfComposition *) {
    overlay_.hide();
    set_composition(nullptr);
    adapter_.on_composition_terminated();
    return S_OK;
}

vitek::tsf_host::TsfKeyInput VitekTextService::map_vk(WPARAM wParam, LPARAM lParam) const {
    using vitek::tsf_host::TsfSpecialKey;
    vitek::tsf_host::TsfKeyInput in;
    in.shift = (GetKeyState(VK_SHIFT) & 0x8000) != 0;
    in.ctrl = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
    in.alt = (GetKeyState(VK_MENU) & 0x8000) != 0;
    in.win = ((GetKeyState(VK_LWIN) | GetKeyState(VK_RWIN)) & 0x8000) != 0;

    switch (wParam) {
    case VK_BACK: in.special = TsfSpecialKey::Backspace; return in;
    case VK_TAB: in.special = TsfSpecialKey::Tab; return in;
    case VK_RETURN: in.special = TsfSpecialKey::Return; return in;
    case VK_ESCAPE: in.special = TsfSpecialKey::Escape; return in;
    case VK_SPACE: in.special = TsfSpecialKey::Space; in.unicode_scalar = ' '; return in;
    case VK_LEFT: case VK_RIGHT: case VK_UP: case VK_DOWN:
    case VK_HOME: case VK_END: case VK_PRIOR: case VK_NEXT: case VK_DELETE:
        in.special = TsfSpecialKey::Navigation;
        return in;
    default:
        break;
    }

    if (wParam >= '0' && wParam <= '9') {
        in.special = TsfSpecialKey::Digit;
        in.digit_value = static_cast<int>(wParam - '0');
    }

    BYTE kb_state[256]{};
    GetKeyboardState(kb_state);
    WCHAR out_chars[4]{};
    const UINT scan = static_cast<UINT>((lParam >> 16) & 0xFFu);
    const int n = ToUnicode(static_cast<UINT>(wParam), scan, kb_state, out_chars, 4, 0);
    if (n == 1 && out_chars[0] >= 0x20 && out_chars[0] != 0x7F) {
        in.unicode_scalar = static_cast<std::uint32_t>(out_chars[0]);
    }
    return in;
}

STDMETHODIMP VitekTextService::OnTestKeyDown(ITfContext *pContext, WPARAM wParam, LPARAM lParam, BOOL *pfEaten) {
    if (pfEaten == nullptr) return E_INVALIDARG;
    *pfEaten = FALSE;
    if (pContext == nullptr) return S_OK;
    if (wParam == VK_SHIFT || wParam == VK_CONTROL || wParam == VK_MENU ||
        wParam == VK_LWIN || wParam == VK_RWIN) {
        return S_OK;
    }
    const auto key = map_vk(wParam, lParam);
    if (key.alt && key.shift && !key.ctrl && !key.win && (wParam == 'V' || wParam == 'v')) {
        *pfEaten = TRUE;
        return S_OK;
    }
    if (key.ctrl || key.alt || key.win) {
        *pfEaten = adapter_.has_candidates() &&
                   ((key.alt && key.special == vitek::tsf_host::TsfSpecialKey::Digit) ||
                    (key.alt && key.special == vitek::tsf_host::TsfSpecialKey::Tab) ||
                    (key.alt && key.special == vitek::tsf_host::TsfSpecialKey::Space) ||
                    (key.ctrl && (key.unicode_scalar == 'n' || key.unicode_scalar == 'p')));
        return S_OK;
    }
    if (adapter_.is_vietnamese()) {
        *pfEaten = (key.unicode_scalar != 0 ||
                    key.special == vitek::tsf_host::TsfSpecialKey::Backspace ||
                    key.special == vitek::tsf_host::TsfSpecialKey::Escape ||
                    (adapter_.has_candidates() &&
                     (key.special == vitek::tsf_host::TsfSpecialKey::Tab ||
                      key.special == vitek::tsf_host::TsfSpecialKey::Space ||
                      key.special == vitek::tsf_host::TsfSpecialKey::Return)));
    }
    return S_OK;
}

HRESULT VitekTextService::apply_plan(ITfContext *pContext, const vitek::tsf_host::TsfEditPlan &plan) {
    if (pContext == nullptr) return S_OK;
    if (!plan.update_composition_utf16.has_value() && !plan.end_composition &&
        plan.delete_before_caret_utf16 == 0 && plan.commit_utf16.empty()) {
        return S_OK;
    }
    auto *session = new VitekApplyPlanSession(this, pContext, plan);
    HRESULT hr_session = S_OK;
    const HRESULT hr = pContext->RequestEditSession(
        client_id_, session, TF_ES_READWRITE | TF_ES_SYNC, &hr_session
    );
    session->Release();
    return FAILED(hr) ? hr : hr_session;
}

STDMETHODIMP VitekTextService::OnKeyDown(ITfContext *pContext, WPARAM wParam, LPARAM lParam, BOOL *pfEaten) {
    if (pfEaten == nullptr) return E_INVALIDARG;
    *pfEaten = FALSE;
    if (pContext == nullptr) return S_OK;

    vitek::tsf_host::TsfSurroundingSnapshot snap;
    bool is_password = false;
    bool is_read_only = false;
    auto *reader = new VitekReadSnapshotSession(pContext, snap, is_password, is_read_only);
    HRESULT hr_read = S_OK;
    pContext->RequestEditSession(client_id_, reader, TF_ES_READ | TF_ES_SYNC, &hr_read);
    reader->Release();

    vitek::tsf_host::WindowsFocusContext focus;
    focus.exe_name = exe_name_;
    focus.is_password = is_password;
    focus.is_read_only = is_read_only;
    focus.supports_readback = snap.valid;

    const auto key = map_vk(wParam, lParam);
    if (key.alt && key.shift && !key.ctrl && !key.win && (wParam == 'V' || wParam == 'v')) {
        const auto plan = adapter_.toggle_vietnamese(focus);
        apply_plan(pContext, plan);
        overlay_.hide();
        *pfEaten = plan.eat_key ? TRUE : FALSE;
        return S_OK;
    }

    const auto plan = adapter_.handle_key(key, focus, snap);
    apply_plan(pContext, plan);
    if (plan.update_candidates) {
        if (plan.candidates.empty()) {
            overlay_.hide();
        } else {
            RECT anchor{100, 100, 102, 120};
            bool got_rect = false;
            auto *qs = new VitekQueryCaretRectSession(pContext, anchor, got_rect);
            HRESULT hr_q = S_OK;
            pContext->RequestEditSession(client_id_, qs, TF_ES_READ | TF_ES_SYNC, &hr_q);
            qs->Release();
            if (!got_rect) {
                GUITHREADINFO gti{};
                gti.cbSize = sizeof(gti);
                if (GetGUIThreadInfo(0, &gti) && gti.hwndCaret != nullptr) {
                    anchor = gti.rcCaret;
                    MapWindowPoints(gti.hwndCaret, nullptr, reinterpret_cast<LPPOINT>(&anchor), 2);
                } else {
                    POINT cur{};
                    GetCursorPos(&cur);
                    anchor = {cur.x, cur.y, cur.x + 2, cur.y + 20};
                }
            }
            overlay_.update(plan.candidates, plan.selected_candidate, plan.primary_key_badge, anchor);
        }
    }
    *pfEaten = plan.eat_key ? TRUE : FALSE;
    return S_OK;
}

} // namespace vitek::win
