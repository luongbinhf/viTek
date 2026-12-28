# `ibus-vitek` — Bộ gõ viTek cho IBus (GNOME / Ubuntu / Fedora)

Engine IBus viết bằng **C++20**, liên kết trực tiếp với lõi Rust `CoreRust/vitek-core` (0 dependency, C11 ABI v1).

## Tính năng chính
- Tự động nhận diện **Telex / VNI**, kiểu dấu mới/cũ, kiểm tra chính tả, sửa đảo phím tốc độ cao.
- **Không gạch chân mặc định** (`IBUS_ATTR_UNDERLINE_NONE` / gõ trực tiếp qua `surroundingText` UTF-8).
- Tự chuyển **EN** và xoá bộ đệm trên ô `Password`, `PIN`, `Terminal`.
- Gõ tắt kèm `{{cursor}}`, `=calc`, `:emoji`, sửa từ vừa gõ, dấu câu thông minh & `vocabularyPacks` (`tech`, `finance`, `legal`, `medical`).
- Đồng bộ `.vitekbackup` v1 và **`.viteksync` v1 mã hoá E2EE** (PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305).

## Cài đặt & Cấu hình
```bash
sudo ./install.sh
ibus restart
```
Tệp cấu hình người dùng (tuỳ chọn): `~/.config/vitek/ibus.conf`, `shortcuts.txt`, `english_words.txt`.

Ví dụ `~/.config/vitek/ibus.conf`:
```ini
AutoDetectMethod = true
ToneStyle = modern
ShowSuggestions = false
SuggestionAcceptKey = Tab
VocabularyPacks = tech,finance
UsePreeditUnderline = false
```
