# Nguồn gốc và giấy phép

Mọi đóng góp đưa vào kho mã nguồn viTek phải có nguồn gốc và giấy phép rõ ràng.

## Không được dùng

* Mã nguồn hoặc dữ liệu của bất kỳ bộ gõ tiếng Việt nào khác (bất kể giấy phép), kể cả bảng mã, bộ test hay danh sách từ của chúng.
* Dữ liệu, asset hoặc thư viện mà giấy phép không cho phân phối theo giấy phép MIT mã nguồn mở và trên App Store.

## Được dùng

* Kiến thức chính tả tiếng Việt, sách giáo khoa, từ điển và tài liệu ngôn ngữ học công khai (để suy ra quy tắc, không chép bảng có bản quyền).
* Tài liệu công khai của Apple (InputMethodKit, Text Input Sources, Human Interface Guidelines), Swift Evolution, Unicode (UCD, CLDR) theo giấy phép của chúng.
* Dữ liệu có giấy phép cho phép phân phối theo giấy phép MIT mã nguồn mở và trên App Store (CC0, public domain, MIT, Apache-2.0, ODC-By kèm ghi công). **Không** dùng CC BY-SA, CC BY-NC hoặc "chỉ dùng cho nghiên cứu" trong sản phẩm.
* Thư viện bên thứ ba khai báo bằng Swift Package Manager, giấy phép permissive, ghi vào bảng bên dưới.

## Bảng nguồn

Mỗi dữ liệu, asset hoặc thư viện bên ngoài là một dòng. PR thiếu dòng thì không merge.

| Thành phần | Nguồn | Giấy phép | Ghi chú |
|---|---|---|---|
| Bảng vần, phụ âm đầu, quy tắc đặt dấu (`Orthography.swift`) | soạn trong dự án từ chính tả tiếng Việt | thuộc dự án | kiểm bằng `OrthographyTests` |
| Bảng ký tự dựng sẵn (`Glyphs.swift`) | Unicode Character Database | Unicode License v3 | kiểm bằng phân rã chuẩn trong `GlyphsTests` |
| Danh sách từ tiếng Anh cơ bản (`EnglishWordList.swift`) và từ có phím lặp (`EnglishWords.swift` `repeatedToneKeyWords`) | **91 từ** trong `EnglishWordList.list` do dự án chọn và kiểm bằng `/usr/share/dict/web2` (Webster's Second International, 1934) qua `vitek-wordlist`; **215 từ** trong `repeatedToneKeyWords` do dự án biên tập từ các từ tiếng Anh thông dụng có nguyên âm kép/phụ âm đôi dễ bị Telex huỷ dấu (gồm các dạng chia `berries`, `cherries`, `masses`, `passes`, `worries`, từ ghép/ghi tắt phổ biến `diff`, `cassette`, `issues` nằm ngoài mục đơn của `web2`) — tổng 306 từ không trùng nhau trong `EnglishWords.all` | web2: public domain; danh sách chọn & biên tập: thuộc dự án | `vitek-wordlist` sinh lại và kiểm tập 91 từ của `list`; tập 215 từ `repeatedToneKeyWords` được biên tập thủ công trong dự án và kiểm bởi `EnglishWordsTests` |
| Bộ nhận diện thương hiệu, linh vật Cú Lạc & Logo (`AppIcon.icns`, `viTek.png`, `BrandMascot.png`, `assets/brand/*`) | thiết kế/đặt tạo riêng cho dự án và đóng gói qua `scripts/make_brand_assets.swift` từ hai ảnh nguồn logo/mascot | thuộc dự án (MIT) | `assets/brand/` chứa các bản đã đóng gói sẵn; hai ảnh master đầu vào của `make_brand_assets.swift` chưa commit trong repo nên không tái sinh trực tiếp từ checkout sạch. File `assets/brand/dmg-ds-store` là snapshot `.DS_Store` bố cục cửa sổ DMG dùng cho `scripts/release.sh` khi chạy headless trên CI |
| Icon nguồn nhập (`InputIconTemplate.pdf`) | vẽ trong dự án bằng `scripts/make_input_icon.swift`: PDF vector, chữ là đường viền glyph của font hệ thống | thuộc dự án | sinh lại được từ script |
| Tín hiệu thói quen gõ (`TypingHabits.swift`) | Ví dụ từ mơ hồ và từ tiếng Anh do dự án chọn cho chế độ tự động | thuộc dự án | chỉ lưu điểm số theo ứng dụng |
| Gợi ý viết & Biên tập có cấu trúc | Foundation Models của Apple (`SystemLanguageModel.default` + `@Generable`) | thuộc hệ điều hành | mô hình trên thiết bị, không đóng gói trọng số |
| Mô hình phân loại ngữ cảnh ANE (`VitekLanguageContext.mlmodelc`, `VitekDomainClassifier.mlmodelc`) | huấn luyện và biên dịch từ dữ liệu tự soạn trong dự án qua `scripts/make_ane_models.swift` (`CreateML` + `CoreML` `.cpuAndNeuralEngine`) | thuộc dự án (MIT) | sinh lại 100% bằng `xcrun swift scripts/make_ane_models.swift` |
| Gợi ý từ bổ sung | dịch vụ hoàn tất từ tiếng Việt của macOS, gọi qua `NSSpellChecker` | thuộc macOS | chỉ bổ sung sau kết quả cục bộ; không dùng cho code |
| Từ/cụm và thuật ngữ (`BuiltinVocabulary.swift`) | dữ liệu khởi đầu do dự án tự soạn, chia 6 lĩnh vực (gồm cụm hội thoại, văn phòng, kỹ thuật, du lịch, giáo dục và y tế) | thuộc dự án | ưu tiên biên tập, không phải tần suất đo từ corpus; không chép từ điển hay dữ liệu của bộ gõ khác |
| Gói từ vựng chuyên ngành tuỳ chọn (`DomainVocabularyPacks.swift`) | 4 gói (`tech`, `finance`, `legal`, `medical`) gồm 144 cụm từ tiếng Việt chuyên ngành và 65 thuật ngữ tiếng Anh cần bảo vệ Telex, do dự án tự biên soạn hoàn toàn | thuộc dự án (MIT) | mặc định tắt (`mask == 0`), đồng bộ qua `vitek_session_set_vocabulary_packs` & `.vitekbackup` v1; sinh lại sang Rust qua `scripts/generate_rust_data.py` |
| Từ khóa và member code (`CodeCompletion.swift`) | danh sách do dự án chọn; định danh khác chỉ lấy trong ngữ cảnh của lượt gợi ý | thuộc dự án | hoàn tất từ vựng, không suy luận kiểu hoặc chạy mã |
| Bảng chuẩn hoá teencode & viết tắt chat (`TeencodeNormalizer.swift`) | từ điển ánh xạ và luật ngữ cảnh do dự án tự soạn từ cách viết chat tiếng Việt phổ biến | thuộc dự án (MIT) | loại các từ tiếng Việt đúng chính tả khỏi tự sửa trực tiếp; tự kiểm thử bằng `TeencodeNormalizerTests` và `ProductivityFeaturesTests` |
| Trọng số unigram/bigram khôi phục dấu (`DiacriticRestorer.swift`) | bảng ưu tiên biên tập và điểm chuyển tiếp unigram/bigram **do tác giả dự án tự gán thủ công** (không trích xuất từ corpus bên ngoài, không dùng bảng tần suất của bộ gõ khác) + kết hợp `BuiltinVocabulary.swift` và `PersonalFrequency` của người dùng | thuộc dự án (MIT) | chỉ chạy khi người dùng gọi công cụ khôi phục dấu offline; không nằm trên đường phím sống |
| Danh sách mẫu ngữ pháp câu hỏi & nối câu (`SmartPunctuation.swift`) | danh sách trợ từ hỏi, cụm hỏi và từ nối tiếng Việt do dự án tự soạn từ ngữ pháp tiếng Việt | thuộc dự án (MIT) | có guard danh sách khẳng định (`không sao`, `không có gì`…) chống chấm `?` nhầm |
| Bảng từ số tiếng Việt (`VietnameseNumbers.swift`) | quy tắc đọc số (`không`…`chín`, `mươi`, `nghìn`, `triệu`, `tỷ`) thuộc kiến thức ngôn ngữ công khai, code và danh sách chữ số do dự án viết | thuộc dự án (MIT) | kiểm tra nghiêm nhóm phân cách 3 chữ số để không phá số thập phân, ngày tháng hay phiên bản |
| Bộ từ tiếng Anh bảo vệ chung cho công cụ offline (`CommonEnglishWords.swift`) | danh sách từ tiếng Anh hằng ngày & thuật ngữ phần mềm phổ biến do dự án tự soạn | thuộc dự án (MIT) | chỉ dùng để bảo vệ từ tiếng Anh trong `DiacriticRestorer` và `TextConverter.retroConvertToVietnamese` |
| Bộ quy tắc học từ khi nhấn Esc (`EnglishAutoLearner.swift`) | thuật toán đếm số lần Esc thuần quy tắc do dự án viết, không có bảng dữ liệu ngoài | thuộc dự án (MIT) | chặn mọi chuỗi phím modifier Telex (`dd`, `uw`, `as`…), mặc định tắt |
| Danh sách Emoji và từ khoá tra cứu (`EmojiSuggestions.swift`) | ký tự/sequence Emoji theo chuẩn Unicode Emoji (Unicode Consortium); từ khoá tiếng Việt/Anh do dự án tự soạn | emoji data: Unicode License v3; từ khoá & code: thuộc dự án (MIT) | không chép bảng từ khoá của bàn phím/bộ gõ khác |
| Từ vựng mồi gõ lướt `coreEveryday` và toạ độ phím (`GlideDecoder.swift`) | tập âm tiết tiếng Việt phổ biến tự soạn trong file cộng thêm `BuiltinVocabulary`; toạ độ bàn phím QWERTY chuẩn tự tính | thuộc dự án (MIT) | bộ giải mã vệt chạm độc lập với từ điển tần suất ngoài |
| Gói gõ tắt mẫu (`ShortcutPack.builtinPacks` trong `Shortcuts.swift`) | các mẫu gõ tắt công sở, kỹ thuật và chuẩn hoá chat do dự án tự soạn | thuộc dự án (MIT) | các chữ tắt tránh trùng từ tiếng Việt phổ biến (có test kiểm tra) |
| Lõi Rust đa nền tảng (`CoreRust/vitek-core`, `generated_data.rs`) | port trực tiếp từ `Sources/VitekEngine` & `Sources/VitekSession`; bảng dữ liệu sinh tự động bởi `scripts/generate_rust_data.py` (0 crate bên thứ ba) | thuộc dự án (MIT) | đối chiếu 100% `spec/test-vectors.json` (`golden_spec.rs`) và `Tests/CVitekCoreSmoke/c_smoke.c` |
| Addon Linux `fcitx5-vitek` (`Apps/linux/fcitx5-vitek`) & icon `fcitx-vitek.svg` | code C++20 và icon vector SVG do dự án tự viết; liên kết thư viện hệ thống `Fcitx5` (khi build trên Linux) | code & icon: thuộc dự án (MIT); Fcitx5: LGPL-2.1-or-later (chỉ liên kết hệ thống trên Linux) | không đóng gói mã nguồn Fcitx5 trong repo |
| Windows TSF COM service (`Apps/windows/vitek-tsf`) & Android IME / JNI (`Apps/android/`) | toàn bộ code C++20, C11 JNI, Kotlin, Compose M3, manifest và icon do dự án tự viết; chỉ sử dụng Windows SDK / Android SDK / Jetpack Compose chính thức | code dự án: MIT; Jetpack/AndroidX: Apache-2.0 | 0 quyền `INTERNET`, không phụ thuộc GMS/Firebase |
| Đồng bộ mã hoá đầu cuối E2EE `.viteksync` v1 (`VitekEncryptedBackup.swift`, `CoreRust/vitek-core/src/storage/encrypted_backup.rs`, `E2EESyncManager.swift`) | tự triển khai thuần Swift/Rust theo đặc tả chuẩn mở **FIPS 180-4 (SHA-256)**, **RFC 2104 (HMAC)**, **RFC 8018 (PBKDF2)**, **RFC 8439 (ChaCha20-Poly1305)** và **RFC 4648 (Base64)**; 0 thư viện ngoài | thuộc dự án (MIT) | đối chiếu RFC 4231, RFC 6070, RFC 8439 §2.8.2 và `spec/test-vectors.json` |
| Engine Linux `ibus-vitek` (`Apps/linux/ibus-vitek`) & icon `ibus-vitek.svg` | code C++20 và icon vector SVG do dự án tự viết; liên kết thư viện hệ thống `ibus-1.0` (khi build trên Linux) | code & icon: thuộc dự án (MIT); IBus: LGPL-2.1-or-later (chỉ liên kết hệ thống trên Linux) | không đóng gói mã nguồn IBus trong repo |
| Windows TSF overlay (`candidate_overlay.cpp`) & cài đặt (`viTekSettings.exe` / `settings_app.cpp`) | toàn bộ code C++20 Win32/DWM/CommCtrl do dự án tự viết, chỉ dùng Windows SDK chuẩn | thuộc dự án (MIT) | 0 phụ thuộc NuGet/WinUI runtime ngoài |
| GitHub Actions `actions/setup-node`, `actions/upload-artifact`, `actions/upload-pages-artifact`, `actions/deploy-pages` | GitHub, [github.com/actions](https://github.com/actions) | MIT (từng repo của Actions thuộc tổ chức `actions`) | chỉ chạy trong `.github/workflows` cho CI/Pages, không đóng gói vào sản phẩm |
| `actions/checkout` (CI) | GitHub, [github.com/actions/checkout](https://github.com/actions/checkout) | MIT | chỉ dùng trong `.github/workflows`, không vào sản phẩm |
| XcodeGen (build) | [github.com/yonaskolb/XcodeGen](https://github.com/yonaskolb/XcodeGen), cài bằng Homebrew | MIT | công cụ sinh `.xcodeproj`, không vào sản phẩm |

> **Ghi chú về tập `repeatedToneKeyWords`:** Tập 215 từ `repeatedToneKeyWords` trong `EnglishWords.swift` là danh sách biên tập thủ công của dự án cho các từ tiếng Anh có chữ lặp (`ss`, `ff`, `rr`, `oo`, `ll`…) dễ bị Telex đọc thành huỷ dấu (`ass`→`á`, `off`→`ơ`). Trong 215 mục đó, 207 mục có trong `/usr/share/dict/web2`; 8 mục còn lại (`berries`, `cassette`, `cherries`, `diff`, `issues`, `masses`, `passes`, `worries`) là các dạng chia/từ phổ biến nằm ngoài bảng chữ thuần của `web2` trên macOS và được giữ lại có chủ đích. Dự án **không đóng gói** bộ dữ liệu Google Web 1T hay bảng tần suất ngoài nào trong sản phẩm.

## Checklist cho mỗi PR

- [ ] Không chép code, dữ liệu hay test từ bộ gõ khác.
- [ ] Ca kiểm thử mới do tôi soạn.
- [ ] Dữ liệu, asset hoặc thư viện mới đã có dòng trong bảng nguồn.
