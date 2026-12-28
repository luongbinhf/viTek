# Lộ trình Phát triển Đa nền tảng viTek (Linux · Windows · Android)

Tài liệu này mô tả kiến trúc lõi dùng chung, trạng thái hiện tại, chiến lược đóng gói/phân phối và cổng kiểm định cho **Linux**, **Windows 11/10 (`x64` & `ARM64`)** và **Android (`arm64-v8a`, `armeabi-v7a`, `x86_64`)**.

Đọc kèm: [ARCHITECTURE.md](ARCHITECTURE.md) · [ENGINE.md](ENGINE.md) · [ROADMAP.md](ROADMAP.md) · [SOURCES.md](../SOURCES.md).

---

## 1. Kiến trúc Đích: Spec-Locked Dual-Core, Native Hosts

- **Apple (`macOS`, `iOS`, `iPadOS`):** Giữ **100% Swift 6 Native** (`VitekEngine`, `VitekSession`), không FFI, tối ưu cho `IMKInputController`, `UIInputViewController`, Liquid Glass và giới hạn bộ nhớ chặt của iOS extension.
- **Linux, Windows & Android:** Dùng chung crate **Rust thuần `std` (`CoreRust/vitek-core`, 0 dependency bên thứ ba, ~991 KB stripped)** xuất **C11 ABI v1** (`Sources/CVitekCoreHeaders/include/vitek_core.h`). Nhờ đó nhị phân siêu nhẹ, đáp ứng RAM `< 25 MB` trên Android, đóng gói TSF COM DLL gọn trên Windows và build tái lập được trên **F-Droid**.
- **Khoá tương đương 100%:** Bảng dữ liệu Rust được sinh tự động bằng `scripts/generate_rust_data.py` (`--check` trong CI) từ nguồn Swift chuẩn. Cả lõi Swift (`CVitekCore`) lẫn Rust (`CoreRust/vitek-core`) đều bắt buộc vượt qua **100% `spec/test-vectors.json` (1.111 vector vàng)** và cùng smoke test C11 `Tests/CVitekCoreSmoke/c_smoke.c`.

```text
   Sources/VitekEngine  ·  Sources/VitekSession  ·  spec/test-vectors.json (1.098 vector)
                │                                              │
                │ (Swift 6 Native, 0 FFI)                      │ generate_rust_data.py +
                ▼                                              │ 100% golden parity
     Apple (macOS / iOS / iPadOS)                              ▼
   IMKInputController / UIInputView             CoreRust/vitek-core (0 dep, ~991 KB)
                                                      C11 ABI v1 (vitek_core.h)
                                                 ┌─────────────┼─────────────┐
                                                 ▼             ▼             ▼
                                               Linux        Windows       Android
                                           fcitx5-vitek    vitek-tsf     C11 JNI +
                                             (C++20)      (COM TSF)     Compose M3
```

### 1.1 Bề mặt C11 ABI v1 (`Sources/CVitekCoreHeaders/include/vitek_core.h`)

Cả `CVitekCore` (Swift tham chiếu) lẫn `CoreRust/vitek-core` (`libvitek_core.so` / `.dylib` / `vitek_core.dll`) xuất đúng cùng **28 ký hiệu C11 `vitek_*`** (`VITEK_CORE_ABI_VERSION = 1`, gồm `vitek_session_suggest_ex` cho gợi ý cụm từ hoàn chỉnh, `vitek_session_set_vocabulary_packs` cho 4 gói chuyên ngành, `vitek_backup_validate_and_normalize` / `vitek_backup_merge` cho `.vitekbackup` v1 và 19 chế độ `vitek_convert_text` gồm sửa chính tả đồng âm `17` & hoàn thiện câu `18`). Handle giữ `ScratchArena` nội bộ và nhận mảng `VitekCommand`/`VitekCandidate` đặt trên stack của host (không `malloc` qua ranh giới ABI trên mỗi phím):

```c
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

### 1.2 Bộ kiểm thử vàng (`spec/test-vectors.json`)

Sinh bằng `swift run vitek-spec --generate spec/test-vectors.json` — **1.111 vector**: `typing` (1.007), `shortcuts` (6), `conversions` (19 chế độ), `smartPunctuation` (35), `predictions` (21), `languageMode` (5), `suggestionShortcuts` (11), `backups` (7 — gồm chống hồi sinh tombstone & `vocabularyPacks`).

---

## 2. Trạng thái & Thiết kế từng Nền tảng

### 2.1 Linux (`Apps/linux/fcitx5-vitek` — MVP hoàn tất)
- **Kiến trúc:** Adapter C++20 thuần (`vitek_fcitx5_adapter`, 0 phụ thuộc header Fcitx5) + plugin `InputMethodEngineV2` (`vitek.so`) liên kết trực tiếp `CoreRust/vitek-core`.
- **Đã triển khai:** Telex/VNI tự động, `SurroundingText` theo codepoint UTF-8 (không bắn Backspace giả), `CapabilityFlag::Password`/`Terminal`, nhớ `VI/EN` theo app, `Tab`/`TabOrSpace`/`AltSpace`, `=calc`, `:emoji`, sửa đồng âm, dấu câu thông minh, sửa từ trước và `{{cursor}}`.
- **Đóng gói & CI:** `CMakeLists.txt`, `PKGBUILD` (Arch AUR), `default.nix` (NixOS), icon SVG, `scripts/verify_linux_fcitx5.sh` (**13/13 kịch bản pass**), CI `linux-fcitx5` (`ubuntu-latest`).
- **Bước kế tiếp:** Kiểm thử thực tế trên KDE/Hyprland/Sway/X11, Chrome/VS Code Ozone Wayland (`--enable-wayland-ime`), thêm `.deb`/`.rpm`, và triển khai frontend thứ hai `ibus-vitek` (GNOME/Ubuntu/Fedora).

### 2.2 Windows 10/11 (`Apps/windows/vitek-tsf` — MVP hoàn tất)
- **Kiến trúc:** Adapter C++20 UTF-16 thuần (`vitek_tsf_adapter`) + COM In-Proc TIP `ITfTextInputProcessorEx` (`vitek_tsf.dll`, **0 `WH_KEYBOARD_LL` / `SendInput(VK_BACK)`**) liên kết `vitek_core.dll`.
- **Đã triển khai:** Đọc/ghi `ITfRange` & `ITfComposition` chuẩn UTF-16 (an toàn surrogate pair/emoji), kiểm tra `IS_PASSWORD`/`TF_SD_READONLY`, đăng ký `GUID_TFCAT_TIPCAP_IMMERSIVESUPPORT` / `COMLESS` / `SECUREMODE`, tự chuyển `EN` trong `WindowsTerminal.exe`, `cmd.exe`, `powershell.exe`, `pwsh.exe`, `alacritty.exe`, `wezterm-gui.exe`.
- **Đóng gói & CI:** `CMakeLists.txt`, manifests Winget & Scoop, `scripts/verify_windows_tsf.sh` (**13/13 kịch bản pass**), CI `windows-tsf`.
- **Bước kế tiếp:** Kiểm thử thực tế Notepad/Excel/Chrome/Edge/VS Code/WSL2 (`x64` & `ARM64`), giao diện cài đặt WinUI 3 (Mica), overlay gợi ý `WS_EX_NOACTIVATE` và ký số **Authenticode** (MSIX / Store).

### 2.3 Android (`Apps/android/` — MVP hoàn tất)
- **Kiến trúc:** Cầu nối C11 JNI (`core-jni/vitek_jni.c`, `-Wall -Wextra -Werror`, `-Wl,-z,max-page-size=16384`) + `VitekCoreBridge.java` + ứng dụng Kotlin/Jetpack Compose M3 (`app/`) dùng lõi Rust `CoreRust/vitek-core`.
- **Đã triển khai:** **0 quyền `INTERNET`**, không GMS/Firebase; `InputConnectionAdapter` (tắt học/gợi ý trên ô mật khẩu & `IME_FLAG_NO_PERSONALIZED_LEARNING`), `TouchInputRouter` đa chạm, `KeyPlaneView` (Canvas 120Hz + Split Layout Foldable/Tablet), `SuggestionStripView`, hỗ trợ bàn phím cứng Bluetooth/DeX, Compose M3 2 tab.
- **Đóng gói & CI:** `Apps/android/scripts/build_rust_android.sh`, công thức **F-Droid** tái lập (`Apps/android/fdroid/`), `scripts/verify_android_jni.sh` (**10/10 kịch bản JVM pass**), CI `android-jni`.
- **Bước kế tiếp:** Build APK đa ABI (`arm64-v8a`, `armeabi-v7a`, `x86_64`), kiểm định cold-start `< 120 ms` / RAM PSS `< 25 MB` / 16 KB page trên máy Android 15+/16+ và máy gập thật.

### 2.4 Đồng bộ Đa nền tảng (Phase 4 — `.vitekbackup` v1 tombstone-safe đã hoàn tất trên cả 5 nền tảng & CLI)
- **Apple:** Giữ nguyên `iCloud KVS` (`CloudSettingsSync`, mặc định tắt/opt-in).
- **Đa nền tảng (Mac · iOS · Linux · Windows · Android · CLI):** Đã hoàn thiện `VitekBackupBundle` v1 **tương đương từng byte** giữa Swift (`Sources/VitekSession/Storage/VitekBackup.swift`) và Rust (`CoreRust/vitek-core/src/storage/backup.rs`), hỗ trợ **tombstone chống hồi sinh** (`deletedShortcuts`, `deletedCustomEnglishWords`, `deletedPinnedClipboard`), tự động lọc mật khẩu, API key & mã OTP, đã nối vào **macOS**, **iOS**, **Linux (`fcitx5-vitek`)**, **Windows (`vitek-tsf`)**, **Android (`MainActivity` SAF + C11 JNI)** và **`vitek` CLI** (`--backup-validate`, `--backup-merge`). Bước tiếp theo: tuỳ chọn **E2EE Folder/WebDAV Sync**.

---

## 3. Bảng Giai đoạn & Cổng Nghiệm thu

| Giai đoạn | Trạng thái | Đầu ra chính | Cổng nghiệm thu |
|---|---|---|---|
| **Phase 0 — C11 ABI & Vector vàng** | ✅ **Hoàn tất** | `CVitekCoreHeaders`, `CVitekCore`, `vitek-spec`, `spec/test-vectors.json`, `verify_c_abi.sh` | 1.111/1.111 vector khớp Swift & C11 ABI; CI `linux-core` |
| **Phase 0.5 — Lõi Rust (`CoreRust/vitek-core`)** | ✅ **Hoàn tất** | Crate Rust 0 dependency (~1,0 MB stripped), `generate_rust_data.py`, `verify_rust_c_abi.sh` | 1.111/1.111 vector (`golden_spec.rs`) + `c_smoke.c`; CI `rust-core` |
| **Phase 1 — Linux (`fcitx5-vitek`)** | 🚧 **MVP hoàn tất** | Adapter C++20 + `vitek_session_suggest_ex` + `vocabularyPacks` + `.vitekbackup` v1 + plugin `InputMethodEngineV2`, `PKGBUILD`, `default.nix`, `verify_linux_fcitx5.sh` | 17/17 kịch bản pass; kế tiếp: desktop QA & `ibus-vitek` |
| **Phase 2 — Windows (`vitek-tsf`)** | 🚧 **MVP hoàn tất** | Adapter C++20 UTF-16 không gạch chân + `vitek_session_suggest_ex` + `vocabularyPacks` + `.vitekbackup` v1 + COM `ITfTextInputProcessorEx`, Winget/Scoop, `verify_windows_tsf.sh` | 18/18 kịch bản pass; kế tiếp: WinUI 3, overlay & Authenticode |
| **Phase 3 — Android (`viTek Keyboard`)** | 🚧 **MVP hoàn tất** | C11 JNI 16 KB aligned + `nativeSuggestEx` + `nativeSetVocabularyPacks` + `nativeValidateBackup`/`nativeMergeBackup` + Compose SAF, `DirectCommittedState`, Canvas 120Hz, 0 `INTERNET`, F-Droid | 13/13 kịch bản JVM pass; kế tiếp: APK đa ABI & kiểm thử máy thật |
| **Phase 4 — Đồng bộ `.vitekbackup` & E2EE** | ✅ **`.vitekbackup` v1 xong** | Tombstone-safe JSON v1 khớp từng byte trên Swift, Rust, C11 ABI, 5 OS & `vitek` CLI (lọc secret + OTP + `vocabularyPacks`) | 7/7 golden vector + `VitekBackupTests` + `backup::tests` (4/4); kế tiếp: E2EE Sync |

---

## 4. Rủi ro & Biện pháp Giảm thiểu

| Rủi ro | Mức độ | Biện pháp |
|---|---|---|
| Lệch hành vi gõ giữa Swift và Rust | Cao | `generate_rust_data.py --check` + 1.057 vector `spec/test-vectors.json` làm cổng CI bắt buộc |
| Lệch `surroundingText` trên Wayland / Chromium | Trung bình–Cao | Thiết kế adapter an toàn kiểu `DocumentSession`: rơi về preedit ngay khi mất readback, không đoán offset |
| SmartScreen / Protected Mode chặn TSF DLL Windows | Cao | Ký số EV/Trusted Signing từ bản Beta; tách DLL COM nhẹ khỏi tiến trình UI WinUI 3 |
| Rò rỉ mạng / chính sách F-Droid & Play Store | Trung bình | Cấm quyền `INTERNET`, không GMS/Firebase/analytics; kiểm tra nguồn gốc trong [SOURCES.md](../SOURCES.md) |
