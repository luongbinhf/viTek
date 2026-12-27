# Chính sách Quyền riêng tư / Privacy Policy — viTek

*Cập nhật lần cuối / Last updated: 2026-12-28*

## Tiếng Việt

**viTek** được thiết kế với nguyên tắc quyền riêng tư tuyệt đối trên thiết bị:

1. **Không thu thập dữ liệu người dùng:** viTek không thu thập, không lưu trữ trên máy chủ bên ngoài và không chia sẻ bất kỳ văn bản nào bạn gõ, lịch sử gõ phím, hay thông tin định danh cá nhân nào.
2. **Xử lý 100% trên thiết bị:** Mọi thao tác gõ tiếng Việt (Telex/VNI), kiểm tra chính tả, mở rộng gõ tắt, chuyển mã văn bản, gợi ý từ/Emoji và Apple Intelligence đều chạy hoàn toàn cục bộ trên thiết bị của bạn.
3. **Không cần "Cho phép truy cập đầy đủ" (iOS/iPadOS) & 0 quyền `INTERNET` (Android):** Bàn phím `viTekKeyboard` khai báo `RequestsOpenAccess = false`; bản Android **không xin quyền `INTERNET`**, không tích hợp GMS/Firebase, và tự động tắt học/gợi ý trên ô mật khẩu cũng như chế độ ẩn danh (`IME_FLAG_NO_PERSONALIZED_LEARNING`).
4. **Linux (`fcitx5-vitek`) & Windows (`vitek-tsf`) hoàn toàn offline:** Dùng lõi Rust thuần `std` (0 dependency ngoài), không kết nối mạng, tự động chuyển pass-through và không học từ trên ô mật khẩu (`CapabilityFlag::Password` / `IS_PASSWORD`).
5. **Lưu trữ cục bộ & Đồng bộ iCloud tuỳ chọn:**
   - Tuỳ chọn kiểu gõ, bảng gõ tắt, danh sách từ ngoại lệ (bao gồm các từ nếu bạn bật *Tự học từ tiếng Anh khi nhấn Esc* — mặc định **tắt** — hoặc thêm thủ công), bộ nhớ tần suất từ cá nhân (1–3 từ, tối đa 500 mục/nhóm) và lịch sử Clipboard (tối đa 25 mục ghim + 25 mục gần đây; trên macOS tự động bỏ qua dữ liệu gắn nhãn ẩn của trình quản lý mật khẩu cùng các mẫu token/khoá phổ biến) chỉ lưu cục bộ trên thiết bị và có thể xoá bất cứ lúc nào.
   - **Đồng bộ iCloud là tuỳ chọn và mặc định TẮT.** Khi bạn chủ động bật **Đồng bộ iCloud**, viTek mới đồng bộ tuỳ chọn kiểu gõ và bảng gõ tắt qua `NSUbiquitousKeyValueStore`; các nhóm mẫu Clipboard đã ghim, Clipboard gần đây và từ vựng cá nhân đã học chỉ được đồng bộ khi bạn bật thêm đúng tuỳ chọn con tương ứng (tắt tuỳ chọn con sẽ gỡ các khoá dữ liệu tương ứng trên iCloud KVS). Văn bản đang gõ không bao giờ được đồng bộ.
6. **Không theo dõi (No Tracking):** viTek không tích hợp SDK quảng cáo hay phân tích của bên thứ ba (`NSPrivacyTracking = false`).
7. **Liên hệ:** Mọi thắc mắc về quyền riêng tư vui lòng gửi qua [GitHub Issues](https://github.com/luongbinhf/viTek/issues).

---

## English

**viTek** is built with strict on-device privacy by design:

1. **No Data Collection:** viTek does not collect, transmit to external servers, sell, or share any text you type, keystroke history, or personal identifiers.
2. **100% On-Device Processing:** All Vietnamese typing (Telex/VNI), spell-checking, shortcut expansion, text conversion, word/emoji suggestions, and Apple Intelligence writing features run entirely on your device.
3. **No Full Access (iOS/iPadOS) & Zero `INTERNET` Permission (Android):** The `viTekKeyboard` extension declares `RequestsOpenAccess = false`; the Android IME requests **no `INTERNET` permission**, includes no GMS/Firebase, and honors password fields and incognito mode (`IME_FLAG_NO_PERSONALIZED_LEARNING`).
4. **100% Offline Linux (`fcitx5-vitek`) & Windows (`vitek-tsf`):** Powered by the zero-dependency Rust core with no network access; password fields (`CapabilityFlag::Password` / `IS_PASSWORD`) pass straight through without learning.
5. **Local Storage & Optional iCloud Sync:**
   - Typing preferences, shortcuts, personal exception words (including words added only if you enable *Auto-learn English on Escape* — off by default — or add manually), on-device personal 1–3 word frequency counts (capped at 500 entries per tier), and Clipboard History (up to 25 pinned + 25 recent items; on macOS skipping concealed password-manager pasteboard types and common token/key formats) are stored locally and clearable anytime.
   - **iCloud Sync is optional and OFF by default.** Only after you enable **iCloud Sync** does viTek sync typing settings and shortcuts via `NSUbiquitousKeyValueStore`; pinned Clipboard snippets, recent Clipboard items, and learned personal vocabulary sync only when their specific sub-toggles are also enabled (turning a sub-toggle off removes its corresponding keys from iCloud KVS). Typed text is never synced.
6. **No Tracking:** viTek includes no third-party analytics or advertising SDKs (`NSPrivacyTracking = false`).
7. **Contact:** For privacy questions, please open an issue at [GitHub Issues](https://github.com/luongbinhf/viTek/issues).
