# Lộ trình Cốt lõi viTek: Không Gạch chân · Tiên đoán Tinh gọn · Tiếng Việt Chuẩn xác

Tài liệu này phân tích **nguyên nhân gốc** của các vấn đề cốt lõi gây khó chịu trong trải nghiệm gõ **viTek** (dấu gạch chân khó chịu, thanh tiên đoán ồn/nhấp nháy/gợi ý vụn, vốn từ mỏng, nhận diện câu hỏi chưa chính xác) và đặt lộ trình kỹ thuật xuyên suốt **5 nền tảng** (`macOS`, `iOS/iPadOS`, `Linux`, `Windows`, `Android`).

Đọc kèm: [ARCHITECTURE.md](ARCHITECTURE.md) · [ENGINE.md](ENGINE.md) · [PREDICTION.md](PREDICTION.md) · [MULTIPLATFORM-ROADMAP.md](MULTIPLATFORM-ROADMAP.md).

---

## 1. Trụ cột 1 — Kiến trúc Gõ Trực tiếp Không Gạch chân (Zero-Underline Direct Editing)

### Nguyên nhân gốc đã xác minh trong mã nguồn
| Nền tảng | Lỗi gây gạch chân khó chịu | Hệ quả người dùng gặp |
|---|---|---|
| **macOS** (`VitekInputController.swift`) | `markedText(_:)` ép `.underlineStyle: caretHidden ? .single : 0` trên Chromium/Electron ngay cả khi `underlineComposition == false`. | Chrome, VS Code, Slack, Discord vẫn hiện gạch chân đen/xanh dù người dùng đã tắt *Gạch chân chữ đang gõ*. |
| **Windows** (`tsf_text_service.cpp`) | Mở `ITfComposition` trên mỗi phím gõ → Windows/Office/Chrome tự vẽ nét gạch chân composition. | Khác hẳn cảm giác gõ sạch như bộ gõ trực tiếp trên Windows; dễ xung đột ô nhập Excel/Omnibox. |
| **Android** (`InputConnectionAdapter.kt`) | Gọi `ic.setComposingText(...)` → Android mặc định gắn `UnderlineSpan` và gây lỗi nhân đôi chữ trên Chrome/WebView. | Nhấp nháy gạch chân, khó đặt con trỏ giữa từ, giật khung ở các app chat/browser. |
| **iOS / iPadOS** (`KeyboardViewController.swift`) | Đã dùng `replaceDisplayed` tối thiểu (`deleteBackward` + `insertText`), **không có gạch chân**. | Đạt chuẩn — giữ nguyên làm mẫu cho các host khác. |

### Bất biến kiến trúc đích
- **Mặc định 0 gạch chân trên macOS, iOS, Windows và Android.**
  - **macOS:** `markedText(_:)` luôn đặt `.underlineStyle = 0` và `.underlineColor = .clear` khi `!underlines`; tiếp tục ưu tiên `DocumentSession` (`.committed` + kiểm chứng UTF-16). Tuỳ chọn gạch chân kiểu truyền thống chỉ bật khi người dùng chủ động tick trong Cài đặt.
  - **Windows (`vitek-tsf`):** Thêm cờ `use_composition_underline = false` (mặc định). `VitekTsfAdapter` theo dõi `displayed_utf16_` và phát diff UTF-16 tối thiểu (`delete_before_caret_utf16` + `commit_utf16`) trong một `ITfEditSession` nguyên tử — **không mở `ITfComposition`**, **không dùng `SendInput(VK_BACK)`**. Nếu `surrounding` báo con trỏ bị dời ngoài dự kiến, tự huỷ `displayed_utf16_` thay vì xoá nhầm.
  - **Android:** Thêm `DirectCommittedState` trong `InputConnectionAdapter.kt` dùng `beginBatchEdit` + `deleteSurroundingText` + `commitText` theo diff UTF-16 tối thiểu — **không gọi `setComposingText(...)`**. Kiểm chứng `textBeforeCaret` trước khi xoá để bảo vệ văn bản khi app di chuyển con trỏ.
  - **Linux (`fcitx5-vitek`):** Duy trì `SurroundingText` / `Preedit` chuẩn Wayland & X11 theo capability của ứng dụng.

---

## 2. Trụ cột 2 — Tiên đoán Tinh gọn, Không Nhấp nháy, Gợi ý Cụm Từ Hoàn chỉnh

### Nguyên nhân gốc đã xác minh
1. **Nhấp nháy liên tục trên macOS:** `scheduleSuggestions()` gọi `hideSuggestions()` vô điều kiện trước mỗi tác vụ tra cứu bất đồng bộ → mỗi phím bấm thanh gợi ý ẩn rồi bật lại.
2. **Độ trễ & rác từ `NSSpellChecker`:** `WordCompletions.swift` gọi `NSSpellChecker.shared.completions(...)` mất 10–50 ms trên tiến trình spell server và chèn nhiều từ đơn rời rạc/lạc ngữ cảnh.
3. **Bật mặc định quá ồn trên nhiều nền tảng:** `IOSKeyboardSettings`, Windows `TsfConfig`, Android `VitekInputMethodService` và Linux `fcitx5-vitek` đều mặc định `showSuggestions = true` và gợi ý cả những tiền tố 2 chữ cái rời rạc.

### Bất biến kiến trúc đích
- **Tắt gợi ý mặc định trên cả 5 nền tảng** (`macOS`, `iOS`, `Windows`, `Android`, `Linux`) — cài mới gõ sạch 100%, không thanh nổi gây rối mắt. Người dùng muốn dùng có thể bật 1 chạm trong Cài đặt/Menu.
- **Debounced & không nhấp nháy trên macOS:** chỉ huỷ yêu cầu cũ đang chờ (`suggestionRequests.invalidate()`), giữ nguyên thanh đang hiển thị tới khi có kết quả mới (`afterDelay: 65 ms` app native, `130 ms` Chromium/Electron). Chỉ ẩn khi kết quả mới rỗng hoặc người dùng bấm `Esc` / đổi ô.
- **Loại bỏ hoàn toàn `NSSpellChecker`:** 100% tra cứu cục bộ siêu nhanh (`< 30 µs`), nhất quán giữa Swift và Rust.
- **Gợi ý cụm từ hoàn chỉnh (`completePhrases: true`):**
  - `PredictionLexicon` lập chỉ mục `phraseContinuations` (1–3 từ trước → cụm 2–3 từ hoàn chỉnh tiếp theo): `"cơ sở "` → **`"dữ liệu"`**, `"trí tuệ "` → **`"nhân tạo"`**, `"chúc mừng "` → **`"sinh nhật"`**, `"hợp đồng "` → **`"lao động"`**.
  - **Cổng chống ồn:** khi đang gõ dở không có cụm/gõ tắt/tiện ích khớp, chỉ gợi ý khi tiền tố dài `≥ 3` ký tự hoặc đã có dấu tiếng Việt; nếu tiền tố đã là một từ trọn vẹn trong từ điển thì trả rỗng thay vì xả danh sách từ dài hơn không liên quan.

---

## 3. Trụ cột 3 — Mở rộng Vốn từ, Chính tả Đồng âm & Khôi phục Dấu

| Giai đoạn | Nội dung | Trạng thái |
|---|---|---|
| **Phase A — Dữ liệu sạch nội bộ (Swift ↔ Rust)** | • Mở rộng `BuiltinVocabulary` từ **936 → 2.078 mục** (1.011 từ duy nhất, `0` rejected).<br>• Sửa lỗi logic `HomophoneHints` **3 tiếng** và mở rộng từ **50 → 314 cặp** (`s/x`, `tr/ch`, `d/gi/r`, `hỏi/ngã`, `c/t`, `n/l`, `ng/n`).<br>• Mở rộng bigram/trigram cho `DiacriticRestorer`. | **Hoàn tất** |
| **Phase B — Sửa chính tả toàn câu, Hoàn thiện câu, ABI đa nền tảng & Bộ đánh giá ngoài mẫu** | • Bổ sung `HomophoneHints.proofread(_:)` (Swift & Rust, **0 sửa nhầm** trên văn bản sạch) + 2 chế độ `TextConverter` (`proofreadSpelling` / `17`, `polishVietnameseSentence` / `18`) nối vào `QuickActionPanel`, Menu macOS, `Aa` iOS và `AppIntents`.<br>• Xuất `vitek_session_suggest_ex(..., complete_phrases, ...)` qua C11 ABI v1 & nối vào Linux Fcitx5 (15/15), Windows TSF (16/16), Android JNI (11/11).<br>• Mở rộng `vitek-eval` thêm 4 bộ held-out: **Câu hỏi 60/60 (P=100%, R=100%, F1=100%)**, **Sửa chính tả 24/24 (P=100%, R=100%)**, **Hoàn thiện câu 12/12 (100%)**, **Cụm từ hoàn chỉnh 19/20 (Hit@1=9/14, Hit@3=13/14, MRR=0,804)**.<br>• Tối ưu đường nóng tra cứu gợi ý (`p50`: `22,92 → 19,50 µs` khi máy rảnh; `18,33 µs` / `p99 45,25 µs` lần chạy sạch trước đó). | **Hoàn tất** |
| **Phase C — Gói từ vựng chuyên ngành (tuỳ chọn, ngoại tuyến)** | • Bổ sung 4 gói `DomainVocabularyPack` tự soạn MIT (**`tech`**, **`finance`**, **`legal`**, **`medical`** — 144 cụm từ + 65 thuật ngữ EN được bảo vệ Telex như `terraform`, `offshore`, `affidavit`, `arrhythmia`).<br>• Cache lock-free không `Foundation` (`PackLexiconCache` / `OnceLock[15]`), mặc định tắt (`mask == 0`) giữ nguyên 100% hành vi chuẩn.<br>• Xuất `vitek_session_set_vocabulary_packs` (ký hiệu **#28 C11 ABI v1**), nối đủ **macOS, iOS, Linux Fcitx5, Windows TSF, Android JNI + Compose M3, `vitek --packs` CLI** và đồng bộ qua **`.vitekbackup` v1**.<br>• Kiểm chứng bằng `DomainVocabularyPacksTests`, `domain_packs_heldout` (**8/8 = 100%**) và **1.111/1.111 vector vàng**. *(Tiếp theo: corpus tần suất giấy phép sạch bên ngoài khi có nguồn MIT/Apache/CC0 phù hợp.)* | **Hoàn tất** |

---

## 4. Trụ cột 4 — Nhận diện Ý định Câu hỏi & Dấu câu Thông minh (`SmartPunctuation` v2)

Nâng cấp đồng bộ cả Swift (`Sources/VitekSession/SmartPunctuation.swift`) lẫn Rust (`CoreRust/vitek-core/src/smart_punctuation.rs`):
1. **Bóc tách từ hô gọi/lịch sự cuối câu:** bỏ qua `ạ`, `ơi`, `nhé`, `nha`, `bạn`, `anh`, `chị`, `em`, `bác`, `cô`, `chú`, `thầy`, `mọi người`, `cả nhà` trước khi phân tích lõi câu (`"Bạn ăn cơm chưa anh"` → `?`).
2. **Loại bỏ dương tính giả (`?` nhầm trên câu trần thuật):**
   - Bất định / nhượng bộ: `"Đi đâu cũng được"`, `"Ai cũng biết"`, `"Sao cũng được"`, `"Dù thế nào cũng ổn"`.
   - Điều kiện: `"Khi nào xong thì báo mình nhé"`, `"Bao giờ rảnh thì ghé chơi"`.
   - Gián tiếp / phủ định hiểu biết: `"Tôi không biết anh ấy đi đâu"`, `"Chưa rõ khi nào có kết quả"`.
   - Số lượng ước chừng `mấy`: `"Mấy hôm nay trời đẹp"`, `"Mấy bạn này làm tốt lắm"`.
   - Cảm thán: `"Đẹp biết bao"`, `"Sao mà vui quá"`.
3. **Mở rộng câu hỏi thật:**
   - Câu hỏi lịch sự / gián tiếp: `"Cho mình hỏi lịch họp chiều nay"`, `"Xin hỏi đường ra bến xe"`.
   - Câu hỏi lựa chọn **`A hay B` / `A hay là B`**: `"Bạn uống trà hay cà phê"`, `"Dùng Mac hay Windows"` (có chặn phó từ/tính từ `"bài này hay quá"`, `"tôi thường hay đi bộ"`, mệnh lệnh `"bạn hãy làm đi"`).
   - **70+ cụm hỏi tiếng Việt** phổ biến và đuôi xác nhận (`"đúng chứ"`, `"thật à"`, `"thật hả"`, `"sao cơ"`, `"gì cơ"`).
4. **Mở rộng từ nối dấu phẩy** trong `autoPunctuatePassage` (`bởi vì`, `trước hết`, `sau đó`, `cuối cùng`, `thực tế là`, `nói cách khác`, `tóm lại`, `nhìn chung`).

---

## 5. Trụ cột 5 — Ngân sách Hiệu năng & Cổng Kiểm định

| Chỉ số | Ngân sách bắt buộc | Mục tiêu |
|---|---|---|
| Đường nóng gõ phím (`vitek-bench`, CPU thread time) | p99 `< 50 µs` (CI exit 1 nếu vượt) | p99 `< 12 µs` |
| Tra cứu tiên đoán (`vitek-prediction-bench`, cục bộ) | p50 `< 45 µs` | p50 `< 30 µs` (ở quy mô 2× từ vựng) |
| Kích thước lõi Rust stripped (`libvitek_core`) | `< 1,5 MB` | `< 1 MB` |
| Tương đương hành vi Swift ↔ Rust (`spec/test-vectors.json`) | **100%** (CI bắt buộc) | **100%** |
| Bộ đánh giá chất lượng (`vitek-eval`) | **100%** trên mọi suite | **100%** |
| Gạch chân mặc định (macOS, iOS, Windows, Android) | **0 gạch chân** | **0 gạch chân** |
| Gợi ý mặc định trên cả 5 nền tảng | **Tắt (`false`)** | **Tắt (`false`)** |
