#include "tsf_guids.hpp"
#include "tsf_text_service.hpp"

#include <windows.h>
#include <msctf.h>

#include <array>
#include <atomic>
#include <string>

namespace {

HINSTANCE g_hInst = nullptr;
std::atomic<LONG> g_dll_refs{0};

std::wstring guid_to_wstring(REFGUID guid) {
    std::array<wchar_t, 64> buf{};
    StringFromGUID2(guid, buf.data(), static_cast<int>(buf.size()));
    return buf.data();
}

class VitekClassFactory final : public IClassFactory {
public:
    STDMETHODIMP QueryInterface(REFIID riid, void **ppvObj) override {
        if (ppvObj == nullptr) return E_POINTER;
        *ppvObj = nullptr;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, IID_IClassFactory)) {
            *ppvObj = static_cast<IClassFactory *>(this);
            AddRef();
            return S_OK;
        }
        return E_NOINTERFACE;
    }

    STDMETHODIMP_(ULONG) AddRef() override {
        return static_cast<ULONG>(++g_dll_refs);
    }

    STDMETHODIMP_(ULONG) Release() override {
        return static_cast<ULONG>(--g_dll_refs);
    }

    STDMETHODIMP CreateInstance(IUnknown *pUnkOuter, REFIID riid, void **ppvObj) override {
        if (ppvObj == nullptr) return E_POINTER;
        *ppvObj = nullptr;
        if (pUnkOuter != nullptr) return CLASS_E_NOAGGREGATION;
        auto *svc = new (std::nothrow) vitek::win::VitekTextService();
        if (svc == nullptr) return E_OUTOFMEMORY;
        const HRESULT hr = svc->QueryInterface(riid, ppvObj);
        svc->Release();
        return hr;
    }

    STDMETHODIMP LockServer(BOOL fLock) override {
        if (fLock) {
            ++g_dll_refs;
        } else {
            --g_dll_refs;
        }
        return S_OK;
    }
};

VitekClassFactory g_factory;

const GUID kSupportedCategories[] = {
    GUID_TFCAT_TIP_KEYBOARD,
    GUID_TFCAT_TIPCAP_SECUREMODE,
    GUID_TFCAT_TIPCAP_UIELEMENTENABLED,
    GUID_TFCAT_TIPCAP_INPUTMODECOMPARTMENT,
    GUID_TFCAT_TIPCAP_COMLESS,
    GUID_TFCAT_TIPCAP_IMMERSIVESUPPORT,
    GUID_TFCAT_TIPCAP_SYSTRAYSUPPORT,
};

} // namespace

BOOL WINAPI DllMain(HINSTANCE hInstance, DWORD dwReason, LPVOID) {
    if (dwReason == DLL_PROCESS_ATTACH) {
        g_hInst = hInstance;
        DisableThreadLibraryCalls(hInstance);
    }
    return TRUE;
}

STDAPI DllGetClassObject(REFCLSID rclsid, REFIID riid, void **ppv) {
    if (ppv == nullptr) return E_POINTER;
    *ppv = nullptr;
    if (!IsEqualCLSID(rclsid, CLSID_VitekTextService)) {
        return CLASS_E_CLASSNOTAVAILABLE;
    }
    return g_factory.QueryInterface(riid, ppv);
}

STDAPI DllCanUnloadNow() {
    return (g_dll_refs.load() == 0) ? S_OK : S_FALSE;
}

STDAPI DllRegisterServer() {
    std::array<wchar_t, MAX_PATH> module_path{};
    if (GetModuleFileNameW(g_hInst, module_path.data(), static_cast<DWORD>(module_path.size())) == 0) {
        return E_FAIL;
    }

    const std::wstring clsid_key = L"CLSID\\" + guid_to_wstring(CLSID_VitekTextService);
    HKEY hKey = nullptr;
    if (RegCreateKeyExW(HKEY_CLASSES_ROOT, clsid_key.c_str(), 0, nullptr, 0, KEY_WRITE, nullptr, &hKey, nullptr) != ERROR_SUCCESS) {
        return E_FAIL;
    }
    const wchar_t *desc = L"viTek Vietnamese Input Method";
    RegSetValueExW(hKey, nullptr, 0, REG_SZ, reinterpret_cast<const BYTE *>(desc),
                   static_cast<DWORD>((wcslen(desc) + 1) * sizeof(wchar_t)));

    HKEY hInproc = nullptr;
    if (RegCreateKeyExW(hKey, L"InprocServer32", 0, nullptr, 0, KEY_WRITE, nullptr, &hInproc, nullptr) == ERROR_SUCCESS) {
        RegSetValueExW(hInproc, nullptr, 0, REG_SZ, reinterpret_cast<const BYTE *>(module_path.data()),
                       static_cast<DWORD>((wcslen(module_path.data()) + 1) * sizeof(wchar_t)));
        const wchar_t *tm = L"Apartment";
        RegSetValueExW(hInproc, L"ThreadingModel", 0, REG_SZ, reinterpret_cast<const BYTE *>(tm),
                       static_cast<DWORD>((wcslen(tm) + 1) * sizeof(wchar_t)));
        RegCloseKey(hInproc);
    }
    RegCloseKey(hKey);

    ITfInputProcessorProfileMgr *mgr = nullptr;
    HRESULT hr = CoCreateInstance(CLSID_TF_InputProcessorProfiles, nullptr, CLSCTX_INPROC_SERVER,
                                  IID_ITfInputProcessorProfileMgr, reinterpret_cast<void **>(&mgr));
    if (SUCCEEDED(hr) && mgr != nullptr) {
        hr = mgr->RegisterProfile(
            CLSID_VitekTextService,
            kVitekLangId,
            GUID_VitekProfile,
            desc,
            static_cast<ULONG>(wcslen(desc)),
            module_path.data(),
            static_cast<ULONG>(wcslen(module_path.data())),
            0,
            nullptr,
            0,
            TRUE,
            0
        );
        mgr->Release();
    }

    ITfCategoryMgr *cat = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_TF_CategoryMgr, nullptr, CLSCTX_INPROC_SERVER,
                                   IID_ITfCategoryMgr, reinterpret_cast<void **>(&cat))) && cat != nullptr) {
        for (const auto &g : kSupportedCategories) {
            cat->RegisterCategory(CLSID_VitekTextService, g, CLSID_VitekTextService);
        }
        cat->Release();
    }
    return hr;
}

STDAPI DllUnregisterServer() {
    ITfCategoryMgr *cat = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_TF_CategoryMgr, nullptr, CLSCTX_INPROC_SERVER,
                                   IID_ITfCategoryMgr, reinterpret_cast<void **>(&cat))) && cat != nullptr) {
        for (const auto &g : kSupportedCategories) {
            cat->UnregisterCategory(CLSID_VitekTextService, g, CLSID_VitekTextService);
        }
        cat->Release();
    }

    ITfInputProcessorProfileMgr *mgr = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_TF_InputProcessorProfiles, nullptr, CLSCTX_INPROC_SERVER,
                                   IID_ITfInputProcessorProfileMgr, reinterpret_cast<void **>(&mgr))) && mgr != nullptr) {
        mgr->UnregisterProfile(CLSID_VitekTextService, kVitekLangId, GUID_VitekProfile, 0);
        mgr->Release();
    }

    const std::wstring clsid_key = L"CLSID\\" + guid_to_wstring(CLSID_VitekTextService);
    RegDeleteTreeW(HKEY_CLASSES_ROOT, clsid_key.c_str());
    return S_OK;
}
