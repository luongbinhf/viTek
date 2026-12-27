# Chính sách Bảo mật & Quyền riêng tư (Security Policy)

## Cam kết cốt lõi

**viTek** là bộ gõ tiếng Việt chạy **100% cục bộ trên thiết bị**:

- **Không thu thập văn bản đang gõ:** Toàn bộ xử lý Telex/VNI, chính tả, gõ tắt và gợi ý từ/Emoji (`VitekEngine`, `VitekSession`, `CoreRust/vitek-core`) thực thi hoàn toàn trong tiến trình của bộ gõ, không gửi dữ liệu gõ phím ra máy chủ bên ngoài.
- **macOS (`InputMethodKit`):** Không dùng `CGEventTap` để đọc hay chặn phím chữ khi gõ tiếng Việt. Nếu người dùng đã cấp quyền Trợ năng, viTek có thể chạy thêm một `.listenOnly` session tap chỉ nhận `flagsChanged` (không phím chữ, luôn trả nguyên sự kiện) để đếm phím Command giúp chốt từ trước phím tắt `⌘` nhả nhanh. Quyền Trợ năng là tuỳ chọn: ngoài việc bật tap đếm modifier trên, quyền này còn được `AccessibilityCaret` dùng chỉ để đọc toạ độ con trỏ (không đọc nội dung ô) hiển thị thanh gợi ý trong Chromium/Electron.
- **iOS / iPadOS (`RequestsOpenAccess = false`):** Bàn phím hoạt động đầy đủ ngay cả khi người dùng tắt *Cho phép truy cập đầy đủ*.
- **Linux (`fcitx5-vitek`), Windows (`vitek-tsf`) & Android (`viTek Keyboard`):** Dùng chung lõi Rust thuần `std` (0 dependency bên thứ ba). Không dùng hook `WH_KEYBOARD_LL`/`SendInput(VK_BACK)` hay `XSendEvent` giả; tự động pass-through và không học từ trên ô mật khẩu. Riêng Android khai báo **0 quyền `INTERNET`**, không tích hợp GMS/Firebase và tôn trọng `IME_FLAG_NO_PERSONALIZED_LEARNING` (chế độ ẩn danh).
- **Cập nhật xác minh SHA-256 & chữ ký mã:** Chức năng cập nhật từ GitHub Releases yêu cầu bắt buộc tệp mã băm **SHA-256** (từ chối cập nhật nếu thiếu file `.dmg.sha256`), kiểm tra định danh bundle và chữ ký mã (`SecStaticCode`) của cả `Cài viTek.app` lẫn `Contents/Helpers/viTek.app` trước khi mở bộ cài.

## Phiên bản được hỗ trợ

| Phiên bản | Trạng thái |
|---|---|
| Mới nhất (`YYYYMMDD.X.YYY` trên nhánh `main`) | Được hỗ trợ & vá lỗi bảo mật |
| Các bản phát hành cũ hơn | Không còn nhận bản vá riêng (vui lòng cập nhật bản mới nhất) |

## Báo cáo lỗ hổng bảo mật

Vui lòng **không** mở Issue công khai cho các lỗ hổng bảo mật (chèn mã, vượt sandbox, rò rỉ dữ liệu bộ nhớ đệm/clipboard, giả mạo bản cập nhật).

Thay vào đó, hãy gửi báo cáo riêng tư qua **GitHub Security Advisories**:
- Truy cập: https://github.com/luongbinhf/viTek/security/advisories/new
- Đính kèm nền tảng/phiên bản (macOS / iOS / Linux / Windows / Android), số phiên bản viTek (`VERSION`), mô tả cách tái hiện và mức độ ảnh hưởng.

Chúng tôi sẽ phản hồi xác nhận trong vòng **48 giờ** và phát hành bản vá kèm ghi nhận người báo cáo (nếu bạn đồng ý).
