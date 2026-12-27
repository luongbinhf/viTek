# Giao diện viTek

viTek là bộ gõ: phần lớn thời gian người dùng không nhìn thấy nó. Giao diện chỉ xuất hiện khi cần và không bao giờ lấy focus khỏi chỗ đang gõ.

## 1. Nguyên tắc

1. **Không cắt ngang việc gõ.** Không cửa sổ nào tự bật lên. Cửa sổ cài đặt chỉ mở khi người dùng chọn từ menu nguồn nhập.
2. **Theo chuẩn macOS.** Bố cục giống System Settings: thanh bên có icon màu, trang dạng Form nhóm. Dùng control hệ thống, SF Symbols, màu nhấn hệ thống. Tự hỗ trợ chế độ tối và Dynamic Type.
3. **Đổi là áp dụng ngay.** Thay đổi có hiệu lực từ từ tiếp theo, không làm hỏng từ đang gõ.
4. **Ví dụ thay cho định nghĩa.** Mỗi tuỳ chọn có ví dụ phím → kết quả (`tets` → `tét`), phím vẽ như phím thật.
5. **Tiếng Việt trước.** Mọi chữ trong giao diện là tiếng Việt có dấu; tên phím và ví dụ phím dùng font monospace.

## 2. Các bề mặt

| Bề mặt | Khi nào thấy | Nội dung |
|---|---|---|
| Nhãn thanh menu | khi viTek là nguồn nhập | macOS tự vẽ nhãn "VI" từ `TISIntendedLanguage = vi`, giống Telex của Apple |
| Icon nguồn nhập | danh sách Input Sources, menu nguồn nhập | `InputIconTemplate.pdf`: ô 22 × 16 pt chữ "Vi" khoét rỗng, PDF vector template như nhãn "A"/"VI" của hệ thống |
| Logo ứng dụng | Finder, trang Giới thiệu, các danh sách ứng dụng của System Settings | `AppIcon.icns`: biểu tượng squircle xanh ngọc & linh vật Cú Lạc viTek (`scripts/make_brand_assets.swift`) |
| Menu nguồn nhập | bấm icon | Chế độ gõ `VI/EN` (tiêu đề phản ánh trạng thái hiệu lực) · Đặt dấu kiểu mới (hoà, thuý) · Kiểm tra chính tả · Gõ tắt · Gợi ý từ · Công cụ chữ & AI nhanh (⌃⌥A) · Gợi ý viết… (macOS 26+, khi Apple Intelligence sẵn sàng) · Làm mới kết nối bộ gõ · Hướng dẫn nhanh… · Cài đặt viTek…, cùng submenu **Công cụ Clipboard** (các mục gần đây, Mở dán nhanh Clipboard `⌃⌥V`, các lệnh chuyển mã / làm sạch định dạng / khôi phục dấu / dịch teencode / đọc số thành chữ lên nội dung Clipboard) |
| Thanh bên cài đặt | cửa sổ cài đặt | khối Liquid Glass bo góc, thụt vào trong cửa sổ (macOS 26+) |
| Chữ đang soạn | khi gõ | ưu tiên chữ đã chốt với vùng sửa đã xác minh; marked text chỉ là đường tương thích, một số ứng dụng vẫn tự vẽ gạch chân trên đường này |
| Thanh gợi ý | khi đang gõ dở hoặc ngay sau dấu cách | viên nang Liquid Glass, tối đa 5 từ, gợi ý đang chọn nổi bật kèm huy hiệu **`⇥`** (hoặc **`⇥/␣`** / **`⌥␣`** tuỳ chế độ chọn trong Cài đặt). Chuyển gợi ý bằng **`⌥Tab` / `⌃N` / `⌃P`**, chọn trực tiếp **`⌥1–⌥5`**, **`Esc`** ẩn thanh gọn (khi ẩn, `Tab` đi thẳng tới ứng dụng). Ở cuối dòng, thanh nằm **cùng dòng, ngay sau con trỏ**, nơi không có chữ nào để che; giữa dòng thì xuống dưới dòng. Trong Chrome và ứng dụng Electron, vị trí con trỏ lấy qua Trợ năng: cần quyền Trợ năng (nút "Cấp quyền…" trong Bộ gõ), chưa có thì không hiện thanh |
| Bảng dán nhanh Clipboard | bấm `⌃⌥V` (đổi được) | thẻ nổi Liquid Glass bo liên tục `16 pt` (`ClipboardPanel` + `GlassEffectContainer`), tìm kiếm ngữ nghĩa không dấu, điều hướng bàn phím (`↑↓` / `⌃P` `⌃N`, `↵` dán, `⇧↵` sửa font, `⌘P` ghim, `⌘C` sao chép không dán, `⌘⌫` xoá, `Tab` lọc, `1–9` dán nhanh, `Esc` đóng) |
| Bảng công cụ chữ & AI nhanh | bấm `⌃⌥A` (đổi được) | thẻ nổi Liquid Glass (`QuickActionPanel`) ngay tại con trỏ: lọc trực tiếp không dấu, di chuyển `↑↓` / `⌃P` `⌃N`, thay thế trực tiếp đoạn đang bôi đen bằng Apple Intelligence trên thiết bị hoặc công cụ chữ ngoại tuyến chỉ bằng phím `1–9` / `↵` |
| Bàn phím iOS / iPadOS / iPhone Duo | hệ thống gõ di động | tự nhận diện tư thế (`KeyboardPosture`): màn ngoài gọn, đa nhiệm chia đôi (`< 480 pt`), mở gập Duo / bàn phím chia đôi với **Cầu nối trung tâm 3 chế độ** (Rê con trỏ 2D, Numpad, Clipboard nhanh), thanh tiện ích `Esc · Tab · ← →` và Smart Paste Chip |
| Cửa sổ cài đặt | từ menu nguồn nhập | thanh bên 5 mục, xem §3 |

## 3. Cửa sổ cài đặt

Cửa sổ mở ở 780 × 560 pt và cho phép đổi kích thước. Bố cục dùng `NavigationSplitView` với thanh bên rộng **185 pt** (`navigationSplitViewColumnWidth(185)`), cột chi tiết tối thiểu 680 pt (ideal 720 pt), tiêu đề thanh công cụ lấy theo tên trang đang chọn. Các trang mở đầu trực tiếp bằng `Form` nhóm (`Section`), không có khối logo 44 pt riêng ở đầu trang.

```text
┌──────────────┬───────────────────────────────────────────────┐
│ [icon] Bộ gõ │  Section("Cơ bản")                            │
│ [icon] Gõ tắt│  ┌─ nhóm ──────────────────────────────────┐  │
│ [icon] Clip… │  │ Tuỳ chọn                         [ ◯ ]  │  │
│ [icon] Từ đ… │  │ Tuỳ chọn                     [ Chọn ⌄ ] │  │
│ [icon] Giới… │  └─────────────────────────────────────────┘  │
│              │    Footnote: ví dụ và hệ quả của nhóm trên.   │
└──────────────┴───────────────────────────────────────────────┘
```

| Mục | Icon SF Symbol, màu (`SettingsPage`) | Nội dung chính |
|---|---|---|
| **Bộ gõ** (`typing`) | `keyboard`, xanh dương (`.blue`) | Chế độ `VI/EN` theo ứng dụng / HUD; **Gợi ý từ** kèm **Phím nhận gợi ý** (`Tab`, `Tab / Space`, `⌥Space`) và **Quyền Trợ năng**; nhóm **Phím tắt nhanh** (đổi `VI/EN`: đúp `⌥`/`⌃`/`⇧`/tắt; Clipboard & Công cụ chữ/AI: `⌃⌥`/`⌥⇧`/`⌃⇧`/tắt); **Sửa từ vừa gõ** (`editPreviousWord`), gạch chân composition, kiểm chính tả & trả lại phím; **Tuỳ chọn Telex nâng cao**; **Dấu câu thông minh & Teencode**; **Ứng dụng luôn gõ tiếng Anh** (`excludedBundleIDs`); DisclosureGroup **Thói quen & Từ vựng đã học**. Cửa sổ cài đặt hỗ trợ **`⌘1–⌘5`** chuyển nhanh 5 mục và **`⌘N`** thêm gõ tắt. |
| **Gõ tắt** (`shortcuts`) | `text.badge.plus`, cam (`.orange`) | Bật/tắt gõ tắt, gõ tắt cả khi tắt tiếng Việt; toggle master *Đồng bộ cài đặt & gõ tắt qua iCloud* (mặc định tắt) với các sub-toggle; **Gói gõ tắt có sẵn** (`ShortcutPack.builtinPacks`); **Gợi ý tự động từ cụm từ bạn hay gõ**; bảng gõ tắt hai cột, thêm/xoá/sửa trực tiếp; nhập/xuất tệp (`ShortcutFile`); chú thích biến `{{date}}`, `{{iso_date}}`, `{{weekday}}`, `{{time}}`, `{{datetime}}`, `{{clipboard}}`, `{{uuid}}`, `{{cursor}}` (đặt vị trí con trỏ sau khi bung). |
| **Clipboard** (`clipboard`) | `doc.on.clipboard`, xanh cổ vịt (`.teal`) | Lưu lịch sử Clipboard, thông báo *Đã chép* trên Notch/Dynamic Island, mở bằng cách giữ chuột sát Notch; đồng bộ mẫu ghim / gần đây qua iCloud (phụ thuộc master iCloud); tìm kiếm không dấu, ghim/sửa/xoá mục, chuyển mã và công cụ chữ/AI lên từng mẫu; thêm mẫu ghim cố định. |
| **Từ điển** (`dictionary`) | `character.book.closed`, chàm (`.indigo`) | **Giữ từ tiếng Anh** (`keepEnglishWords`), sửa đảo phím Telex (`smartTypoRecovery`), **Từ ngoại lệ cá nhân** (`customEnglishWords`), tra cứu từ vựng bổ trợ. |
| **Giới thiệu** (`about`) | `info`, xám (`.gray`) | Phiên bản, trạng thái kết nối / kiểm tra sức khoẻ nguồn nhập, kiểm tra & **cập nhật 1 chạm** (xác minh bắt buộc **SHA-256** và chữ ký mã), mở thư mục bản ghi diagnostics, bản quyền MIT và liên kết mã nguồn. |

Menu "Hướng dẫn nhanh…" mở trang **Bộ gõ** (`showGuide` chọn `.typing`); "Cài đặt viTek…" mở trang xem lần trước (`SettingsNavigation.shared.page`).

## 4. Quy ước bố cục

* Mọi bề mặt viTek đặt nổi trên ứng dụng khác (thanh gợi ý) là `GlassPanel`: panel không viền đặt nội dung SwiftUI trong `NSGlassEffectView` từ macOS 26 (modifier `glassEffect` của SwiftUI trong panel không viền chỉ cho ra nền mờ, không phải kính), nền vật liệu có viền mảnh trên macOS cũ hơn. Nút trong cửa sổ cài đặt dùng `glassButton()`. Sidebar `NavigationSplitView` tự nhận Liquid Glass khi build bằng SDK 26 trở lên.

* Tiêu đề và bảng gõ tắt cách lề ngang 28 pt.
* Trang dạng Form dùng `.settingsForm()` (Form nhóm trên nền cửa sổ) để khối tiêu đề và Form liền một mặt.
* Chú thích dưới nhóm dùng `Footnote` (callout, `secondary`). **Chỉ đặt `Footnote` trong Form.** Đặt thẳng trong `VStack` thì kích thước dọc cố định của nó khiến `NavigationSplitView` đo trang ở bề ngang 0 và đẩy cả cửa sổ ra ngoài khung.
* Phím vẽ bằng `KeyCap`; cặp phím → kết quả dùng `Example`.
* Thanh gợi ý đặt cách đáy khung dòng mà ứng dụng báo `max(8, 0,6 × chiều cao dòng) + 4` pt: Notes và TextEdit báo khung dòng hụt khoảng 8 pt so với chân chữ, đặt sát hơn sẽ đè lên chữ.
* Danh sách dài (gõ tắt) tự vẽ bằng `ScrollView` thay vì `Table`/`List`, để đặt được trong cột chi tiết của `NavigationSplitView`.

## 5. Kiểm tra giao diện

Trên macOS 27 và iOS 27, viTek dùng mức Liquid Glass đã chọn trong Cài đặt hệ thống. Khi kiểm tra giao diện, thử cả ba mốc trong hơn, mặc định và đậm hơn trên cùng một nền. Trên Mac, nhìn cả hai đầu bo của thanh khi số gợi ý đổi từ một lên năm rồi trở về một. Trên iOS, kiểm tra chữ trên các phím và thử gõ khi đổi mức kính.

Bàn phím iOS có [bộ kiểm thử trên Simulator](../Apps/iOS/KeyboardTests/README.md). Khi sửa cửa sổ cài đặt macOS, kiểm tra các thao tác sau.

* Chụp từng trang (một chương trình nhỏ dựng `SettingsView` với từng `SettingsPage` rồi chụp bằng `CGWindowListCreateImage`; `cacheDisplay` không vẽ đúng control AppKit) ở chế độ sáng và tối.
* Mở cài đặt từ menu nguồn nhập thật, kiểm cửa sổ hiện ra phía trước và gõ được vào ô gõ tắt.
* Thử gõ Telex, VNI và tiếng Anh trong cùng một câu, kiểm tra lại sau khi đổi ứng dụng.

### Quy tắc nhập liệu & gợi ý

Chữ được chèn ở trạng thái đã chốt khi ứng dụng cho xác minh vùng sửa, nên ô tìm kiếm có thể gợi ý trước Space. Gạch chân chỉ áp dụng khi phải dùng đường tương thích marked text hoặc khi bật `underlineComposition`, không đổi đường sửa chữ. Khi thanh gợi ý **đang hiện**, phím nhận mặc định là **`Tab` (1 phím)** — người dùng có thể đổi sang **`Tab hoặc Space`** (nhận nhanh khi đang gõ dở hoặc phép tính `=` / emoji `:`, vẫn giữ `Tab` cho dự đoán sau dấu cách để không xung đột dấu cách đôi) hoặc **`⌥Space`** (giữ `Tab`/`Space` hoàn toàn cho ứng dụng). Luôn hỗ trợ `⌥Tab`/`⌃N`/`⌃P` chuyển gợi ý, `⌥1–⌥5` chọn trực tiếp, `Return` nhận sau khi đã chuyển chọn, `Shift+Tab` luôn thuộc ứng dụng và `Esc` ẩn thanh gợi ý (khi ẩn, `Tab`/`Space` đi thẳng tới ứng dụng). Cấu hình mới mặc định tắt gợi ý; lựa chọn đã lưu của người dùng được giữ.

Khi click, đổi ô hoặc điều hướng, giữ nguyên cách viết đang thấy. Không mở rộng gõ tắt hoặc trả phím thô chỉ vì người dùng chuyển con trỏ. Khi mất readback giữa từ, giữ chữ đã có và cho các phím còn lại đi qua đến hết token; không đoán vùng để sửa lại.
