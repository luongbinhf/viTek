#ifndef VITEK_TSF_TEXT_SERVICE_HPP
#define VITEK_TSF_TEXT_SERVICE_HPP

#include "candidate_overlay.hpp"
#include "tsf_settings_store.hpp"
#include "vitek_tsf_adapter.hpp"

#include <windows.h>
#include <msctf.h>
#include <inputscope.h>

#include <atomic>

namespace vitek::win {

class VitekTextService final
    : public ITfTextInputProcessorEx,
      public ITfThreadMgrEventSink,
      public ITfKeyEventSink,
      public ITfCompositionSink {
public:
    VitekTextService();
    ~VitekTextService();

    // IUnknown
    STDMETHODIMP QueryInterface(REFIID riid, void **ppvObj) override;
    STDMETHODIMP_(ULONG) AddRef() override;
    STDMETHODIMP_(ULONG) Release() override;

    // ITfTextInputProcessor / ITfTextInputProcessorEx
    STDMETHODIMP Activate(ITfThreadMgr *pThreadMgr, TfClientId tfClientId) override;
    STDMETHODIMP ActivateEx(ITfThreadMgr *pThreadMgr, TfClientId tfClientId, DWORD dwFlags) override;
    STDMETHODIMP Deactivate() override;

    // ITfThreadMgrEventSink
    STDMETHODIMP OnInitDocumentMgr(ITfDocumentMgr *pDocMgr) override;
    STDMETHODIMP OnUninitDocumentMgr(ITfDocumentMgr *pDocMgr) override;
    STDMETHODIMP OnSetFocus(ITfDocumentMgr *pDocMgrFocus, ITfDocumentMgr *pDocMgrPrevFocus) override;
    STDMETHODIMP OnPushContext(ITfContext *pContext) override;
    STDMETHODIMP OnPopContext(ITfContext *pContext) override;

    // ITfKeyEventSink
    STDMETHODIMP OnSetFocus(BOOL fForeground) override;
    STDMETHODIMP OnTestKeyDown(ITfContext *pContext, WPARAM wParam, LPARAM lParam, BOOL *pfEaten) override;
    STDMETHODIMP OnTestKeyUp(ITfContext *pContext, WPARAM wParam, LPARAM lParam, BOOL *pfEaten) override;
    STDMETHODIMP OnKeyDown(ITfContext *pContext, WPARAM wParam, LPARAM lParam, BOOL *pfEaten) override;
    STDMETHODIMP OnKeyUp(ITfContext *pContext, WPARAM wParam, LPARAM lParam, BOOL *pfEaten) override;
    STDMETHODIMP OnPreservedKey(ITfContext *pContext, REFGUID rguid, BOOL *pfEaten) override;

    // ITfCompositionSink
    STDMETHODIMP OnCompositionTerminated(TfEditCookie ecWrite, ITfComposition *pComposition) override;

    void set_composition(ITfComposition *comp);
    ITfComposition *composition() const { return composition_; }
    TfClientId client_id() const { return client_id_; }
    vitek::tsf_host::VitekTsfAdapter &adapter() { return adapter_; }

private:
    vitek::tsf_host::WindowsFocusContext query_focus(ITfContext *pContext) const;
    vitek::tsf_host::TsfKeyInput map_vk(WPARAM wParam, LPARAM lParam) const;
    HRESULT apply_plan(ITfContext *pContext, const vitek::tsf_host::TsfEditPlan &plan);

    void refresh_settings_if_changed();

    std::atomic<ULONG> ref_count_{1};
    ITfThreadMgr *thread_mgr_ = nullptr;
    ITfComposition *composition_ = nullptr;
    TfClientId client_id_ = TF_CLIENTID_NULL;
    DWORD thread_mgr_event_sink_cookie_ = TF_INVALID_COOKIE;
    vitek::tsf_host::VitekTsfAdapter adapter_;
    vitek::tsf_host::TsfSettingsStore settings_store_;
    CandidateOverlay overlay_;
    std::string exe_name_;
};

} // namespace vitek::win

#endif // VITEK_TSF_TEXT_SERVICE_HPP
