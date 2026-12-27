# Lộ trình phát triển viTek

Mỗi bản phát hành chính thức được gắn tag theo chuẩn [phiên bản `YYYYMMDD.X.YYY`](ARCHITECTURE.md#8-phiên-bản) kèm kiểm thử tự động và quy trình kiểm duyệt nguồn gốc sạch ([SOURCES.md](../SOURCES.md)).

## Đã hoàn thành

### `20261128.1.001` — Khắc phục Mất Bộ Gõ, Tự Phục Hồi LaunchServices & CPU Nền 0%
- [x] Khắc phục lỗi rò rỉ trạng thái `VI/EN` toàn cục khi chuyển qua lại Terminal/IDE (`SettingsStore` & `AppModeMonitor`), nhận diện đúng ứng dụng cho WebKit/XPC/Spotlight.
- [x] Bổ sung `TISInputSourceID`, tự dọn bản build trùng trong LaunchServices (`Installation.pruneStaleRegistrations`), tự phục hồi `HIToolbox` sau wake (`InputMethodHealth`) và thay `.mouseMoved` toàn cục bằng `NSTrackingArea` `0%` CPU.

### `20261127.1.001` — Notch & OLED Dynamic Island macOS + Nhớ Chế độ Theo Ứng dụng
- [x] Tích hợp phần cứng `NSScreen` (`ScreenCutoutGeometry` + `DynamicIslandPanel`) cho cả MacBook Notch, MacBook Pro OLED Dynamic Island (`#000000`) và màn hình rời.
- [x] Nhớ trạng thái `VI / EN` riêng cho từng ứng dụng (`AppModeMonitor`), thông báo “Đã chép” / “Bỏ qua mật khẩu” trên Island và ngăn kéo Clipboard trượt từ Notch (`⌃⌥V` hoặc chạm giữ 320 ms).
- [x] Tinh gọn ứng dụng iOS xuống 2 tab (`Bàn phím`, `Cài đặt`), tối ưu thanh công cụ bàn phím và hoàn thiện pipeline xuất ảnh App Store tự động (`scripts/capture_appstore_screenshots.sh`).

### `20261126.1.003` — Tinh gọn Toàn diện macOS/iOS, Hiệu năng Runtime & Bảo vệ Từ ngắn Lập trình
- [x] Thiết kế lại popup Clipboard (`⌃⌥V`) & công cụ chữ/AI (`⌃⌥A`) sang kiến trúc `@Observable` 1 cột cố định (0 lần resize khi nhấn `↑`/`↓` hay di chuột), cố định kích thước `ModeIndicatorPanel` (`0 ms`), lược bỏ cập nhật thừa ở `SuggestionPanel` và lọc khoá bí mật/API token tự động trong `ClipboardMonitor`.
- [x] Tinh gọn Cài đặt macOS (7 → 5 mục: *Bộ gõ, Gõ tắt, Clipboard, Từ điển, Giới thiệu*) và đồng bộ tối giản trên iOS (`ViTekApp`); tối ưu tra cứu ứng dụng loại trừ `O(1)` (`Set<String>`) và gom (debounce/coalesce) ghi `UserDefaults` trong `SettingsStore`.
- [x] Bảo vệ thêm các từ ngắn hay xung đột Telex (`docs`, `cors`, `diff`, `buff`, `seen`/`boom`) và mở rộng `vitek-eval` lên 42 trường hợp đạt **100%** (`p50: 0,92 µs`, `p99: 1,96 µs`).

### `20261126.1.001` — Chống đảo phím >100 WPM, Gõ lướt `GlideDecoder`, iPad Pro Layout & Kiểm định App Store
- [x] Khôi phục hoán vị phím tốc độ cao (`smartTypoRecovery` trong `VitekEngine`: `tieegns` → `tiếng`, `mihnf` → `mình`, `nguiowf` → `người`) bảo toàn tuyệt đối từ tiếng Anh.
- [x] Bộ giải mã gõ lướt nối chữ tiếng Việt thuần Swift (`GlideDecoder`) kèm vệt sáng Liquid Glass 120Hz, bố cục **iPad Pro đầy đủ** (`Tab`, `;/:`, `, / !`, `. / ?`, tự thu gọn trong Floating Keyboard) và nâng cấp `TypingWidget` iOS 26.
- [x] Đồng bộ 100% Liquid Glass cho `ShortcutsPage` & `Cài viTek.app` trên macOS, bổ sung `scripts/verify_appstore.sh` và `scripts/run_keyboard_lab.sh`.

### `20261125.1.005` — Bộ Render Bàn phím iOS 26 Liquid Glass 120Hz & Thiết kế lại Ứng dụng iOS
- [x] Kiến trúc lại `KeyboardViewController` sang render khung trực tiếp (`< 0,5 ms`, 0 Auto Layout), tái sử dụng bộ nhớ phím (`LiquidKeyCapButton` + `shadowPath`), phản hồi chạm `0 ms`, hỗ trợ trượt chọn phím và bóng phóng đại `UIGlassEffect`.
- [x] Căn chỉnh công thái học chuẩn Apple iOS 26: đồng nhất bề rộng phím chữ cả 3 hàng, đưa viên nang `VI/EN` & công cụ nhanh lên thanh trên để mở rộng phím **Dấu cách chính giữa**, loại bỏ nghẽn IPC `UIPasteboard` và `CoreML` trên luồng chính.
- [x] Thiết kế lại toàn diện ứng dụng `ViTekApp` & `WritingView` theo chuẩn iOS 26 Liquid Glass (`tabBarMinimizeBehavior(.onScrollDown)`, thẻ `.glassEffect`, `GlassEffectContainer` và huy hiệu màu Cài đặt).

### `20261125.1.004` — Nhân gõ nâng cao, ANE + Apple Intelligence trên máy, Clipboard Swift 27 & iPhone Duo
- [x] Chuyển đổi hai chiều mượt `uô ↔ ươ`, gõ nhanh `yw`/`uyw` → `yê`/`uyê` và bộ đo lường chất lượng tự động `vitek-eval`.
- [x] Tích hợp mô hình **ANE Core ML (`20 KB`)** phân loại ngữ cảnh câu song ngữ ngoài luồng phím nóng, `SemanticRanker` xếp hạng ngữ nghĩa dài hạn và 5 chế độ **Apple Intelligence `@Generable`**.
- [x] Bảng tác vụ nhanh tại con trỏ **`⌃⌥A`** (`QuickActionPanel`), tự động gợi ý gõ tắt từ cụm hay gõ (`SuggestedShortcut`), làm mới giao diện **Clipboard Liquid Glass Swift 27** (`GlassCornerStyle.rounded(16)`, `GlassEffectContainer`) và tư thế bàn phím gập **iPhone Duo** (`KeyboardPosture`).

### `20261125.1.003` — Quản lý Clipboard, Đồng bộ iCloud mở rộng & Tiên đoán 3-từ
- [x] `ClipboardHistory` thuần Swift tìm kiếm không dấu, `ClipboardMonitor` bỏ qua mật khẩu, popup Liquid Glass **`⌃⌥V`** macOS, tab Clipboard + phím **`📋`** trên bàn phím iOS.
- [x] Mở rộng `CloudSettingsSync`: đồng bộ mẫu Clipboard ghim, tuỳ chọn Clipboard gần đây và bộ nhớ từ vựng cá nhân `1–3` từ qua iCloud.
- [x] Tiên đoán **Trigram 3 từ**, **gợi ý mở rộng gõ tắt trực tiếp** và phím chọn nhanh **`⌥ Space`** trên macOS.

### `20261125.1.002` — Phân phối, Trang chủ tương tác & Nâng cấp trải nghiệm gõ
- [x] **Homebrew Cask** chính thức (`Casks/vitek.rb`) + tự động xuất bản tệp cask có `SHA-256` trên GitHub Releases.
- [x] **Cập nhật 1 chạm xác minh `SHA-256`** ngay trong **Cài đặt viTek → Giới thiệu** (`UpdateChecker`).
- [x] **Trang chủ GitHub Pages** (`https://luongbinhf.github.io/viTek/`) tích hợp ô **gõ thử Telex/VNI trực tiếp** trên trình duyệt và bộ tài liệu cộng đồng chuẩn (`README.en.md`, `SECURITY.md`, `CHANGELOG.md`).
- [x] **HUD nổi `VI ↔ EN` Liquid Glass** trên macOS (`ModeIndicatorPanel`) khi nhấn đúp `⌥ Option`.
- [x] **Công cụ chữ nhanh (`Aa`)** và hỗ trợ **bàn phím cứng / Magic Keyboard** (`pressesBegan`) trên bàn phím iOS/iPadOS.
- [x] Mở rộng từ vựng gợi ý (`BuiltinVocabulary`) và khử mơ hồ Anh–Việt theo ngữ cảnh (`been`, `soon`, `noon`, `lose`).

### `20261125.1.001` — Khởi chạy Open Source (MIT) & Bộ nhận diện mới
- [x] Chuyển sang giấy phép **MIT Open Source** với lịch sử commit sạch tại kho công khai `luongbinhf/viTek`.
- [x] Lõi **Swift 6 Native** dùng chung (`VitekEngine` + `VitekSession`), không cầu nối FFI, hỗ trợ Telex/VNI tự động, Smart Token Bypass, `DocumentSession` xác minh UTF-16, gõ tắt động, gợi ý từ/Emoji cục bộ, `TextConverter` và tích hợp Apple Intelligence / Widgets / Focus Filter.
- [x] Thiết kế linh vật **Cú Lạc viTek**, biểu tượng ứng dụng macOS/iOS mới, khung cài đặt `.DMG` Retina kéo thả trực quan và làm mới giao diện macOS / iOS / iPadOS.

---

## Lộ trình tiếp theo

- [ ] **Đa nền tảng Linux · Windows · Android (xem kế hoạch chi tiết tại [MULTIPLATFORM-ROADMAP.md](MULTIPLATFORM-ROADMAP.md)):**
  - *Kiến trúc đích đã chốt:* **Spec-Locked Dual-Core, Native Hosts** — 100% Swift 6 Native trên Apple (`macOS`/`iOS`/`iPadOS`), lõi Rust thuần `std` (`CoreRust/vitek-core`, 0 dependency) xuất C11 ABI v1 cho Linux/Windows/Android.
  - *Phase 0:* ✅ **Đã hoàn tất** — C ABI v1 (`CVitekCore` / `Sources/CVitekCoreHeaders/include/vitek_core.h`), `vitek-spec` + `spec/test-vectors.json` (1.057 vector), smoke test C11 thật (`scripts/verify_c_abi.sh`), và job CI Linux `linux-core` (`swift:6.0-noble`).
  - *Phase 0.5 (Rust Core):* ✅ **Đã hoàn tất** — `CoreRust/vitek-core` (`cdylib`/`staticlib`/`rlib`, 0 dependency), `scripts/generate_rust_data.py`, `golden_spec.rs` (1.057/1.057 vector), `scripts/verify_rust_c_abi.sh` và job CI `rust-core` (Linux + Windows).
  - *Phase 1 (Linux Distributions):* 🚧 **MVP `fcitx5-vitek` hoàn tất** (`Apps/linux/fcitx5-vitek`, adapter C++20 + plugin `InputMethodEngineV2`, `PKGBUILD`/Nix, `scripts/verify_linux_fcitx5.sh`, CI `linux-fcitx5`); kế tiếp: kiểm thử desktop thật (KDE/Hyprland/Sway) & triển khai `ibus-vitek` (GNOME/Ubuntu/Fedora).
  - *Phase 2 (Windows `x64` & `ARM64`):* 🚧 **MVP `vitek-tsf` hoàn tất** (`Apps/windows/vitek-tsf`, COM `ITfTextInputProcessorEx` + adapter UTF-16 `13/13` test, Winget/Scoop, CI `windows-tsf`); kế tiếp: UI WinUI 3 Mica, overlay gợi ý & Authenticode.
  - *Phase 3 (Android):* 🚧 **MVP `viTek Keyboard` hoàn tất** (`Apps/android/`, C11 JNI 16 KB aligned `10/10` test JVM, `InputMethodService` Canvas 120Hz, 0 quyền `INTERNET`, F-Droid recipe, CI `android-jni`); kế tiếp: build APK đa ABI & kiểm thử thiết bị thật.
  - *Phase 4:* Đồng bộ đa nền tảng không máy chủ (`.vitekbackup` v1 + tuỳ chọn E2EE WebDAV/Folder Sync).
- [ ] **Cung cấp secrets Developer ID & Notarization trên GitHub Actions:** Mã ký Developer ID, `notarytool` và stapling đã nằm sẵn trong `scripts/release.sh` và `.github/workflows/release.yml` (workflow hiện đã từ chối fallback `--adhoc` cho bản tag phát hành). Việc còn lại là điền 3 secrets `DEVELOPER_ID_APPLICATION`, `DEVELOPMENT_TEAM`, `NOTARY_PROFILE` và kiểm chứng một bản DMG notarized mở trực tiếp không cảnh báo Gatekeeper.
- [ ] **Cung cấp secrets App Store Connect và đẩy bản đầu lên TestFlight / App Store:** Pipeline `appstore.yml` + `archive_ios.sh` đã có sẵn (mặc định `upload: false` chỉ chạy dry-run và `verify_appstore.sh`). Việc còn lại là điền 4 secrets `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_BASE64` ([APPSTORE.md](APPSTORE.md)) và kiểm chứng bản upload TestFlight trên máy thật.
- [ ] **Từ điển tần suất tiếng Việt giấy phép sạch + bộ đo ngoài mẫu:** Tích hợp corpus tần suất có giấy phép phân phối kèm generator tái lập được (ghi đủ vào [SOURCES.md](../SOURCES.md)) và cổng đo chất lượng trên corpus độc lập giữ lại ngoài dữ liệu.
- [ ] **Ảnh App Store bằng UI Test mở rộng & ma trận Chromium:** Bổ sung chụp bằng XCUITest cho bố cục ngang và iPad Pro Split Keyboard (hiện `scripts/capture_appstore_screenshots.sh` đã chụp tự động 3 màn hình dọc qua `simctl`) và mở rộng kiểm thử phím thật trên nhiều trình soạn thảo Chromium/Electron ([COMPATIBILITY.md](COMPATIBILITY.md)).
