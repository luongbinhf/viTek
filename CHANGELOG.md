# Nhật ký Thay đổi (Changelog)

Mọi bản phát hành của **viTek** sử dụng quy tắc phiên bản **`YYYYMMDD.X.YYY`** (`macOS` / `GitHub Releases`) và dạng rút gọn bỏ số `0` đệm đầu (`YYYYMMDD.X.Y`) trên **iOS App Store Connect**.

---

## `[Chưa phát hành]` *(đang phát triển trên nhánh `main`, kế thừa `20261128.1.001`)*

### Tính năng mới (WIP được rà soát & chuẩn hoá trong đợt audit)
- **Phase 3 Đa nền tảng — Android IME & C11 JNI Bridge (`Apps/android/`):**
  - Thêm cầu nối C11 JNI (`Apps/android/core-jni/vitek_jni.c`, `-Wall -Wextra -Werror`, `-Wl,-z,max-page-size=16384`) + `VitekCoreBridge.java` hỗ trợ đầy đủ Unicode 4-byte/emoji, `=calc`, `:emoji`, sửa đồng âm, 17 chế độ `TextConverter`, `resume` và `restoreRawKeys` (xác minh 10/10 trên JDK JVM qua `scripts/verify_android_jni.sh`).
  - Thêm ứng dụng Android 100% offline (0 quyền `INTERNET`, không GMS/Firebase): `InputConnectionAdapter`, `TouchInputRouter`, `KeyPlaneView` (Canvas 120Hz + Foldable Split), `SuggestionStripView`, `VitekInputMethodService` (hỗ trợ bàn phím cứng Bluetooth/DeX), `MainActivity` Compose M3 2 tab, `build_rust_android.sh`, F-Droid recipe và CI `android-jni`.
- **Phase 2 Đa nền tảng — Windows TSF COM Text Service (`Apps/windows/vitek-tsf/`):**
  - Thêm adapter C++20 UTF-16 thuần `vitek_tsf_adapter` (0 `SendInput` Backspace giả) + COM TIP `ITfTextInputProcessorEx` (`vitek_tsf.dll`, hỗ trợ `IS_PASSWORD`, `TF_SD_READONLY`, `GUID_TFCAT_TIPCAP_IMMERSIVESUPPORT`), kiểm thử 13/13 kịch bản UTF-16/surrogate-pair (`scripts/verify_windows_tsf.sh`), Winget/Scoop manifests và CI `windows-tsf`.
- **Phase 1 Đa nền tảng — Linux `fcitx5-vitek` addon (MVP):**
  - Thêm adapter C++20 thuần `vitek_fcitx5_adapter` (0 phụ thuộc header Fcitx5) và plugin `InputMethodEngineV2` ([Apps/linux/fcitx5-vitek](Apps/linux/fcitx5-vitek)) liên kết trực tiếp `CoreRust/vitek-core` qua C11 ABI v1: Telex/VNI tự động, `SurroundingText` theo codepoint UTF-8, `CapabilityFlag::Password`/`Terminal`, nhớ `VI/EN` theo ứng dụng, `Tab`/`TabOrSpace`/`AltSpace`, `=calc`, `:emoji`, sửa đồng âm, dấu câu thông minh, sửa từ trước và `{{cursor}}`.
  - Thêm `CMakeLists.txt`, `vitek.conf.in`, `vitek-addon.conf.in`, icon vector `fcitx-vitek.svg`, packaging recipes Arch AUR (`PKGBUILD`) & Nix (`default.nix`), bộ test tích hợp C++20 (`scripts/verify_linux_fcitx5.sh`) và job CI `linux-fcitx5` (`ubuntu-latest`).
- **Phase 0.5 Đa nền tảng — Chốt Kiến trúc Đích & Lõi Rust (`CoreRust/vitek-core`):**
  - Khoá kiến trúc **Spec-Locked Dual-Core, Native Hosts**: 100% Swift 6 Native trên Apple (`macOS`/`iOS`/`iPadOS`) + crate Rust thuần `std` **0 dependency** (`CoreRust/vitek-core`, `cdylib`/`staticlib`/`rlib`) xuất đúng C11 ABI `Sources/CVitekCoreHeaders/include/vitek_core.h` (`VITEK_CORE_ABI_VERSION = 1`) cho Linux, Windows và Android.
  - Bổ sung `scripts/generate_rust_data.py` (`--check` trong CI) sinh `CoreRust/vitek-core/src/generated_data.rs` từ nguồn Swift chuẩn, `CoreRust/vitek-core/tests/golden_spec.rs` (kiểm 100% `spec/test-vectors.json`), `scripts/verify_rust_c_abi.sh` (liên kết C11 `c_smoke.c` với `libvitek_core`) và job CI `rust-core` (Linux + Windows).
- **Phase 0 Đa nền tảng — C11 ABI (`CVitekCore`), Bộ Vector Vàng (`spec/test-vectors.json`) & CI Linux:**
  - Thêm header C11 chuẩn (`Sources/CVitekCoreHeaders/include/vitek_core.h`) và thư viện động thuần Swift 6 không Foundation (`Sources/CVitekCore/VitekCoreABI.swift`, product `VitekCore`) xuất đầy đủ API gõ phím, gõ tắt `{{cursor}}`, `resume`, `restore_raw_keys`, gợi ý (`=calc` 2 đầu ra, `:emoji`, đồng âm), 17 chế độ `TextConverter`, dấu câu thông minh và `InlineCalculator`.
  - Thêm công cụ `vitek-spec` (`--generate` / `--check` / `--verify`) và bộ kiểm thử vàng `spec/test-vectors.json` đối chiếu song song cả Swift API lẫn C11 ABI; thêm `CVitekCoreTests` và smoke test C11 biên dịch/liên kết động thật (`Tests/CVitekCoreSmoke/c_smoke.c` + `scripts/verify_c_abi.sh`).
  - Hỗ trợ `Glibc`/`Musl` trong `vitek-bench` và bổ sung job CI Linux `linux-core` (`swift:6.0-noble`) trong `.github/workflows/ci.yml`.
- **Chọn từ gợi ý 1 phím (`Tab` / `Space`) & tối ưu phím tắt ứng dụng (`SuggestionShortcutPolicy`):**
  - Chuyển phím nhận gợi ý mặc định trên macOS từ `⌥Space` sang **`Tab` (1 phím)**, bổ sung tuỳ chọn **`Tab hoặc Space`** (nhận nhanh khi đang gõ dở, phép tính `=` hoặc emoji `:`; giữ `Tab` cho dự đoán sau dấu cách để không xung đột dấu cách đôi và không động tới ứng viên `.code`) và chế độ cổ điển **`⌥Space`**.
  - Hỗ trợ chuyển chọn gợi ý mượt bằng **`⌥Tab` / `⌥⇧Tab`** hoặc **`⌃N` / `⌃P`**, nhận bằng `Return` sau khi đã chuyển chọn, chọn số trực tiếp **`⌥1–⌥5`**, `Shift+Tab` luôn thuộc ứng dụng và `Esc` ẩn thanh gợi ý gọn (vẫn nhường `Esc` khôi phục phím thô khi đang gõ dấu).
  - Thêm nhóm **Phím tắt nhanh** trong **Cài đặt → Bộ gõ**: tuỳ chỉnh tổ hợp đổi nhanh `VI ↔ EN` (đúp `⌥` / `⌃` / `⇧` / tắt, tự kế thừa cài đặt cũ `quickToggleOptionDoubleTap`), Clipboard và Công cụ chữ/AI (`⌃⌥` / `⌥⇧` / `⌃⇧` / tắt); đồng bộ nhãn phím tắt động trên menu và Cài đặt.
  - Nâng cấp phím tắt nội bộ: **`ClipboardPanel`** (`⌃N`/`⌃P`, `⌘C` chép không dán, `⌘⌫` xoá mục), **`QuickActionPanel`** (`⌃N`/`⌃P`), **`SettingsWindow`** (`⌘1–⌘5` chuyển 5 mục, `⌘N` thêm gõ tắt) và **Magic Keyboard iOS/iPadOS** (`Tab` nhận gợi ý đầu, `⌥1–5` chọn theo số, `Esc` ẩn thanh gợi ý).
- **Mở rộng từ điển, khôi phục dấu 3 từ & tiện ích thông minh:**
  - Mở rộng `BuiltinVocabulary` từ `816 → 936` mục (`666 → 739` từ duy nhất, `rejected: 0`) phủ thêm hội thoại, văn phòng, kỹ thuật, du lịch, giáo dục và y tế.
  - Nâng cấp `DiacriticRestorer` sang bảng chuyển tiếp **bigram/trigram lồng nhau** (không cấp phát chuỗi trong vòng lặp Viterbi DP), hỗ trợ kết hợp trigram từ `PersonalFrequency` và bổ sung bộ cụm 3 từ phổ biến (`số tài khoản`, `báo cáo tài chính`, `chúc mừng sinh nhật`, `xem tại`).
  - Máy tính nhanh `InlineCalculator` trả **đồng thời 2 gợi ý**: kết quả số (`540.000`) và dạng đọc chữ tiếng Việt (`Năm trăm bốn mươi nghìn`).
  - Mở rộng `HomophoneHints` lên 50 cặp dễ nhầm phổ biến (`chỉnh chu → chỉn chu`, `dư giả → dư dả`, `cọ sát → cọ xát`, `chia sẽ → chia sẻ`…).
  - `QuickActionPanel` (`⌃⌥A`) hỗ trợ **lọc trực tiếp không dấu**, khung cố định không giật kích thước và bổ sung 3 công cụ có sẵn (đổi kiểu dấu `hoà`/`hòa`, tạo URL slug không dấu).
  - `SuggestionPanel` hiển thị ký hiệu trực quan nhẹ cho gợi ý phép tính (`=`) và sửa lỗi/teencode (`sparkles`).
- **Hoạch định lộ trình đa nền tảng:** bổ sung [docs/MULTIPLATFORM-ROADMAP.md](docs/MULTIPLATFORM-ROADMAP.md) cho **Linux (`fcitx5-vitek`, `ibus-vitek`)**, **Windows (`TSF` + WinUI 3, `x64`/`ARM64`)** và **Android (`InputMethodService` Canvas 120Hz, 0 quyền `INTERNET`)** kèm kiến trúc C ABI (`CVitekCore`) và bộ kiểm thử vàng đa nền tảng.
- **Công cụ chữ offline mở rộng (`TextConverter`):** chuẩn hoá teencode (`TeencodeNormalizer`), khôi phục dấu tiếng Việt ngoại tuyến (`DiacriticRestorer` Viterbi unigram/bigram/trigram không cần Apple Intelligence), tự thêm dấu câu & viết hoa (`SmartPunctuation`), chuyển Telex/VNI gõ nhầm (`retroConvertToVietnamese`), dọn định dạng PDF/Web (`cleanDocumentFormatting`), đọc số thành chữ (`VietnameseNumbers`) và đổi kiểu dấu `hoà ↔ hòa` (`normalizeToneStyle`) — đưa vào menu macOS, bảng `⌃⌥A`, nút công cụ chữ trên iOS và `TextTransformIntents` (`ConvertVietnameseTextIntent`).
- **Macro & gói gõ tắt mới:** biến động `{{uuid}}`, `{{cursor}}` (đặt con trỏ đúng vị trí sau khi bung trên cả macOS lẫn iOS), `{{clipboard}}`, `{{weekday}}`, `{{iso_date}}`; các `ShortcutPack` có sẵn (công sở, kỹ thuật, chuẩn hoá chat) tránh trùng từ tiếng Việt phổ biến.
- **Tự học từ tiếng Anh khi nhấn Esc (`EnglishAutoLearner`):** **mặc định tắt**, chỉ học sau 2 lần Esc liên tiếp, chặn tuyệt đối các chuỗi phím modifier Telex (`dd`, `uw`, `as`…) không làm mất khả năng gõ `đ`/`ư`/`á`.
- **Gợi ý tiện ích mới (`WordPrediction`):** máy tính nhanh tại con trỏ (`=45k*12`, `InlineCalculator`), shortcode Emoji kiểu `:cuoi` (tra bằng prefix index O(1)), gợi ý sửa đồng âm 2 từ (`HomophoneHints`) và gợi ý mở rộng gõ tắt trực tiếp.

### Sửa lỗi, hợp nhất kiến trúc & tăng tốc
- **Chống sửa nhầm từ thật & tiếng Anh:** `TeencodeNormalizer` live chỉ dùng ánh xạ không mơ hồ (`Options.live`), không sửa âm tiết tiếng Việt đã hợp lệ chính tả, còn các viết tắt mơ hồ (`dk`, `dc`…) xuất hiện dưới dạng gợi ý trên thanh ứng viên thay vì tự thay tại Space; `DiacriticRestorer` và `retroConvertToVietnamese` dùng `CommonEnglishWords` bảo vệ câu/từ tiếng Anh; `SmartPunctuation` sửa nhận diện câu khẳng định (`không sao`, `không có gì`, `dầu`) và bảo vệ URL/viết tắt (`github.com`, `e.g.`, `i.e.`, `v.v.`); `VietnameseNumbers`/`InlineCalculator` phân biệt đúng thập phân `1,5` và dấu ngàn `1.000`, từ chối ngày/phiên bản `1.2.3`/`2026.12.03`.
- **Đồng nhất hai host & sửa lỗi bàn phím iOS:** thêm `LanguageModeResolver` và `TouchInputRouter` dùng chung trong `VitekSession`; thứ tự ưu tiên ngôn ngữ rõ ràng (danh sách loại trừ luôn thắng `perAppModes`); iOS dùng đa chạm theo từng `UITouch` (`isMultipleTouchEnabled = true`), accent strip chọn bằng một ngón không gõ thừa chữ gốc, Backspace giữ nhấn không xóa dư ký tự khi nhả; nhận diện `expectedReplacedSuffix` trước khi thay ứng viên; dùng `UIPasteControl` không cần Full Access và bỏ đọc `.string` ngầm khi mở bàn phím; mở lại nút công cụ chữ `textTools` trên thanh bàn phím; CoreML `inferredDomain` chuyển ra khỏi MainActor.
- **Bảo vệ document trên macOS:** mọi thay thế thông minh (smart punctuation, ứng viên có thay vùng) đi qua `DocumentSession.replaceVerifiedSuffix` và chỉ chạy khi `reconcile` còn `intact`; bypass `IsSecureEventInputEnabled()` không học từ/gợi ý; `applyAppLanguage` đi qua `DocumentSession` không làm mất lệnh `setVietnamese`; `perAppModes` không đè danh sách luôn gõ tiếng Anh; sửa double-Option bị nhầm khi có phím xen giữa.
- **Quyền riêng tư & iCloud opt-in:** `iCloudSyncEnabled` và các sub-toggle mặc định **tắt** trên cả hai nền tảng; `CloudSyncEngine` dùng revision đơn điệu + danh sách authoritative (không hồi sinh mục đã xoá, chống lệch giờ, xoá key KVS khi tắt sub-sync, giới hạn quota); thêm `ubiquity-kvstore-identifier` chung macOS/iOS; bộ lọc bí mật Clipboard mở rộng (`JWT`, `Bearer`, `KEY=...`, private key) áp dụng cả cho merge từ cloud; dừng poll pasteboard khi tắt lịch sử Clipboard.
- **Bảo mật cập nhật & phát hành:** Updater bắt buộc có file `.dmg.sha256` (fail-closed) và kiểm `SecStaticCode` trên cả bộ cài lẫn `viTek.app`; `Casks/vitek.rb` ghim SHA-256 thật, thêm `uninstall`, bỏ `xattr` gỡ quarantine; `Installation.pruneStaleRegistrations` chỉ chạy cho đường dẫn cài chuẩn (không phá bản cài khi chạy smoke test tạm); `release.yml` khoá tag == `VERSION`, cấm `--clobber` và bản tag ad-hoc, tự cập nhật Cask SHA-256; `appstore.yml` mặc định dry-run.
- **Tối ưu đường nóng zero-allocation & cache gợi ý/gõ tắt:**
  - `VitekEngine`: đóng gói `UInt64` cho `Orthography` (`packedOnsets`, `completePacked`), nạp quá tải `[Letter]` trực tiếp (bỏ `.map(\.form)` & `Array(slice)`), chuyển `Glyphs.character` sang `switch` trực tiếp `O(1)`, tối ưu `Spelling.word(_:continues:)` / `lookupKey` với fast-path ASCII và loại bỏ mảng trung gian trong `Composer.applyHornOrBreve`.
  - `VitekSession` & macOS: fast-path ASCII trong `TextConverter`, tiền quét zero-allocation và guard hình thái học trong `TeencodeNormalizer`, **cache prefix `O(1)` (`topKeysByPrefix`) + `withClipboardProvider`** trong `Shortcuts` & `SettingsStore`, gộp trích token ngữ cảnh 1 lần trong `WordPrediction`/`SemanticRanker`.
  - **Số đo trước → sau (`-c release`):** `default+autoDetect` p99 **`10,38 → 7,83 µs`** (−25%, mean `2,32 → 1,87 µs`), `teencode+autoDetect` p99 **`19,67 → 12,54 µs`** (−36%, mean `3,06 → 2,24 µs`), `candidateExpansions(1000)` **`120,61 → 8,90 µs`** (**13,6× nhanh hơn**), `vitek-prediction-bench` p50 **`29,67 → 22,04 µs`** / p99 **`89,79 → 73,21 µs`** dù từ vựng tăng từ 816 lên 936 mục.
  - **Mở rộng `vitek-eval` lên 7 suite / 77 ca (đạt 100%):** thêm `diacritic_restoration`, `teencode_normalization`, `smart_punctuation`, `glide_and_utilities`; bổ sung cổng micro-budget vào `vitek-bench`.
- **Hiệu năng & cổng CI thật:** cache `shortcutTable` trên iOS, index `EmojiSuggestions` (`:shortcode` giảm từ ~776 µs xuống **8,96 µs** CPU), tối ưu `candidateExpansions` bằng bucket `O(1)` + binary search fallback và pre-index personal unigrams cho glide/diacritic restorer; `vitek-bench` đo đường `.character` bằng CPU thread time có `exit(1)` và chạy trong CI; CI chạy thật iOS UI tests, KeyboardLab trên simulator cô lập, test `site/` đối chiếu hàng trăm vector từ `VitekEngine` và kiểm `SOURCES.md`.
- **Gỡ module lịch sử không dùng:** loại `DirectEditor`, `DirectTypingProbe`, `NativeCompositionWriter` khỏi `VitekSession` để tránh nhầm với `DocumentSession`; nối các bài QA `Tests/macOSCompatibility` vào `scripts/run_macos_compatibility_checks.sh` chạy trong CI.

---

## `20261128.1.001` *(iOS `20261128.1.1`)*

### Khắc phục Triệt để Lỗi Mất Bộ Gõ, Dọn Trùng LaunchServices & Giảm CPU Nền Về 0%
- **Chấm dứt rò rỉ trạng thái `VI / EN` giữa các ứng dụng (`SettingsStore` & `AppModeMonitor`):** Chuyển đổi giữa Terminal/IDE và trình duyệt không còn ghi đè cờ `vietnameseEnabled` toàn cục; cho phép nhấn đúp `⌥⌥` bật tạm Tiếng Việt ngay trong các ứng dụng mặc định Tiếng Anh.
- **Tự phục hồi đăng ký bộ gõ & dọn bản trùng LaunchServices (`InputMethodHealth`, `Installation`, `Info.plist`):** Bổ sung `TISInputSourceID` tường minh, tự động huỷ đăng ký các bản build/DMG trùng trong LaunchServices để macOS `HIToolbox` luôn giữ `viTek` trong `AppleEnabledInputSources`, tự kiểm tra sau khi máy thức dậy (`didWakeNotification`) và thêm mục **“Làm mới kết nối bộ gõ”** ngay trên menu thanh trạng thái.
- **Nhận diện chính xác WebKit / XPC / Spotlight (`VitekInputController`):** Khi vùng nhập liệu trả về `bundleIdentifier` rỗng hoặc dạng `com.apple.WebKit.*`, viTek tự truy vấn lại đúng ứng dụng đang hoạt động phía trước.
- **Giảm tải CPU nền từ ~6% xuống 0% (`DynamicIslandPanel`):** Thay thế bộ theo dõi `.mouseMoved` toàn cục bằng một dải `NSTrackingArea` siêu nhẹ đặt đúng dưới mép Notch vật lý.

---

## `20261127.1.001` *(iOS `20261127.1.1`)*

### Notch & OLED Dynamic Island trên macOS + Nhớ Chế độ Theo Từng Ứng dụng
- **Notch & OLED Dynamic Island (`ScreenCutoutGeometry` & `DynamicIslandPanel`):** Tự động nhận diện phần khuyết vật lý của MacBook (Notch tai thỏ, viên thuốc Dynamic Island trên màn Tandem OLED, hoặc viên thuốc nổi trên màn hình rời) với nền đen tuyệt đối `#000000`.
- **Nhớ chế độ `VI / EN` riêng từng ứng dụng (`AppModeMonitor`):** Tự lưu trạng thái Việt/Anh bạn chọn cho từng ứng dụng (`⌘Tab` sang Terminal tự về `EN`, quay lại Safari/Zalo tự về `VI`) và hiển thị cánh mở rộng ngắn trên Notch/Dynamic Island khi chuyển.
- **Thông báo “Đã chép” (`⌘C`) & Ngăn kéo Clipboard từ Notch (`⌃⌥V` / Hover):** Hiển thị nháy nhanh nội dung vừa sao chép (hoặc cảnh báo bỏ qua mật khẩu bảo mật) ngay trên Island; trượt mở ngăn kéo Clipboard trực tiếp từ đáy Notch/Dynamic Island (hỗ trợ cả tuỳ chọn giữ chuột 320 ms hoặc quay về cạnh con trỏ trong Cài đặt).
- **Tinh gọn ứng dụng iOS về đúng 2 tab cốt lõi (`Bàn phím` & `Cài đặt`)** và thu gọn thanh công cụ trên bàn phím.

---

## `20261126.1.003` *(iOS `20261126.1.3`)*

### Đồng bộ Giao diện Tối giản Toàn macOS & Tăng Độ Chính Xác Gõ Song Ngữ
- **Tối giản `QuickActionPanel` (`⌃⌥A`), `SuggestionPanel` & `ModeIndicatorPanel`:** Chuyển bảng công cụ chữ & AI nhanh (`⌃⌥A`) sang kiến trúc `@Observable` 1 cột gọn nhẹ (`348 pt`, 0 lần resize khi di chuyển `↑`/`↓` hay hover), rút gọn `ModeIndicatorPanel` sang kích thước cố định `0 ms` và bỏ qua cập nhật thừa ở `SuggestionPanel` khi từ gợi ý + con trỏ không đổi.
- **Tinh gọn dòng danh sách trong `ClipboardPage`:** Lược bỏ huy hiệu màu & thẻ phân loại trùng lặp để đồng nhất với popup Clipboard mới.
- **Bảo vệ từ ngắn lập trình hay xung đột Telex (`VitekEngine` & `vitek-eval`):** Bổ sung bảo vệ cho `docs`, `cors`, `diff`, `buff` (giữ nguyên hành vi undo chủ động của `off`), bổ sung `seen`/`boom` vào nhóm khử mơ hồ theo ngữ cảnh ANE, và mở rộng bộ đánh giá tự động `vitek-eval` lên 42 trường hợp đạt 100%.

---

## `20261126.1.002` *(iOS `20261126.1.2`)*

### Tinh gọn Giao diện Tối giản & Tối ưu Hiệu năng Runtime
- **Thiết kế lại Popup Clipboard (`⌃⌥V`) tối giản 1 cột (`396 × 364 pt`):** Loại bỏ hoàn toàn lỗi vỡ dòng / méo nút lọc khi danh sách rỗng, bỏ khung preview 2 cột cồng kềnh và các nhãn thừa; chuyển sang kiến trúc `@Observable` cố định kích thước giúp nhấn `↑`/`↓`, di chuột và lọc trực tiếp đạt **0 lần resize panel, 0 lần dựng lại view**.
- **Tự động bỏ qua khóa bí mật / API token (`ClipboardMonitor`):** Bộ lọc nhẹ không dùng regex bỏ qua các chuỗi dạng `*_SECRET`, `*_TOKEN`, `*_PASSWORD`, `SecretKey`, `sk-`, `ghp_`, `PRIVATE KEY` ngay cả khi ứng dụng nguồn không gắn cờ `ConcealedType`.
- **Tinh gọn Cửa sổ Cài đặt macOS (7 → 5 mục) & iOS:** Gộp *Kiểu gõ* và *Thói quen gõ* thành **Bộ gõ**, đưa tuỳ chọn nâng cao vào `DisclosureGroup` đóng mặc định, bỏ banner tiêu đề lặp lại và thay dải lọc glass trong `ClipboardPage` bằng segmented control chuẩn macOS; lược bỏ các thẻ dư thừa trên màn hình chính iOS.
- **Tối ưu luồng gõ phím (`SettingsStore`):** Chuyển tra cứu ứng dụng loại trừ sang `Set<String>` `O(1)` và gom (coalesce/debounce) các lần ghi `UserDefaults` cho thói quen gõ & tần suất từ cá nhân ra khỏi luồng gõ phím chính.

---

## `20261126.1.001` *(iOS `20261126.1.1`)*

### Chống Đảo Phím >100 WPM, Gõ Lướt Tiếng Việt, iPad Pro Layout & Đồng bộ Liquid Glass
- **Khôi phục đảo thứ tự phím khi gõ cực nhanh (`smartTypoRecovery` trong `VitekEngine`):** Tự động phục hồi tất định các cặp phụ âm cuối và vần trượt tay ở tốc độ >100 WPM (`tieegns` / `tiegnes` → `tiếng`, `dduowgnf` → `đường`, `mihnf` → `mình`, `thafhn` → `thành`, `bahcj` → `bạch`, `nguwiof` / `nguiowf` → `người`) chỉ khi từ mang dấu tiếng Việt hợp lệ, bảo toàn 100% từ tiếng Anh (`signs`, `designs`, `john`) và thao tác huỷ dấu lặp (`tesst` → `test`).
- **Gõ lướt nối chữ tiếng Việt (`GlideDecoder` + Vệt sáng Liquid Glass 120Hz):** Bộ giải mã đường lướt thuần Swift không dùng Foundation, kết hợp ngữ cảnh câu và tần suất cá nhân để lướt nhanh một tay kèm khả năng chạm 1 lần trên thanh gợi ý để đổi từ đồng âm.
- **Bố cục iPad Pro Chuyên biệt (iPadOS 26 Full Layout):** Bổ sung phím `⇥ Tab`, cặp dấu `; / :`, `, / !`, `. / ?` trực tiếp trên mặt chữ và phím ẩn bàn phím `⌨️▾`; tự động thu gọn thông minh khi chuyển sang **Floating Keyboard** (`< 660 pt`).
- **Đồng bộ 100% Liquid Glass trên macOS & Widget iOS 26:** Nâng cấp trang **Gõ tắt (`ShortcutsPage`)**, cửa sổ bộ cài **`Cài viTek.app` (`InstallerApp`)** và **Widget Màn hình chính / Màn hình khoá (`TypingWidget`)** (thêm lối tắt mở thẳng **Clipboard** & **AI Viết**).
- **Tự động hoá kiểm định chất lượng (`scripts/verify_appstore.sh` & `scripts/run_keyboard_lab.sh`):** Kiểm tra tiêu chuẩn xét duyệt App Store Connect (`RequestsOpenAccess=false`, `PrivacyInfo.xcprivacy`, icon 1024×1024 không alpha, dung lượng `viTekKeyboard.appex`) và tự động chạy bộ kiểm thử bàn phím phần mềm `KeyboardLab`.

---

## `20261125.1.005` *(iOS `20261125.1.5`)*

### Kiến trúc lại Bộ Render Bàn phím iOS 26 Liquid Glass & Tối ưu Tốc độ 120Hz
- **Render trực tiếp `< 0,5 ms` không dùng Auto Layout (`KeyboardViewController`):** Thay thế toàn bộ 5 tầng `UIStackView` và hơn 150 ràng buộc Auto Layout bằng bộ nhớ đệm phím tái sử dụng (`LiquidKeyCapButton` + `SymbolCache` + `shadowPath` tính sẵn), xoá bỏ hoàn toàn việc huỷ/tạo lại `UIButton` khi gõ gợi ý từ hoặc chuyển trang `ABC ↔ 123 ↔ #+=`.
- **Độ trễ chạm `0 ms` & Trượt chọn phím liền kề:** Xoá hiệu ứng mờ trễ `150 ms` của `UIButton.system`, bổ sung vùng nhận chạm mở rộng giữa khe phím (`hitSlop`) và theo dõi ngón tay trượt trực tiếp sang phím kế bên kèm bóng phóng đại **Liquid Glass (`UIGlassEffect`)** không bao giờ bị cắt ở hàng phím trên cùng.
- **Loại bỏ nghẽn luồng chính khi đang gõ:** Chuyển toàn bộ truy vấn `UIPasteboard` sang bộ nhớ đệm sự kiện và đưa suy luận miền `CoreML` ra luồng nền bất đồng bộ để luồng chính luôn đạt 120Hz mượt mà.
- **Bố cục chuẩn công thái học Apple iOS 26:** Đồng nhất tuyệt đối chiều rộng phím chữ trên cả 3 hàng (`Q–P`, `A–L`, `Z–M`), chuyển nút `VI/EN` và công cụ nhanh lên thanh viên nang Liquid Glass phía trên để trả lại phím **Dấu cách rộng chính giữa (~55% bề ngang)**.
- **Thiết kế lại ứng dụng iOS (`ViTekApp` & `WritingView`) chuẩn iOS 26 Liquid Glass:** Thanh Tab thu gọn thông minh (`tabBarMinimizeBehavior(.onScrollDown)`), thẻ Hero `.glassEffect`, dải điều khiển `GlassEffectContainer`, ô gõ thử trực tiếp và hệ thống huy hiệu màu chuẩn Cài đặt iOS.

---

## `20261125.1.004` *(iOS `20261125.1.4`)*

### Nhân gõ Tiếng Việt & Khử mơ hồ ngữ cảnh ANE
- **Chuyển đổi mượt nguyên âm ghép hai chiều (`uô ↔ ươ`):** Cho phép đổi trực tiếp `uô → ươ` bằng `w` (`tuoongw` → `tương`, `muooiwf` → `mười`) và `ươ → uô` bằng `o` (`tuowngo` → `tuông`, `muowifo` → `muồi`) mà không cần xoá gõ lại.
- **Mở rộng gõ nhanh `w` (`yw` / `uyw` → `yê` / `uyê`):** Đồng bộ với `viw → viê`, hỗ trợ `ywus` → `yếu`, `quywts` → `quyết`, `chuywnj` → `chuyện`, `nguywnx` → `nguyễn` (nhấn `ww` hoàn tác về phím thô).
- **Mô hình ANE Core ML mở rộng (`NeuralContextScorer`):** Huấn luyện lại `VitekLanguageContext.mlmodelc` và `VitekDomainClassifier.mlmodelc` trên **260 mẫu câu song ngữ MIT** (chỉ `20 KB` mỗi mô hình, suy luận bất đồng bộ ngoài luồng phím nóng trên Neural Engine) kết hợp `SemanticRanker` xếp hạng ngữ nghĩa dài hạn và bộ đo kiểm `vitek-eval`.

### Thanh tác vụ chữ & Apple Intelligence tại con trỏ (`⌃⌥A`) & Gợi ý Gõ tắt
- **Quick Action Palette (`⌃⌥A` trên macOS):** Bảng nổi Liquid Glass ngay tại con trỏ (`QuickActionPanel`), hỗ trợ thay thế trực tiếp văn bản đang bôi đen bằng 5 tác vụ **Apple Intelligence `@Generable` trên thiết bị** (*Khôi phục dấu tiếng Việt*, *Sửa chính tả đồng âm*, *Chuẩn hoá lịch sự công sở*, …) cùng công cụ sửa font Unicode NFC, bỏ dấu, đổi hoa/thường chỉ bằng phím `1–7`.
- **Tự động phát hiện gợi ý gõ tắt (`SuggestedShortcut`):** Khai phá các cụm 2–3 từ lặp lại trong `PersonalFrequency` thành chữ tắt an toàn không trùng âm tiết tiếng Việt hay từ tiếng Anh (`"cảm ơn bạn"` → `cob`, `"tài khoản"` → `tk`) để thêm chỉ với 1 cú nhấp trên macOS & iOS.

### Giao diện Clipboard Liquid Glass Swift 27 & Tư thế Bàn phím Gập (Duo)
- **Thiết kế lại Clipboard Swift 27 (`GlassCornerStyle.rounded(16)` & `GlassEffectContainer`):** Khắc phục triệt để lỗi bo tròn quá mức làm cắt góc chữ và mất dấu tiếng Việt chồng tầng; đồng bộ trang Cài đặt Clipboard sang `.settingsForm()` liền mạch kèm huy hiệu phân loại thông minh (URL, Email, SĐT, OTP, Mã màu, Code) và Smart Paste Chip.
- **Tối ưu tư thế màn hình gập (`KeyboardPosture`):** Bàn phím iOS/iPadOS tự thích ứng từ màn ngoài gọn sang màn mở rộng chia đôi kèm **Cầu nối trung tâm 3 chế độ** (Rê con trỏ 2D, Numpad `3×4`, Clipboard nhanh).

---

## `20261125.1.003` *(iOS `20261125.1.3`)*

### Quản lý Clipboard & Đồng bộ iCloud mở rộng
- **Clipboard Manager đa nền tảng (`ClipboardHistory`):** Lưu tới 25 mẫu ghim và 25 mục sao chép gần đây; tìm kiếm tiếng Việt không phân biệt dấu (`"viet nam"` → `"Việt Nam"`), tự động bỏ qua dữ liệu nhạy cảm từ trình quản lý mật khẩu trên macOS (`ConcealedType` / `TransientType`).
- **Dán nhanh mọi nơi:** Bảng nổi Liquid Glass **`⌃⌥V`** trên macOS (nhấn phím `1–9` hoặc click để dán, giữ nguyên `Esc` đóng), tab **Clipboard** trong ứng dụng iOS và nút **`📋`** ngay trên thanh gợi ý bàn phím iOS/iPadOS.
- **Đồng bộ iCloud mở rộng (`CloudSettingsSync`):** Tự động hợp nhất mẫu **Clipboard đã ghim**, tuỳ chọn **Clipboard gần đây** (mặc định tắt để giữ riêng tư) và **Từ vựng cá nhân đã học** giữa Mac, iPhone và iPad.

### Tối ưu Luồng Gõ & Tiên đoán thông minh hơn
- **Bộ nhớ ngữ cảnh 3 từ (Trigram) trong `PersonalFrequency`:** Xếp hạng gợi ý chính xác hơn dựa trên hai từ liền trước, đồng bộ top từ/cụm cá nhân qua iCloud.
- **Gợi ý mở rộng Gõ tắt trực tiếp (`Shortcuts`):** Khi đang gõ chữ tắt trên macOS/iOS, cụm mở rộng xuất hiện ngay đầu thanh gợi ý.
- **Chọn nhanh gợi ý bằng `⌥ Space` (macOS):** Bấm `⌥ Space` để chèn ngay từ gợi ý đầu tiên bên cạnh `⌥ 1–5`.

---

## `20261125.1.002` *(iOS `20261125.1.2`)*

### Phân phối & Cập nhật macOS
- **Cập nhật 1 chạm xác minh SHA-256:** Nâng cấp `UpdateChecker` & **Cài đặt → Giới thiệu** để tải trực tiếp `.dmg` từ GitHub Releases, đối chiếu mã băm `SHA-256`, xác minh bundle `Cài viTek.app` và khởi chạy cập nhật nguyên tử.
- **Homebrew Cask chính thức:** Bổ sung `Casks/vitek.rb` và tự động sinh file cask chuẩn có mã `SHA-256` kèm tên tệp DMG chuẩn (`viTek-<version>.dmg`) trong workflow phát hành.

### Cộng đồng & Trang giới thiệu
- **GitHub Pages tương tác (`site/` + `.github/workflows/pages.yml`):** Trang giới thiệu trực quan kèm bộ gõ thử **Telex & VNI trực tiếp trên trình duyệt**, thông số hiệu năng Apple Silicon và liên kết tải phiên bản mới nhất.
- **Bộ tài liệu Open Source song ngữ:** Thêm `README.en.md`, `SECURITY.md`, `CHANGELOG.md`, cập nhật `docs/INSTALL.md` và mẫu Issue báo cáo trường hợp gõ tiếng Việt / tiếng Anh (`typing_case.md`).

### Trải nghiệm gõ macOS, iOS & Engine
- **HUD `VI ↔ EN` Liquid Glass (macOS):** Hiển thị chỉ báo nổi nhỏ (`ModeIndicatorPanel`, tự ẩn sau 0,65s) khi nhấn đúp `⌥` đổi nhanh chế độ Việt/Anh (có nút bật/tắt trong Cài đặt).
- **Công cụ chữ nhanh & Bàn phím cứng (iOS/iPadOS):** Thêm nút `Aa` trên thanh gợi ý bàn phím (`Sửa lỗi font`, `Bỏ dấu`, `CHỮ HOA`, `chữ thường`, `Viết Hoa Đầu Từ`, `Unicode NFC`) và hỗ trợ gõ tiếng Việt/Telex/VNI trực tiếp trên **bàn phím cứng / Magic Keyboard** (`pressesBegan`, phím `Esc` hoàn tác thô).
- **Khử mơ hồ Anh–Việt & Từ vựng:** Mở rộng ngữ cảnh `TypingHabits` (`been`, `soon`, `noon`, `lose` cùng các từ gợi ý tiếng Việt không dấu an toàn) và bổ sung cụm từ thông dụng vào `BuiltinVocabulary`.

---

## `20261125.1.001` *(iOS `20261125.1.1`)*

- Ra mắt công khai **viTek** theo giấy phép **MIT Open Source** trên kho mới `luongbinhf/viTek` với quy tắc phiên bản **`YYYYMMDD.X.YYY`**.
- Thiết kế linh vật **Cú Lạc viTek**, biểu tượng ứng dụng macOS (`AppIcon.icns`) và iOS (`1024×1024` không alpha).
- Khung cài đặt `.DMG` kéo thả trực quan với nền Retina đa phân giải, phím tắt `Applications` và giao diện SwiftUI làm mới trên macOS, iOS & iPadOS.
