# `viTek for Windows` — TSF In-Proc COM Text Service

Bộ gõ tiếng Việt **viTek** gốc cho **Windows 11 / 10 (`x64` & `ARM64`)** xây dựng theo chuẩn **Text Services Framework (TSF)**, liên kết trực tiếp với lõi Rust **`CoreRust/vitek-core`** (`vitek_core.dll`, 0 dependency ngoài).

## Điểm khác biệt cốt lõi
- **Không dùng `WH_KEYBOARD_LL` / `SendInput(VK_BACK)` giả:** mọi thao tác sửa chữ, thay thế từ gợi ý và đặt con trỏ `{{cursor}}` đều đi qua `ITfRange` & `ITfComposition` (UTF-16 chuẩn) trong `ITfEditSession` (`TF_ES_READWRITE | TF_ES_SYNC`).
- **Tương thích UWP / WinUI / Chrome / Edge / VS Code / Excel:** đăng ký đầy đủ `GUID_TFCAT_TIPCAP_IMMERSIVESUPPORT`, `GUID_TFCAT_TIPCAP_COMLESS`, `GUID_TFCAT_TIPCAP_SECUREMODE`.
- **Bảo vệ mật khẩu & tự chuyển `EN` trong Terminal:** kiểm tra `IS_PASSWORD` / `IS_NUMERIC_PASSWORD` (`GUID_PROP_INPUTSCOPE`), `TF_SD_READONLY`, và tự chuyển `EN` cho `WindowsTerminal.exe`, `cmd.exe`, `powershell.exe`, `pwsh.exe`, `alacritty.exe`, `wezterm-gui.exe`.

## Kiểm thử nhanh adapter UTF-16 (trên macOS/Linux/Windows)
```bash
scripts/verify_windows_tsf.sh
```

## Build từ mã nguồn (Windows MSVC)

```powershell
cargo build --release --manifest-path CoreRust/Cargo.toml -p vitek-core
cmake -S Apps/windows/vitek-tsf -B build-tsf -A x64
cmake --build build-tsf --config Release
ctest --test-dir build-tsf -C Release --output-on-failure

# Đăng ký COM TIP (Developer Prompt với quyền Admin):
regsvr32 build-tsf\Release\vitek_tsf.dll
```
