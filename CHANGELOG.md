# Nhật ký Thay đổi (Changelog)

Mọi bản phát hành của **viTek** sử dụng quy tắc phiên bản **`YYYYMMDD.X.YYY`** (`macOS` / `GitHub Releases`) và dạng rút gọn bỏ số `0` đệm đầu (`YYYYMMDD.X.Y`) trên **iOS App Store Connect**.

---

## `20261228.1.001` *(iOS `20261228.1.1` — Sẵn sàng phát hành, chờ cấu hình secrets ký số)*

### Phase 4 E2EE Sync (`.viteksync` v1), Linux `ibus-vitek` & Windows Overlay / `viTekSettings.exe`
- **Đồng bộ mã hoá đầu cuối E2EE `.viteksync` v1 (0 thư viện ngoài):** Triển khai chuẩn **PBKDF2-HMAC-SHA256 (210.000 vòng) + ChaCha20-Poly1305 AEAD** với CSPRNG hệ điều hành, AAD khoá header JSON và kiểm chứng Poly1305 hằng thời gian đồng nhất từng byte giữa Swift 6 không Foundation (`VitekEncryptedBackup.swift`) và Rust `std` (`encrypted_backup.rs`). Xuất thêm **ký hiệu #29–#30 C11 ABI v1** (`vitek_backup_encrypt`, `vitek_backup_decrypt`). Tích hợp đồng bộ thư mục / WebDAV HTTPS trên **macOS**, **iOS**, **Linux (`fcitx5-vitek` & `ibus-vitek`)**, **Windows (`vitek-tsf` & `viTekSettings.exe`)**, **Android SAF (giữ nguyên 0 quyền `INTERNET`)** và **`vitek` CLI** (`--backup-encrypt`, `--backup-decrypt`, `--sync-folder`, `--sync-webdav`).
- **Linux `ibus-vitek` (`Apps/linux/ibus-vitek`):** Bổ sung engine IBus C++20 đầy đủ cho GNOME / Ubuntu / Fedora (mặc định không gạch chân, tắt gợi ý, tự bỏ qua `Password`/`PIN`/`Terminal`, nhớ `VI/EN`, gõ tắt `{{cursor}}`, `=calc`, `:emoji`, 4 gói từ vựng chuyên ngành, `.vitekbackup`/`.viteksync` E2EE), CI job **`linux-ibus`** (**11/11 job CI**) và đóng gói tarball `.tar.gz` trong `release.yml`.
- **Windows TSF Floating Overlay & `viTekSettings.exe`:** Thêm thanh gợi ý nổi Win32 không chiếm focus (`WS_EX_NOACTIVATE`, bo góc Win 11, tự theo Light/Dark), hot-reload cài đặt qua mtime (`TsfSettingsStore`), sửa đồng bộ phím tắt `Alt+Shift+V` ở `OnTestKeyDown`, và ứng dụng cài đặt Win32 native `viTekSettings.exe` (Mica/Dark titlebar, 4 gói chuyên ngành, sao lưu & đồng bộ E2EE).
- **Sẵn sàng phát hành `20261228.1.001`:** Nâng cấp `scripts/version.sh` đồng bộ tự động **10 tệp** (`VERSION`, macOS/iOS xcconfig, `Casks/vitek.rb`, `VitekCoreABI.swift`, Arch `PKGBUILD`, Nix `default.nix`, Winget, Scoop, F-Droid); gia cố `release.yml` (keychain tạm macOS + notarytool tự động, tarball `ibus-vitek`, tuỳ chọn ký Authenticode Windows); thêm `scripts/check_release_readiness.sh` và [docs/RELEASE-CHECKLIST.md](docs/RELEASE-CHECKLIST.md).
- **Golden Spec:** Mở rộng `spec/test-vectors.json` lên **1.116 vector vàng** (gồm 5 vector E2EE `.viteksync` v1, 100% Swift ↔ `CVitekCore` ↔ Rust).

### Đại tu Cốt lõi: Không Gạch chân · Tiên đoán Tinh gọn · Tiếng Việt Chuẩn xác ([CORE-EXPERIENCE-ROADMAP.md](docs/CORE-EXPERIENCE-ROADMAP.md))
- **Phase C — 4 Gói từ vựng chuyên ngành tuỳ chọn (`tech`, `finance`, `legal`, `medical`):** Thêm `DomainVocabularyPack` (144 cụm từ chuyên ngành tự soạn MIT + 65 thuật ngữ tiếng Anh bảo vệ Telex như `terraform`, `offshore`, `affidavit`, `arrhythmia`), cache lock-free không `Foundation` (`PackLexiconCache` / Rust `OnceLock[15]`), mặc định tắt (`mask == 0`). Xuất **`vitek_session_set_vocabulary_packs`** (ký hiệu **#28 C11 ABI v1**), nối đầy đủ **macOS, iOS, Linux Fcitx5, Windows TSF, Android JNI + Compose M3, `vitek --packs` CLI** và đồng bộ qua `.vitekbackup` v1. Mở rộng `spec/test-vectors.json` lên **1.111 vector vàng** và `vitek-eval` lên **12 suite / 210/211 (99,53%, `domain_packs_heldout` 8/8 = 100%)**.
- **CI/CD đa nền tảng:** Sửa xanh **10/10 job CI** (`ci.yml`) trên macOS, iOS Simulator, Linux Swift 6, Rust Ubuntu/Windows, `fcitx5-vitek`, `vitek-tsf` và Android JNI; mở rộng **`release.yml`** đóng gói tự động **macOS DMG + Cask**, **Linux `fcitx5-vitek` `.tar.gz`**, **Windows TSF `.zip`** và **Android đa ABI `.apk`** (kiểm tra 0 `INTERNET`) kèm `SHA256SUMS.txt` (dry-run 5/5 xanh).
- **0 gạch chân mặc định trên macOS, iOS, Windows & Android:** Gỡ bỏ gạch chân ép trên Chromium/Electron trong `VitekInputController.markedText`; Windows `vitek-tsf` chuyển sang diff UTF-16 trực tiếp (`use_composition_underline = false`, 0 `ITfComposition`, 0 `SendInput`, 15/15 test); Android thêm `DirectCommittedState` dùng `deleteSurroundingText + commitText` (bỏ `setComposingText`).
- **Tiên đoán yên tĩnh & không nhấp nháy:** Tắt gợi ý mặc định trên **cả 5 nền tảng**; sửa lỗi ẩn/hiện nhấp nháy ở `scheduleSuggestions()` macOS (debounce 65/130 ms); bỏ `NSSpellChecker` khỏi `WordCompletions.swift`; bật chế độ `completePhrases: true` (gợi ý cụm 2–3 từ hoàn chỉnh và chặn ồn tiền tố 2 chữ không dấu / từ trọn vẹn) trên cả Swift lẫn Rust.
- **Vốn từ, sửa chính tả toàn câu, hoàn thiện câu & `SmartPunctuation` v2 (Swift ↔ Rust 100%):** Mở rộng `BuiltinVocabulary` (**936 → 2.078 mục / 1.011 từ duy nhất**, `0` rejected); sửa lỗi dead-code `HomophoneHints` 3 từ và mở rộng **50 → 314 cặp** sạch; bổ sung `HomophoneHints.proofread(_:)` + 2 chế độ chuyển đổi ngoại tuyến (`proofreadSpelling` / `17`, `polishVietnameseSentence` / `18`) nối vào `QuickActionPanel`, menu macOS, menu `Aa` iOS và `AppIntents`; nâng điểm trigram cá nhân `PersonalFrequency` (`15_000`) và ưu tiên từ hoàn tất trên ngữ cảnh 3 từ (`phraseBonus`); tinh chỉnh `SmartPunctuation` v2 (bóc từ hô gọi, chặn câu bất định/nhượng bộ/gián tiếp/`không hề`/`chưa từng`/`mấy hôm nay`, gỡ va chạm `tôi chưa`/`tới chưa`, phát hiện câu hỏi `A hay B`, `ai`/`nào` cuối câu).
- **Mở rộng ABI v1, `.vitekbackup` v1 tombstone-safe trên cả 5 OS + CLI & tổ chức lại codebase:** Xuất `vitek_session_suggest_ex(..., complete_phrases, ...)` cùng `vitek_backup_validate_and_normalize` / `vitek_backup_merge` (tổng **27 ký hiệu C11 ABI v1**) cho Linux Fcitx5 (16/16), Windows TSF (17/17) và Android JNI (12/12); mirror `VitekBackupBundle` JSON v1 **khớp từng byte** giữa Swift và Rust (`CoreRust/vitek-core/src/storage/backup.rs`) kèm **tombstone chống hồi sinh** (`deletedShortcuts`, `deletedCustomEnglishWords`, `deletedPinnedClipboard`, tự động lọc secret & OTP), nối đầy đủ trên **macOS**, **iOS**, **Linux**, **Windows**, **Android (SAF)** và **`vitek` CLI** (`--proofread`, `--polish`, `--backup-validate`, `--backup-merge`); sắp xếp lại `Sources/VitekSession/`, `Tests/VitekSessionTests/`, `CoreRust/vitek-core/src/`, `Apps/macOS/viTek/` và `Apps/Shared/` theo từng miền chức năng; tối ưu đường nóng `PredictionLexicon`/`WordPrediction`/`Spelling`.
- **Đồng bộ kiểm thử & benchmark:** `spec/test-vectors.json` tăng lên **1.098 vector vàng** (gồm 6 vector `.vitekbackup` v1 có tombstone, 100% Swift ↔ `CVitekCore` ↔ Rust); `vitek-eval` **11 suite / 202/203 (99,51%)** với **Câu hỏi held-out 60/60 (P=R=F1=100%)**, **Sửa chính tả held-out 24/24 (P=R=100%)**, **Hoàn thiện câu 12/12 (100%)**, **Cụm từ hoàn chỉnh Hit@1=9/14 · Hit@3=13/14 · MRR=0,804**; `vitek-bench` p99 **`9,17 µs`**; `vitek-prediction-bench` p50 **`19,5 µs`**; lõi Rust stripped **`991K`**.

### Đa nền tảng (Spec-Locked Dual-Core, Phase 0 – Phase 3)
- **Phase 0 — C11 ABI v1 (`CVitekCore`) & Vector vàng (`spec/test-vectors.json`):** Thêm `Sources/CVitekCoreHeaders/include/vitek_core.h`, thư viện động thuần Swift 6 không Foundation (`CVitekCore`), công cụ `vitek-spec` sinh/kiểm **1.057 vector vàng**, smoke test C11 (`scripts/verify_c_abi.sh`), hỗ trợ `Glibc`/`Musl` trong `vitek-bench` và CI `linux-core` (`swift:6.0-noble`).
- **Phase 0.5 — Lõi Rust (`CoreRust/vitek-core`):** Chốt kiến trúc **Spec-Locked Dual-Core, Native Hosts** (Swift 6 Native cho Apple + crate Rust thuần `std` **0 dependency**, ~814 KB stripped, cho Linux/Windows/Android); thêm `scripts/generate_rust_data.py` (`--check`), `golden_spec.rs` (1.057/1.057 vector), `scripts/verify_rust_c_abi.sh` và CI `rust-core` (Linux + Windows).
- **Phase 1 — Linux `fcitx5-vitek` (MVP):** Adapter C++20 thuần + plugin `InputMethodEngineV2` (`Apps/linux/fcitx5-vitek`), `SurroundingText` theo codepoint UTF-8 (0 Backspace giả), bảo vệ ô mật khẩu/Terminal, nhớ `VI/EN` theo app, Arch `PKGBUILD`, Nix `default.nix`, `scripts/verify_linux_fcitx5.sh` (13/13) và CI `linux-fcitx5`.
- **Phase 2 — Windows `vitek-tsf` (MVP):** Adapter C++20 UTF-16 thuần + COM TIP `ITfTextInputProcessorEx` (`Apps/windows/vitek-tsf`, 0 `SendInput` Backspace giả), hỗ trợ `IS_PASSWORD`/`TF_SD_READONLY`/`IMMERSIVESUPPORT`, manifests Winget/Scoop, `scripts/verify_windows_tsf.sh` (13/13) và CI `windows-tsf`.
- **Phase 3 — Android IME & C11 JNI (`Apps/android/`):** Cầu nối C11 JNI 16 KB aligned (`vitek_jni.c`, `-Wall -Wextra -Werror`) + `VitekCoreBridge.java` (10/10 JVM qua `scripts/verify_android_jni.sh`), ứng dụng Kotlin/Compose M3 2 tab **0 quyền `INTERNET`** (Canvas 120Hz + Foldable Split, bàn phím cứng Bluetooth/DeX), F-Droid recipe và CI `android-jni`.
- **Tài liệu & Đồng bộ:** Bổ sung [docs/MULTIPLATFORM-ROADMAP.md](docs/MULTIPLATFORM-ROADMAP.md), thiết kế lại `README.md` / `README.en.md` và đồng bộ toàn bộ tài liệu đa nền tảng.

### Trải nghiệm gõ, Phím tắt & Tiện ích Offline
- **Chọn gợi ý 1 phím (`SuggestionShortcutPolicy`):** Mặc định chuyển sang **`Tab`** (tuỳ chọn **`Tab hoặc Space`** / **`⌥Space`**), duyệt bằng `⌥Tab` / `⌥⇧Tab` / `⌃N` / `⌃P`, chọn số `⌥1–⌥5`, `Shift+Tab` luôn thuộc ứng dụng, `Esc` ẩn thanh hoặc hoàn tác phím thô.
- **Nhóm Phím tắt nhanh & đồng bộ UI:** Tuỳ chỉnh tổ hợp đổi **`VI ↔ EN`** (đúp `⌥`/`⌃`/`⇧`/tắt), Clipboard (`⌃⌥V`) và Công cụ chữ/AI (`⌃⌥A`); nâng cấp phím tắt `ClipboardPanel`, `QuickActionPanel` (lọc không dấu, thêm đổi kiểu dấu & URL slug), `SettingsWindow` (`⌘1–⌘5`, `⌘N`) và Magic Keyboard iOS/iPadOS.
- **Từ điển, Khôi phục dấu 3 từ & Gợi ý thông minh:** Mở rộng `BuiltinVocabulary` (`816 → 936` mục), nâng cấp `DiacriticRestorer` Viterbi bigram/trigram, máy tính nhanh `InlineCalculator` trả **2 đầu ra** (số + chữ tiếng Việt), `HomophoneHints` lên **50 cặp**, shortcode `:emoji` O(1) và ký hiệu trực quan trên `SuggestionPanel`.
- **Công cụ chữ offline & Macro động:** Thêm `TeencodeNormalizer`, `SmartPunctuation`, `retroConvertToVietnamese`, `cleanDocumentFormatting`, `VietnameseNumbers`, `normalizeToneStyle`, `EnglishAutoLearner` (mặc định tắt, chặn modifier Telex), `ShortcutPack` có sẵn và biến `{{uuid}}`, `{{cursor}}`, `{{clipboard}}`, `{{weekday}}`, `{{iso_date}}`.

### Sửa lỗi, Hiệu năng, Quyền riêng tư & CI
- **Bảo vệ từ thật, tiếng Anh & document:** Khử mơ hồ live trên `TeencodeNormalizer`/`DiacriticRestorer`/`SmartPunctuation`/`VietnameseNumbers`; hợp nhất `LanguageModeResolver` & `TouchInputRouter` trong `VitekSession`; mọi thay thế thông minh macOS đi qua `DocumentSession.replaceVerifiedSuffix` (kèm `IsSecureEventInputEnabled()`); iOS dùng đa chạm chuẩn và `UIPasteControl`.
- **Quyền riêng tư & Bảo mật phát hành:** `iCloudSyncEnabled` mặc định **tắt** với revision đơn điệu (`CloudSyncEngine`), mở rộng lọc bí mật Clipboard; updater bắt buộc `.dmg.sha256` & `SecStaticCode`; `Casks/vitek.rb` ghim SHA-256 thật; `release.yml` khoá tag == `VERSION` và cấm `--clobber`.
- **Tối ưu đường nóng & Cổng CI thật:** `VitekEngine`/`VitekSession` tối ưu zero-allocation (`default+autoDetect` p99 `10,38 → 7,83 µs`, `teencode+autoDetect` p99 `19,67 → 12,54 µs`, `candidateExpansions(1000)` `120,61 → 8,90 µs`, `vitek-prediction-bench` p50 `29,67 → 22,04 µs`); mở rộng `vitek-eval` lên **7 suite / 77 ca (100%)**; đồng bộ JS playground (`855` vector Swift); gỡ các module lịch sử không dùng (`DirectEditor`, `DirectTypingProbe`, `NativeCompositionWriter`).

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
