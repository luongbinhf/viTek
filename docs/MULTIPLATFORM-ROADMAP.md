# Lộ trình Phát triển Đa nền tảng viTek (Linux · Windows · Android)

Tài liệu này hoạch định kiến trúc lõi dùng chung, lộ trình kỹ thuật, chiến lược đóng gói/phân phối và cổng kiểm định chất lượng để mở rộng **viTek** từ macOS/iOS/iPadOS sang **Linux Distributions**, **Windows 11/10 (`x64` & `ARM64`)** và **Android (`arm64-v8a`, `armeabi-v7a`, `x86_64`)**.

Đọc kèm: [ARCHITECTURE.md](ARCHITECTURE.md) · [ENGINE.md](ENGINE.md) · [ROADMAP.md](ROADMAP.md) · [SOURCES.md](../SOURCES.md).

---

## 1. Kiến trúc Đích: Spec-Locked Dual-Core, Native Hosts

Quyết định kiến trúc chính thức của **viTek** là **Spec-Locked Dual-Core, Native Hosts**:
- **Hệ sinh thái Apple (`macOS`, `iOS`, `iPadOS`):** Giữ **100% Swift 6 Native** (`VitekEngine`, `VitekSession`), không FFI, tối ưu cho `IMKInputController`, `UIInputViewController`, Liquid Glass và giới hạn bộ nhớ khắt khe của iOS extension.
- **Linux, Windows (`x64`/`ARM64`) & Android (`arm64-v8a`/`armeabi-v7a`/`x86_64`):** Dùng chung một crate **Rust thuần `std` (`CoreRust/vitek-core`, 0 dependency bên thứ ba)** xuất cùng bề mặt C11 ABI (`Sources/CVitekCoreHeaders/include/vitek_core.h`, `VITEK_CORE_ABI_VERSION = 1`). Nhờ đó nhị phân cực nhẹ (~0,6–1,5 MB), không kéo runtime nặng (~20–40 MB), đáp ứng RAM `< 25 MB` trên Android, dễ đóng gói TSF COM DLL trên Windows và đạt build tái lập trên **F-Droid**.
- **Khoá tương đương 100% (Single Source of Truth):** Mọi bảng từ/quy tắc trong Rust được sinh tự động bởi `scripts/generate_rust_data.py` (`--check` trong CI) từ nguồn Swift chuẩn; cả hai lõi Swift và Rust đều bắt buộc vượt qua **100% bộ vector vàng `spec/test-vectors.json` (1.057 vector)** và cùng chương trình kiểm tra C11 `Tests/CVitekCoreSmoke/c_smoke.c`.

```text
┌────────────────────────────────────────────────────────────────────────────┐
│                   Nguồn sự thật duy nhất (Single Source)                   │
│  Sources/VitekEngine  ·  Sources/VitekSession  ·  spec/test-vectors.json   │
└──────────────────┬──────────────────────────────────────┬──────────────────┘
                   │ (Swift 6 Native, 0 FFI)              │ generate_rust_data.py +
                   ▼                                      │ 100% spec/test-vectors.json
┌─────────────────────────────────────┐                   ▼
│       Apple (macOS / iOS / iPadOS)  │   ┌──────────────────────────────────┐
│  VitekEngine + VitekSession         │   │  CoreRust/vitek-core (0 dep)     │
│  IMKInputController / UIInputView   │   │  C11 ABI: vitek_core.h (ABI v1)  │
└─────────────────────────────────────┘   └───────┬──────────┬──────────┬────┘
                                                  ▼          ▼          ▼
                                            ┌──────────┐┌──────────┐┌──────────┐
                                            │  Linux   ││ Windows  ││ Android  │
                                            │.so Fcitx5││ .dll TSF ││ .so JNI  │
                                            │  / IBus  ││ + WinUI3 ││ + Compose│
                                            └──────────┘└──────────┘└──────────┘
```

### 1.1 Bề mặt C11 ABI ổn định (`Sources/CVitekCoreHeaders/include/vitek_core.h`)

Cả thư viện động Swift (`CVitekCore` / `libVitekCore`) lẫn crate Rust (`CoreRust/vitek-core` / `libvitek_core` · `vitek_core.dll`) đều xuất đúng cùng 24 ký hiệu C11 `vitek_*` (`VITEK_CORE_ABI_VERSION = 1`), không lộ chi tiết nội bộ Swift/Rust:

```c
typedef struct VitekSessionHandle VitekSessionHandle;

typedef struct VitekCommand {
    uint32_t    kind;         // 0 = none, 1 = mark, 2 = insert, 3 = move_caret_left
    const char *text_utf8;    // chuỗi UTF-8 trong arena đệm của phiên
    uint32_t    text_len;
    uint32_t    back_utf16;   // khoảng lùi cho {{cursor}} (UTF-16)
    uint32_t    back_chars;   // khoảng lùi theo Swift Character / Grapheme
} VitekCommand;

VitekSessionHandle *vitek_session_create(const VitekOptions *options);
void                vitek_session_destroy(VitekSessionHandle *handle);
int32_t             vitek_session_set_vietnamese(VitekSessionHandle *handle, bool enabled,
                                                 VitekCommand *out_cmds, int32_t cmd_cap);
int32_t             vitek_session_handle_key(VitekSessionHandle *handle, uint32_t unicode_scalar,
                                             uint32_t event_kind, bool *out_pass_through,
                                             VitekCommand *out_cmds, int32_t cmd_cap);
int32_t             vitek_session_flush(VitekSessionHandle *handle, VitekCommand *out_cmds, int32_t cmd_cap);
bool                vitek_session_resume(VitekSessionHandle *handle, const char *word_utf8);
int32_t             vitek_session_suggest(VitekSessionHandle *handle, const char *context_utf8,
                                          const char *prefix_utf8, int32_t limit,
                                          VitekCandidate *out_candidates, int32_t cand_cap);
int32_t             vitek_convert_text(const char *text_utf8, uint32_t mode, char *out_buf, int32_t buf_cap);
```

> **Nguyên tắc bộ nhớ:** Handle giữ `ScratchArena` nội bộ (tính trước tổng byte rồi `reserve` một lần trước khi tạo con trỏ); mảng `VitekCommand`/`VitekCandidate` đặt trên stack của host, không `malloc` phía bên kia ranh giới ABI trên mỗi phím.

### 1.2 Bộ Kiểm thử Vàng Đa nền tảng (`spec/test-vectors.json`)

Sinh tự động bằng `swift run vitek-spec --generate spec/test-vectors.json`:
- **1.057 test vector chuẩn** bao phủ: `typing` (1.003), `shortcuts` (6), `conversions` (17 chế độ), `smartPunctuation` (8), `predictions` (7), `languageMode` (5), `suggestionShortcuts` (11).
- Mọi bản build Swift (`CVitekCore`) và Rust (`CoreRust/vitek-core`) trên Linux, Windows và Android **bắt buộc vượt qua 100% vector** trong CI trước khi phát hành.

### 1.3 Phân vai hai lõi trong Kiến trúc Đích

| Nền tảng | Lõi sử dụng | Lý do kỹ thuật |
|---|---|---|
| **macOS, iOS, iPadOS** | **Swift 6 Native** (`VitekEngine` + `VitekSession`) | 0 FFI, tích hợp trực tiếp Xcode/SwiftPM, strict concurrency, dung lượng gần 0 vì dùng runtime hệ điều hành |
| **Linux (`x86_64` / `aarch64`)** | **Rust (`CoreRust/vitek-core`)** (`libvitek_core.so`) | Không kéo Swift runtime, đóng gói AUR/`.deb`/`.rpm`/Nix gọn nhẹ |
| **Windows (`x64` / `ARM64`)** | **Rust (`CoreRust/vitek-core`)** (`vitek_core.dll`) | DLL TSF COM In-Proc siêu nhẹ (~1 MB), không phụ thuộc Swift runtime DLL 15–25 MB, ký Authenticode & MSIX sạch |
| **Android (`arm64-v8a` / `armv7` / `x86_64`)** | **Rust (`CoreRust/vitek-core`)** (`libvitek_core.so`) | Kích thước `.so` nhỏ, RAM IME `< 25 MB`, 16 KB page aligned, build tái lập 100% trên **F-Droid** |

> `CVitekCore` (Swift C11 ABI) vẫn được duy trì làm chuẩn tham chiếu kiểm chứng song song với `vitek-spec` và job CI `linux-core`.

---

## 2. Lộ trình Linux Distribution (`fcitx5-vitek` & `ibus-vitek`)

Linux được ưu tiên **đầu tiên** vì Swift 6 hỗ trợ chính thức Linux (`x86_64` & `aarch64`), CI `ubuntu-latest` sẵn có, và cộng đồng Linux rất thiếu một bộ gõ tiếng Việt hiện đại hỗ trợ **Wayland gốc + không phá văn bản + bảo vệ từ tiếng Anh/code**.

### 2.1 Kiến trúc 2 Frontend

```text
libvitek_core.so (Swift 6 C ABI + PredictionLexicon + DiacriticRestorer + TeencodeNormalizer)
  ├── addons/linux-fcitx5/   (C++20 Fcitx5 Engine Addon — ưu tiên KDE, Hyprland, Sway, Arch, Fedora)
  │     • Tích hợp InputContext, surroundingText(), setPreedit(), commitString()
  │     • CandidateList gốc (Fcitx5 popup / Kimpanel / Wayland input-method-v2)
  │     • Cấu hình gốc tích hợp System Settings (Fcitx5 ConfigTool / Qt6)
  └── addons/linux-ibus/     (C/Vala hoặc Rust-GLib IBus Engine — ưu tiên GNOME, Ubuntu, Fedora mặc định)
        • Giao thức org.freedesktop.IBus.Engine (D-Bus)
        • Hỗ trợ surrounding-text có xác minh & fallback preedit an toàn
        • Ứng dụng cấu hình riêng GTK4 + Libadwaita
```

### 2.2 Tương thích Môi trường Hiển thị & Ứng dụng

| Bề mặt | Giải pháp kỹ thuật |
|---|---|
| **Wayland (`zwp_text_input_v3` / `zwp_input_method_v2`)** | Preedit an toàn qua Fcitx5 Wayland frontend / IBus Wayland; chốt ngay khi `surroundingText` đọc lại khớp UTF-8/UTF-16 |
| **X11 / XWayland** | XIM / GTK_IM_MODULE / QT_IM_MODULE; không dùng `XSendEvent` Backspace giả |
| **Chromium / Electron (VS Code, Discord, Slack)** | Hỗ trợ cả Ozone Wayland (`--enable-wayland-ime`) lẫn XWayland; kiểm tra độ trễ frame tương tự `DocumentSession` |
| **Terminal (Kitty, Alacritty, Foot, Ghostty, Konsole, GNOME Terminal)** | Đọc `WM_CLASS` (X11) / `app_id` (Wayland `foreign-toplevel` / KWin / Hyprland IPC / GNOME Shell) để tự chuyển `EN` theo `excludedAppIDs` & nhớ `VI/EN` theo từng app (`LanguageModeResolver`) |
| **Ô mật khẩu** | Tôn trọng `IBus.InputPurpose.PASSWORD` / `Fcitx5 CapabilityFlag::Password` — pass-through tuyệt đối, không học từ |
| **Clipboard & Quick Actions** | Tuỳ chọn opt-in dùng `wl-clipboard` / `xclip` / XDG Desktop Portal (`Ctrl+Alt+V`, `Ctrl+Alt+A`) kèm bộ lọc bí mật `ClipboardHistory.looksLikeSecret` |

### 2.3 Chiến lược Đóng gói & Phân phối theo Distro

| Hệ sinh thái | Định dạng & Kênh phân phối | Ghi chú |
|---|---|---|
| **Arch / Manjaro / EndeavourOS / CachyOS** | AUR: `fcitx5-vitek`, `ibus-vitek` (+ `-bin`) | PKGBUILD tự động cập nhật theo tag `YYYYMMDD.X.YYY` |
| **Debian / Ubuntu / Pop!_OS / Linux Mint** | `.deb` (`amd64` + `arm64`) qua GitHub Releases & APT repo/PPA | Tuân thủ Debian Policy, tách `-core`, `-fcitx5`, `-ibus` |
| **Fedora / RHEL / Nobara / Bazzite** | `.rpm` qua Fedora COPR | Tương thích SELinux & RPM Fusion/Silverblue layer |
| **NixOS / Home Manager** | `flake.nix` chính thức + đề xuất đưa vào `nixpkgs` | Hỗ trợ module `i18n.inputMethod.fcitx5.addons = [ vitek ]` |
| **openSUSE Tumbleweed / Leap** | RPM qua Open Build Service (OBS) | Tự build theo tag release |
| **Flatpak / AppImage Apps** | Kiểm thử `org.freedesktop.portal.InputMethod` & biến môi trường | Đảm bảo gõ được trong Discord/Slack/Obsidian bản Flatpak |

### 2.4 Cổng CI Linux
- Job `linux-core` trên `ubuntu-latest` (Swift 6 container): chạy `swift test` cho `VitekEngine` + `VitekSession`, kiểm `spec/test-vectors.json`, build `libvitek_core.so`.
- Job `linux-fcitx5` & `linux-ibus`: build plugin, chạy headless test với `fcitx5-test` / `dbus-run-session` giả lập sự kiện phím và kiểm `commitString`/`surroundingText`.

---

## 3. Lộ trình Windows (`viTek for Windows`)

### 3.1 Kiến trúc TSF Chuẩn (Không Hook `SendInput` Backspace)

Phần lớn bộ gõ Windows truyền thống dùng `SetWindowsHookEx(WH_KEYBOARD_LL)` + bắn `SendInput(VK_BACK)` giả, gây lỗi mất chữ, nuốt phím và xung đột với Chrome, VS Code, Excel, WSL, Windows Terminal và trò chơi. **viTek for Windows** sử dụng kiến trúc chuẩn **Windows Text Services Framework (TSF)** để giữ trọn bất biến xác minh văn bản như macOS `DocumentSession`:

```text
Apps/windows/
  ├── core/          vitek_core.dll (C ABI cho x64 & ARM64)
  ├── tsf/           COM In-Proc Text Service (C++20 + C++/WinRT)
  │   ├── ITfTextInputProcessorEx     (đăng ký TIP, cờ ngôn ngữ vi-VN)
  │   ├── ITfKeyEventSink             (OnTestKeyDown / OnKeyDown)
  │   ├── ITfCompositionSink          (composition an toàn + OnCompositionTerminated)
  │   ├── ITfTextEditSink             (phát hiện di chuyển con trỏ/sửa ngoài dự kiến)
  │   ├── TfEditSession               (đọc/ghi ITfRange có xác minh, TF_ES_READWRITE)
  │   └── AppCompatibility            (kiểm exe/AppUserModelID: Terminal, WSL, UWP, Secure Desktop)
  └── app/           WinUI 3 / Windows App SDK (C# hoặc C++/WinRT)
      ├── Cài đặt 5 mục đồng nhất macOS/iOS (vật liệu Mica/Acrylic Windows 11)
      ├── SuggestionBar (Win32 layered window không chiếm focus — WS_EX_NOACTIVATE)
      ├── ClipboardPanel (Ctrl+Alt+V) + QuickActionPanel (Ctrl+Alt+A)
      └── System Tray Icon ("VI" / "EN" vector sắc nét hỗ trợ DPI 100%–300%)
```

### 3.2 Các Điểm Kỹ thuật Trọng tâm trên Windows
- **Hỗ trợ `x64` và `ARM64` gốc:** Đảm bảo chạy mượt trên máy **Snapdragon X / Copilot+ PC** không cần giả lập x86.
- **Tương thích ứng dụng khó:** Kiểm thử thực tế trên Notepad, Word/Excel (tránh lỗi gõ ô đầu tiên), Chrome/Edge (Omnibox autocomplete), VS Code, Windows Terminal / PowerShell / WSL2, Teams, Zalo PC, và ô UAC/Password (`GUID_PROP_INPUTSCOPE` `IS_PASSWORD`).
- **Nhớ chế độ theo ứng dụng & Phím tắt:** Hỗ trợ `Alt+Alt` (hoặc `Ctrl+Shift` / `Win+Space` tuỳ chọn), nhớ `VI/EN` theo executable path / AppUserModelID (`LanguageModeResolver`), mặc định `EN` trong `WindowsTerminal.exe`, `cmd.exe`, `powershell.exe`, `pwsh.exe`, `ConEmu`, `alacritty.exe`, `wezterm-gui.exe`.
- **Bảo mật tiến trình:** Ký số **Authenticode** (Azure Trusted Signing hoặc EV Cert) để không dính cảnh báo SmartScreen và được nạp vào ứng dụng Protected Process / AppContainer (Edge/UWP).

### 3.3 Chiến lược Đóng gói & Phân phối Windows
- **MSIX (Ưu tiên):** Cài đặt & gỡ sạch không rác Registry, tích hợp tự cập nhật, hỗ trợ phân phối qua **Microsoft Store**.
- **Inno Setup / WiX (`.exe` / `.msi`):** Dành cho người dùng tải trực tiếp từ GitHub Releases và doanh nghiệp triển khai bằng Intune/GPO (bắt buộc kèm tệp `.sha256` kiểm định tự động).
- **Winget & Scoop:** Xuất bản manifest tự động trong workflow release:
  - `winget install luongbinhf.viTek`
  - `scoop bucket add vitek ... && scoop install vitek`

---

## 4. Lộ trình Android (`viTek Keyboard for Android`)

### 4.1 Kiến trúc 120Hz Zero-Layout-Thrash & Offline 100%

Tái áp dụng toàn bộ kinh nghiệm từ `KeyboardViewController` trên iOS 26:

```text
Apps/android/
  ├── core-native/    libvitek_core.so qua Android NDK (arm64-v8a, armeabi-v7a, x86_64)
  ├── ime/            Kotlin InputMethodService
  │   ├── JniBridge.kt           (gọi C ABI zero-allocation per keystroke)
  │   ├── KeyPlaneView.kt        (Custom Canvas 120Hz, hit-slop mở rộng, 0ms touch highlight)
  │   ├── TouchInputRouter       (theo dõi đa chạm MotionEvent theo pointerId)
  │   ├── GlideOverlayView.kt    (vệt sáng gõ lướt + GlideDecoder)
  │   ├── SuggestionStripView.kt (ứng viên + =math dual-output + :emoji + sửa đồng âm)
  │   └── InputConnectionAdapter (setComposingText / commitText / getTextBeforeCursor có xác minh)
  └── app/            Jetpack Compose + Material 3 Expressive (Material You Dynamic Color)
      ├── 2 Tab tinh gọn (Bàn phím & Cài đặt) giống hệt iOS ViTekApp
      ├── Quản lý Gõ tắt, Gói gõ tắt, Từ ngoại lệ, Clipboard nội bộ
      └── Hướng dẫn kích hoạt & ô gõ thử trực tiếp
```

### 4.2 Đặc tính Nền tảng & Quyền riêng tư
- **100% Offline (Không xin quyền `INTERNET`):** Tương đương `RequestsOpenAccess = false` trên iOS — cam kết tuyệt đối trên trang Google Play / F-Droid rằng không có dữ liệu gõ nào rời khỏi thiết bị.
- **Bảo vệ ô nhạy cảm:** Tự chuyển sang `EN` và tắt học từ/gợi ý/clipboard khi gặp `TYPE_TEXT_VARIATION_PASSWORD`, `WEB_PASSWORD`, `VISIBLE_PASSWORD`, `URI`, `EMAIL_ADDRESS`, hoặc `IME_FLAG_NO_PERSONALIZED_LEARNING` (chế độ ẩn danh trình duyệt!).
- **Tư thế & Thiết bị:**
  - Điện thoại thường (dọc, 1 tay trái/phải, hàng số tuỳ chọn, vuốt xuống gõ ký hiệu).
  - **Máy gập & Tablet (Galaxy Z Fold, Pixel Fold, Android Tablet):** bố cục chia đôi (Split Layout) + cầu nối trung tâm (trackpad con trỏ 2D, numpad, clipboard nhanh) kế thừa `KeyboardPosture`.
  - **Bàn phím cứng Bluetooth / Samsung DeX / ChromeOS:** xử lý `onKeyDown` / `onKeyUp` (`Esc` khôi phục phím thô).
- **Ngân sách hiệu năng Android:** Cold-start `< 120 ms`, RAM PSS `< 25 MB` (khi không mở app cài đặt), APK/AAB size `< 8 MB` (nếu dùng lõi gọn Rust) hoặc `< 20 MB` (nếu nhúng Swift Android runtime).

### 4.3 Chiến lược Đóng gói & Phân phối Android
- **Google Play Store:** Xuất bản `.aab` ký qua Play App Signing, hỗ trợ đầy đủ 16 KB memory page size (yêu cầu Android 15+/16+).
- **F-Droid:** Build tái lập (reproducible build) 100% mã nguồn mở, không phụ thuộc Google Mobile Services (GMS) hay Firebase.
- **GitHub Releases:** APK đa ABI + APK riêng `arm64-v8a` kèm tệp `.sha256` để người dùng cài trực tiếp (hoặc qua **Obtainium**).

---

## 5. Đồng bộ Đa nền tảng Riêng tư (Cross-Platform Sync)

- **Hệ sinh thái Apple (giữ nguyên):** `iCloud KVS` (`CloudSettingsSync`, mặc định tắt/opt-in).
- **Đa nền tảng (Mac · iOS · Linux · Windows · Android):**
  - Định dạng **viTek Sync Bundle (`.vitekbackup` — JSON schema v1)** xuất/nhập trực tiếp: Gõ tắt, Từ ngoại lệ, Cài đặt cơ bản và Mẫu Clipboard ghim (không bao giờ xuất mục chứa secret theo `ClipboardHistory.looksLikeSecret`).
  - Tuỳ chọn nâng cao (mặc định tắt): **E2EE Folder/WebDAV Sync** mã hoá phía client bằng `AES-256-GCM` + khoá dẫn xuất `Argon2id`/`PBKDF2`, để người dùng đồng bộ qua Syncthing, Nextcloud, iCloud Drive, Google Drive hoặc OneDrive mà viTek **không cần vận hành máy chủ trung gian**.
  - Hợp nhất theo mô hình revision đơn điệu & authoritative list của `CloudSyncEngine` (không hồi sinh mục đã xoá, chống lệch giờ).

---

## 6. Lịch trình Triển khai theo Giai đoạn

| Giai đoạn | Thời gian dự kiến | Mục tiêu chính | Đầu ra / Cổng nghiệm thu |
|---|---|---|---|
| **Phase 0 — Nền tảng C ABI & Test Vector** | ✅ **Hoàn tất** (`CVitekCore` ABI v1 + `spec/test-vectors.json`) | Target `CVitekCoreHeaders` (`include/vitek_core.h`), `CVitekCore` (`libVitekCore`), `vitek-spec`, `Tests/CVitekCoreSmoke/c_smoke.c`, `scripts/verify_c_abi.sh`, CI Linux `linux-core` (`swift:6.0-noble`) | Build động sạch, 100% vector khớp cả Swift & C11 ABI; `vitek-bench` hỗ trợ `Darwin`/`Glibc`/`Musl` |
| **Phase 0.5 — Lõi Rust (`CoreRust/vitek-core`)** | ✅ **Hoàn tất** (0 dependency, ABI v1) | Crate `CoreRust/vitek-core` (`cdylib` + `staticlib` + `rlib`), `scripts/generate_rust_data.py`, `scripts/verify_rust_c_abi.sh`, CI `rust-core` (Linux + Windows) | 100% parity 1.057 vector (`golden_spec.rs`) + `c_smoke.c` C11 liên kết trực tiếp `libvitek_core` |
| **Phase 1 — Linux Distribution (`fcitx5-vitek`)** | 🚧 **MVP hoàn tất** (`Apps/linux/fcitx5-vitek`) | Adapter C++20 thuần + plugin `InputMethodEngineV2` (`vitek.so`), `FCITX_CONFIGURATION`, `SurroundingText` codepoint-safe, icon SVG, Arch `PKGBUILD`, Nix `default.nix`, `scripts/verify_linux_fcitx5.sh`, CI `linux-fcitx5` | 13/13 kịch bản tích hợp pass trên `libvitek_core`; kế tiếp: kiểm thử thực tế KDE/Hyprland/GNOME & `ibus-vitek` |
| **Phase 2 — Windows (`x64` & `ARM64`)** | 🚧 **MVP hoàn tất** (`Apps/windows/vitek-tsf`) | Adapter C++20 UTF-16 thuần + COM TIP `ITfTextInputProcessorEx` (`vitek_tsf.dll`, 0 `SendInput` Backspace), `IS_PASSWORD`/`TF_SD_READONLY`, Winget/Scoop, `scripts/verify_windows_tsf.sh`, CI `windows-tsf` | 13/13 kịch bản UTF-16/surrogate-pair pass trên `libvitek_core`; kế tiếp: WinUI 3 UI, overlay gợi ý & Authenticode |
| **Phase 3 — Android IME** | 🚧 **MVP hoàn tất** (`Apps/android/`) | C11 JNI bridge (`vitek_jni.c`, 16 KB aligned) + `VitekCoreBridge.java`, `InputMethodService` Canvas 120Hz (Foldable split), `TouchInputRouter`, Compose M3 2 tab, **0 quyền `INTERNET`**, F-Droid recipe, CI `android-jni` | 10/10 kịch bản JNI pass trên JDK 25 JVM; kế tiếp: build APK đa ABI & kiểm thử máy thật |
| **Phase 4 — Đồng bộ Đa nền tảng & Tối ưu** | Quý 4 / 2027 – Quý 1 / 2028 | Chuẩn `.vitekbackup` v1 + E2EE WebDAV/Folder Sync + từ điển tần suất tiếng Việt giấy phép sạch + đánh giá ngoài mẫu chung cho cả 5 hệ điều hành | Đồng bộ trơn tru macOS ↔ Linux ↔ Windows ↔ iOS ↔ Android không hồi sinh dữ liệu đã xoá |

---

## 7. Ma trận Rủi ro & Biện pháp Giảm thiểu

| Rủi ro | Mức độ | Biện pháp giảm thiểu |
|---|---|---|
| **Phân mảnh hành vi gõ giữa Swift và cổng khác** | Cao | Bắt buộc dùng `spec/test-vectors.json` (>1.000 vector) sinh tự động từ `VitekEngine` làm cổng merge CI cho mọi repo/port |
| **Lỗi Wayland/Chromium lệch vị trí `surroundingText` trên Linux** | Trung bình–Cao | Thiết kế adapter giao thức giống `DocumentSession` (fallback preedit ngay khi mất readback, không đoán offset) |
| **MSIX / TSF bị chặn trong ứng dụng Protected Mode / SmartScreen trên Windows** | Cao | Ký số EV/Trusted Signing ngay từ bản Beta; tách biệt chặt DLL TSF COM nhẹ và tiến trình UI WinUI 3 |
| **APK Android phình to hoặc vượt RAM IME (< 25 MB) nếu nhúng Swift runtime** | Trung bình–Cao | Đặt cổng đo PoC ở đầu Phase 3: nếu vượt `15 MB/ABI` hoặc `25 MB PSS`, dùng port lõi gọn Rust chia sẻ 100% test vector với Windows |
| **Lệch quyền riêng tư / vi phạm chính sách F-Droid & Play Store** | Trung bình | Không thêm quyền `INTERNET`, không phụ thuộc GMS/Firebase/analytics; kiểm tra giấy phép sạch qua `SOURCES.md` tự động |
