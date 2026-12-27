# `fcitx5-vitek` — Bộ gõ tiếng Việt viTek cho Linux (Fcitx5)

`fcitx5-vitek` kết nối **Fcitx5 5.1+** (Wayland, KDE Plasma, Hyprland, Sway, X11) trực tiếp với lõi Rust **`CoreRust/vitek-core`** (~800 KB, 0 dependency ngoài) qua C11 ABI v1 ([vitek_core.h](../../../Sources/CVitekCoreHeaders/include/vitek_core.h)).

## Tính năng chính
- **Telex & VNI tự động nhận diện**, chuẩn dấu `hoà`/`hòa`, khôi phục đảo phím tốc độ cao (`>100 WPM`), bảo vệ từ tiếng Anh/code (`camelCase`, `snake_case`, URL, email).
- **An toàn trên Wayland & X11:** dùng `setClientPreedit`/`setPreedit` chuẩn và `SurroundingText` theo codepoint UTF-8, **không bắn `Backspace` giả**.
- **Bảo vệ ô mật khẩu & tự chuyển `EN` trong Terminal:** tôn trọng `CapabilityFlag::Password`, `CapabilityFlag::Terminal`, danh sách loại trừ (`kitty`, `alacritty`, `foot`, `ghostty`, `wezterm`, `konsole`, `gnome-terminal`…) và **nhớ `VI/EN` theo từng ứng dụng**.
- **Chọn gợi ý 1 phím `Tab`** (tuỳ chọn `Tab hoặc Space` / `⌥Space`), chuyển chọn `Alt+Tab` / `Ctrl+N` / `Ctrl+P`, chọn nhanh `Alt+1..5`, `Esc` ẩn thanh hoặc khôi phục phím thô.
- **Tiện ích tích hợp:** máy tính nhanh (`=45k*12`), shortcode Emoji (`:cuoi`), sửa đồng âm (`chỉnh chu` → `chỉn chu`), dấu câu thông minh & `{{cursor}}` trong gõ tắt.

## Kiểm thử nhanh adapter (không cần cài Fcitx5)
```bash
scripts/verify_linux_fcitx5.sh
```

## Build từ mã nguồn

```bash
# 1. Cài dependencies (Debian / Ubuntu)
sudo apt install cmake ninja-build pkg-config cargo rustc \
  libfcitx5core-dev libfcitx5config-dev libfcitx5utils-dev

# 2. Build lõi Rust
cargo build --release --manifest-path CoreRust/Cargo.toml -p vitek-core

# 3. Build & cài fcitx5-vitek
cmake -S Apps/linux/fcitx5-vitek -B build-fcitx5 -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DVITEK_BUILD_FCITX5_ADDON=ON \
  -DCMAKE_INSTALL_PREFIX=/usr
cmake --build build-fcitx5
ctest --test-dir build-fcitx5 --output-on-failure
sudo cmake --install build-fcitx5
```

## Cấu hình người dùng
- **Phím đổi nhanh `VI ↔ EN` mặc định:** `Alt+Shift+V` (đổi trong Fcitx5 ConfigTool → `viTek`).
- **Tệp gõ tắt tuỳ chọn:** `~/.config/fcitx5/vitek/shortcuts.txt` (hỗ trợ `<tắt>\t<cụm thay>`, `<tắt>:<cụm thay>`, CSV, `{{cursor}}`, `\n`).
- **Từ ngoại lệ tiếng Anh tuỳ chọn:** `~/.config/fcitx5/vitek/english_words.txt` (mỗi dòng 1 từ).

## Lưu ý Wayland / Chromium / Electron
Với Chrome, VS Code, Discord hoặc Slack trên Wayland, chạy kèm:
```bash
--enable-features=UseOzonePlatform --ozone-platform=wayland --enable-wayland-ime
```
