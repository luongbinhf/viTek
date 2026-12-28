# Lộ trình phát triển viTek

Mỗi bản phát hành chính thức được gắn tag theo chuẩn [phiên bản `YYYYMMDD.X.YYY`](ARCHITECTURE.md#8-phiên-bản) kèm kiểm thử tự động và quy trình kiểm duyệt nguồn gốc sạch ([SOURCES.md](../SOURCES.md)).

## Đã hoàn thành

### `20261128.1.001` — Khắc phục Mất Bộ Gõ, Tự Phục Hồi LaunchServices & CPU Nền 0%
- [x] Khắc phục lỗi rò rỉ trạng thái `VI/EN` toàn cục khi chuyển qua lại Terminal/IDE (`SettingsStore` & `AppModeMonitor`), nhận diện đúng ứng dụng cho WebKit/XPC/Spotlight.
- [x] Bổ sung `TISInputSourceID`, tự dọn bản build trùng trong LaunchServices (`Installation.pruneStaleRegistrations`), tự phục hồi `HIToolbox` sau wake (`InputMethodHealth`) và thay `.mouseMoved` toàn cục bằng `NSTrackingArea` `0%` CPU.

### `20261127.1.001` — Notch & OLED Dynamic Island macOS + Nhớ Chế độ Theo Ứng dụng
- [x] Tích hợp phần cứng `NSScreen` (`ScreenCutoutGeometry` + `DynamicIslandPanel`) cho cả MacBook Notch, MacBook Pro OLED Dynamic Island (`#000000`) và màn hình rời.
- [x] Nhớ trạng thái `VI / EN` riêng cho từng ứng dụng (`AppModeMonitor`), thông báo “Đã chép” / “Bỏ qua mật khẩu” trên Island và ngăn kéo Clipboard trượt từ Notch (`⌃⌥V` hoặc chạm giữ 320 ms).
- [x] Tinh gọn ứng dụng iOS xuống 2 tab (`Bàn phím`, `Cài đặt`) và hoàn thiện pipeline xuất ảnh App Store tự động (`scripts/capture_appstore_screenshots.sh`).

### `20261126.1.003` — Tinh gọn Toàn diện macOS/iOS, Hiệu năng Runtime & Bảo vệ Từ ngắn Lập trình
- [x] Thiết kế lại popup Clipboard (`⌃⌥V`) & công cụ chữ/AI (`⌃⌥A`) sang kiến trúc `@Observable` 1 cột cố định (0 lần resize), cố định kích thước `ModeIndicatorPanel` (`0 ms`), lược bỏ cập nhật thừa ở `SuggestionPanel` và lọc khoá bí mật/API token tự động trong `ClipboardMonitor`.
- [x] Tinh gọn Cài đặt macOS (7 → 5 mục) và đồng bộ tối giản trên iOS (`ViTekApp`); tối ưu tra cứu ứng dụng loại trừ `O(1)` (`Set<String>`) và debounce ghi `UserDefaults`.
- [x] Bảo vệ thêm các từ ngắn hay xung đột Telex (`docs`, `cors`, `diff`, `buff`, `seen`/`boom`) và mở rộng `vitek-eval`.

### `20261126.1.001` — Chống đảo phím >100 WPM, Gõ lướt `GlideDecoder`, iPad Pro Layout & Kiểm định App Store
- [x] Khôi phục hoán vị phím tốc độ cao (`smartTypoRecovery` trong `VitekEngine`: `tieegns` → `tiếng`, `mihnf` → `mình`, `nguiowf` → `người`) bảo toàn tuyệt đối từ tiếng Anh.
- [x] Bộ giải mã gõ lướt nối chữ tiếng Việt thuần Swift (`GlideDecoder`) kèm vệt sáng Liquid Glass 120Hz, bố cục **iPad Pro đầy đủ** (`Tab`, `;/:`, `, / !`, `. / ?`) và nâng cấp `TypingWidget` iOS 26.
- [x] Đồng bộ Liquid Glass cho `ShortcutsPage` & `Cài viTek.app`, bổ sung `scripts/verify_appstore.sh` và `scripts/run_keyboard_lab.sh`.

### `20261125.1.005` — Bộ Render Bàn phím iOS 26 Liquid Glass 120Hz & Thiết kế lại Ứng dụng iOS
- [x] Render khung trực tiếp `< 0,5 ms` (0 Auto Layout, tái sử dụng `LiquidKeyCapButton`), phản hồi chạm `0 ms`, trượt chọn phím và bóng phóng đại `UIGlassEffect`.
- [x] Căn chỉnh công thái học iOS 26: đồng nhất bề rộng phím chữ cả 3 hàng, đưa viên nang `VI/EN` lên thanh trên để mở rộng phím Dấu cách, loại bỏ nghẽn IPC `UIPasteboard`/`CoreML` trên luồng chính.

### `20261125.1.004` — Nhân gõ nâng cao, ANE + Apple Intelligence, Clipboard Swift 27 & iPhone Duo
- [x] Đổi mượt hai chiều `uô ↔ ươ`, gõ nhanh `yw`/`uyw` → `yê`/`uyê` và bộ đánh giá tự động `vitek-eval`.
- [x] Mô hình **ANE Core ML (`20 KB`)** phân loại ngữ cảnh song ngữ, `SemanticRanker`, 5 chế độ **Apple Intelligence `@Generable`**, **`⌃⌥A` QuickActionPanel**, tự gợi ý gõ tắt (`SuggestedShortcut`) và tư thế gập **iPhone Duo** (`KeyboardPosture`).

### `20261125.1.003` — Quản lý Clipboard, Đồng bộ iCloud mở rộng & Tiên đoán 3-từ
- [x] `ClipboardHistory` tìm kiếm không dấu, `ClipboardMonitor` bỏ qua mật khẩu, popup **`⌃⌥V`** macOS và nút **`📋`** iOS; mở rộng `CloudSettingsSync` và tiên đoán Trigram 3-từ.

### `20261125.1.002` — Phân phối, Trang chủ tương tác & Nâng cấp trải nghiệm gõ
- [x] **Homebrew Cask** (`Casks/vitek.rb`), cập nhật 1 chạm xác minh `SHA-256`, **GitHub Pages** gõ thử trực tuyến, HUD **`VI ↔ EN`**, công cụ chữ `Aa` & Magic Keyboard iOS/iPadOS.

### `20261125.1.001` — Khởi chạy Open Source (MIT) & Bộ nhận diện mới
- [x] Giấy phép **MIT Open Source**, lõi **Swift 6 Native** (`VitekEngine` + `VitekSession`), linh vật **Cú Lạc viTek** và khung cài đặt `.DMG` Retina.

---

## Lộ trình Đa nền tảng ([MULTIPLATFORM-ROADMAP.md](MULTIPLATFORM-ROADMAP.md))

| Giai đoạn | Trạng thái | Tóm tắt |
|---|---|---|
| **Phase 0 — C11 ABI v1 & Vector vàng** | ✅ **Hoàn tất** | `CVitekCore`, `vitek-spec`, `spec/test-vectors.json` (1.057 vector), `verify_c_abi.sh` |
| **Phase 0.5 — Lõi Rust (`CoreRust/vitek-core`)** | ✅ **Hoàn tất** | Crate Rust 0 dependency (~814 KB stripped), 1.057/1.057 vector, CI `rust-core` |
| **Phase 1 — Linux (`fcitx5-vitek` & `ibus-vitek`)** | ✅ **MVP hoàn tất** | Fcitx5 (19/19) + **`ibus-vitek`** cho GNOME/Ubuntu/Fedora (11/11), AUR/Nix, tarball CD |
| **Phase 2 — Windows (`vitek-tsf` & `viTekSettings.exe`)** | ✅ **MVP hoàn tất** | Adapter UTF-16 (20/20), COM TIP + floating overlay (`WS_EX_NOACTIVATE`) + `viTekSettings.exe` |
| **Phase 3 — Android (`viTek Keyboard`)** | 🚧 **MVP hoàn tất** | C11 JNI 16 KB aligned (15/15 JVM), Canvas 120Hz, 0 `INTERNET`, F-Droid |
| **Phase 4 — Đồng bộ `.vitekbackup` & E2EE `.viteksync`** | ✅ **Hoàn tất** | PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305 (0 dependency), Folder/WebDAV trên 5 OS & CLI |

## Các hạng mục hoàn thiện tiếp theo

- [x] **Lộ trình cốt lõi không gạch chân, tiên đoán tinh gọn, vốn từ, câu hỏi & 4 gói từ vựng chuyên ngành ([CORE-EXPERIENCE-ROADMAP.md](CORE-EXPERIENCE-ROADMAP.md)):** Hoàn tất Phase A, Phase B và **Phase C (4 gói `tech`/`finance`/`legal`/`medical` tuỳ chọn)** đồng bộ Swift ↔ Rust (28 ký hiệu C11 ABI v1, **1.111/1.111 vector vàng**, **12 suite `vitek-eval`**) trên cả 5 nền tảng & CLI; tiếp tục tích hợp corpus tần suất giấy phép sạch khi có nguồn phù hợp.
- [ ] **Developer ID & Notarization (macOS):** điền 3 secrets `DEVELOPER_ID_APPLICATION`, `DEVELOPMENT_TEAM`, `NOTARY_PROFILE` vào GitHub Actions để `release.yml` xuất bản DMG notarized không cảnh báo Gatekeeper.
- [ ] **TestFlight / App Store (iOS & iPadOS):** điền 4 secrets `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_BASE64` ([APPSTORE.md](APPSTORE.md)) và đẩy bản đầu tiên lên TestFlight.
- [ ] **Corpus tần suất tiếng Việt giấy phép sạch & đánh giá ngoài mẫu:** tích hợp dữ liệu có giấy phép phân phối hợp lệ (ghi đủ vào [SOURCES.md](../SOURCES.md)) và đo chất lượng ngoài mẫu cho cả 5 hệ điều hành.
- [ ] **Mở rộng ảnh App Store & ma trận Chromium/Electron:** bổ sung XCUITest cho bố cục ngang / iPad Pro Split Keyboard và kiểm thử phím thật trên nhiều trình soạn thảo Chromium/Electron ([COMPATIBILITY.md](COMPATIBILITY.md)).
