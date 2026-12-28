<div align="center">

<p>
  <img src="assets/brand/vitek-logo.png" alt="Logo viTek" width="92" height="92">
  &nbsp;&nbsp;&nbsp;
  <img src="assets/brand/vitek-mascot.png" alt="Linh vật viTek (Cú Lạc)" width="108" height="108">
</p>

# viTek

**Bộ gõ tiếng Việt mã nguồn mở đa nền tảng · Spec-Locked Dual-Core (Swift 6 Native cho Apple · Rust thuần `std` cho Linux, Windows & Android)**

**🇻🇳 Tiếng Việt** | **[🇬🇧 English](README.en.md)**

[Trang chủ & Gõ thử](https://luongbinhf.github.io/viTek/) · [Tải về](https://github.com/luongbinhf/viTek/releases) · [Tài liệu](docs/README.md) · [Quyền riêng tư](PRIVACY.md) · [Bảo mật](SECURITY.md) · [Changelog](CHANGELOG.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-0B66E4.svg)](LICENSE)
[![Apple](https://img.shields.io/badge/Apple-Swift%206%20Native-F05138.svg)](Package.swift)
[![Cross-Platform](https://img.shields.io/badge/Linux%20%7C%20Windows%20%7C%20Android-Rust%200--dep%20(C11%20ABI%20v1)-DEA584.svg)](CoreRust/vitek-core)
[![Parity](https://img.shields.io/badge/Golden%20Vectors-1%2C116%2F1%2C116-16A34A.svg)](spec/test-vectors.json)
[![Release](https://img.shields.io/badge/Release-20261228.1.001-F7B529.svg)](https://github.com/luongbinhf/viTek/releases)
[![Live Demo](https://img.shields.io/badge/Web%20Playground-Gõ%20thử%20trực%20tuyến-16A34A.svg)](https://luongbinhf.github.io/viTek/)

</div>

---

**viTek** là bộ gõ tiếng Việt **100% xử lý trên thiết bị**, thiết kế theo kiến trúc **Spec-Locked Dual-Core, Native Hosts**: **Swift 6 Native (0 FFI)** cho hệ sinh thái Apple (`macOS 14+`, `iOS & iPadOS 26+`) và lõi **Rust thuần `std` (~1,0 MB, 0 crate bên thứ ba)** xuất **C11 ABI v1 (30 ký hiệu)** cho **Linux (`fcitx5-vitek` & `ibus-vitek`), Windows (`vitek-tsf` & `viTekSettings.exe`) và Android**. Cả hai lõi khoá tương đương 100% qua bộ kiểm thử vàng **`spec/test-vectors.json` (1.116 vector)** và hỗ trợ đồng bộ mã hoá đầu cuối **`.viteksync` v1 (PBKDF2-HMAC-SHA256 + ChaCha20-Poly1305)**.

Gõ thử `vieetj vie65t reset server userName github.com ` → **`việt việt reset server userName github.com `**.

## Nền tảng hỗ trợ

| Nền tảng | Lõi & Tích hợp | Trạng thái | Hướng dẫn |
|---|---|---|---|
| **macOS 14+** *(Apple Silicon)* | Swift 6 Native (`InputMethodKit`) | Ổn định (`20261228.1.001`) | [Cài đặt macOS](docs/INSTALL.md) |
| **iOS & iPadOS 26+** | Swift 6 Native (`UIInputViewController`) | Ổn định | [App Store / TestFlight](docs/APPSTORE.md) |
| **Linux** *(Wayland / X11)* | Rust `vitek-core` + `fcitx5-vitek` & **`ibus-vitek`** | MVP (CI xanh) | [Fcitx5](Apps/linux/fcitx5-vitek/README.md) · [IBus](Apps/linux/ibus-vitek/README.md) |
| **Windows 10/11** *(`x64` / `ARM64`)* | Rust `vitek-core` + `vitek-tsf` (Overlay + `viTekSettings.exe`) | MVP (CI xanh) | [vitek-tsf](Apps/windows/vitek-tsf/README.md) |
| **Android** *(15/16, 16 KB page)* | Rust `vitek-core` + C11 JNI + Compose M3 | MVP (CI xanh) | [viTek Android](Apps/android/README.md) |
| **Web Playground** | JS engine đồng bộ **855 vector** Swift | Trực tuyến | [Gõ thử ngay](https://luongbinhf.github.io/viTek/) |

## Tính năng cốt lõi

| Nhóm | Điểm nổi bật |
|---|---|
| **Bộ gõ Song ngữ** | Tự nhận **Telex & VNI** từng từ · đổi mượt **`uô ↔ ươ`**, gõ nhanh **`viw`/`yw`/`uyw`**, khôi phục đảo phím **>100 WPM** (`tieegns` → `tiếng`) · bảo vệ **306 từ tiếng Anh** (`EnglishWords.all`), khử mơ hồ ngữ cảnh & **Smart Token Bypass** (`camelCase`, `snake_case`, URL, email) · tự tắt dấu ở Terminal/ô mật khẩu và nhớ **`VI/EN` theo từng ứng dụng** |
| **Gợi ý cụm từ & Phím tắt** | **0 gạch chân & tắt gợi ý mặc định trên cả 5 nền tảng** (bật tuỳ chọn khi cần) · không dùng `NSSpellChecker`, gợi ý cụm hoàn chỉnh (`cơ sở ` → `dữ liệu`), nhận bằng **`Tab`** *(tuỳ chọn **`Tab hoặc Space`** / **`⌥Space`**)*, chuyển `⌥Tab`/`⌃N`/`⌃P`, `⌥1–5`, `Esc` ẩn/hoàn tác · tuỳ chỉnh phím **`VI ↔ EN`**, **Clipboard** (`⌃⌥V`), **Công cụ chữ/AI** (`⌃⌥A`) |
| **Tiện ích Offline & Macro** | Máy tính nhanh **`=45k*12`** trả **2 đầu ra** (số + chữ tiếng Việt) · shortcode **`:emoji`** · **314 cặp sửa đồng âm/chính tả** (2 & 3 tiếng) + **Sửa chính tả & Hoàn thiện câu ngoại tuyến** · **2.078 mục từ vựng** + **4 gói chuyên ngành tuỳ chọn** (`tech`, `finance`, `legal`, `medical`) · `SmartPunctuation` v2 (nhận diện câu hỏi held-out **F1=100%**) · `DiacriticRestorer`, `TeencodeNormalizer`, `VietnameseNumbers`, **`VNI`/`TCVN3` → `NFC`** · macro `{{date}}`, `{{time}}`, `{{clipboard}}`, `{{uuid}}`, `{{cursor}}` · sao lưu **`.vitekbackup` v1** tombstone-safe trên **5 OS & CLI** |
| **Riêng tư & Hiệu năng** | **100% cục bộ** — macOS không cần quyền Trợ năng để gõ, iOS `RequestsOpenAccess = false`, Android **0 quyền `INTERNET`** & không GMS, iCloud Sync mặc định tắt · Swift Apple Silicon p99 **`< 10 µs`** (CI `< 50 µs`), tra gợi ý p50 **`19,5 µs`**, lõi Rust stripped **~991 KB** (0 dependency ngoài), dữ liệu sạch ([SOURCES.md](SOURCES.md)) |

## Kiến trúc

```text
   Sources/VitekEngine  ·  Sources/VitekSession  ·  spec/test-vectors.json (1.098 vector)
                │                                              │
                │ Swift 6 Native (0 FFI)                       │ generate_rust_data.py +
                ▼                                              │ 100% golden parity
     Apple (macOS · iOS · iPadOS)                              ▼
   IMKInputController / UIInputView             CoreRust/vitek-core (0 dep, ~991 KB)
                                                      C11 ABI v1 (vitek_core.h)
                                                 ┌─────────────┼─────────────┐
                                                 ▼             ▼             ▼
                                               Linux        Windows       Android
                                           fcitx5-vitek    vitek-tsf     C11 JNI +
                                             (C++20)      (COM TSF)     Compose M3
```

Chi tiết kiến trúc & lộ trình: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · [docs/MULTIPLATFORM-ROADMAP.md](docs/MULTIPLATFORM-ROADMAP.md).

## Cài đặt & Build nhanh

<div align="center">
  <img src="assets/brand/dmg-background@2x.png" alt="Khung cài đặt DMG trực quan của viTek" width="560">
</div>

- **macOS (Homebrew Cask):**
  ```sh
  brew tap luongbinhf/vitek https://github.com/luongbinhf/viTek
  brew install --cask luongbinhf/vitek/vitek
  ```
- **macOS (.DMG / Mã nguồn):** Tải `viTek-20261228.1.001.dmg` từ [GitHub Releases](https://github.com/luongbinhf/viTek/releases) hoặc chạy `CONFIGURATION=Release scripts/install_dev.sh`. Chi tiết tại [docs/INSTALL.md](docs/INSTALL.md).
- **iOS & iPadOS:** Chạy `xcodegen generate --spec Apps/iOS/project.yml`, build lên máy hoặc xem [hướng dẫn App Store / TestFlight](docs/APPSTORE.md).
- **Linux · Windows · Android:** Build lõi Rust dùng chung bằng:
  ```sh
  cargo build --release --manifest-path CoreRust/Cargo.toml -p vitek-core
  ```
  Sau đó làm theo hướng dẫn riêng từng host: [Linux (`fcitx5-vitek`)](Apps/linux/fcitx5-vitek/README.md) · [Windows (`vitek-tsf`)](Apps/windows/vitek-tsf/README.md) · [Android (`viTek Keyboard`)](Apps/android/README.md).

## Kiểm thử & Phiên bản (`YYYYMMDD.X.YYY`)

Số phiên bản quản lý tại tệp `VERSION` (vd. **`20261128.1.001`** trên macOS/GitHub Releases; tự bỏ số `0` đệm đầu thành **`20261128.1.1`** trên App Store Connect).

```sh
# Apple & đặc tả chung
scripts/version.sh check                                 # Đồng bộ VERSION, xcconfig & Casks/vitek.rb
swift test -Xswiftc -warnings-as-errors                  # Engine, Session, CVitekCore & Repository tests
swift run vitek-spec --check spec/test-vectors.json      # Kiểm định 1.111 vector vàng đa nền tảng
swift run -c release vitek-eval                          # Đánh giá 12 suite (gồm 5 bộ held-out)
swift run -c release vitek-bench                         # Benchmark CPU thread time (cổng CI p99 < 50 µs)

# Đa nền tảng (Rust Core + Linux / Windows / Android)
scripts/verify_rust_c_abi.sh                             # Rust 1.111 vector + C11 ABI smoke test
scripts/verify_linux_fcitx5.sh                           # Adapter C++20 Linux Fcitx5 (17/17 kịch bản)
scripts/verify_windows_tsf.sh                            # Adapter C++20 UTF-16 Windows TSF (18/18 kịch bản)
scripts/verify_android_jni.sh                            # Cầu nối C11 JNI trên JVM (13/13 kịch bản)

# Trang chủ & Web Playground
python3 -I scripts/generate_site_data.py --check         # Kiểm dữ liệu site khớp Swift engine
node --test scripts/test_site.mjs                        # Đối chiếu 855 vector Swift với JS engine
```

## Cấu trúc dự án

| Đường dẫn | Vai trò |
|---|---|
| `Sources/VitekEngine` | Engine chính tả, Telex/VNI, khử mơ hồ Anh–Việt & Smart Bypass (Swift thuần) |
| `Sources/VitekSession` | Phân nhóm theo miền: `Session/`, `Prediction/`, `NLP/`, `Shortcuts/`, `English/`, `Storage/` (gồm `.vitekbackup` v1) |
| `Sources/CVitekCore*`, `Sources/vitek-*` | Header C11 ABI v1 (**28 ký hiệu**), `CVitekCore` tham chiếu, CLI (`vitek`), `vitek-spec`, benchmark & `vitek-eval` |
| `CoreRust/vitek-core` | Lõi Rust thuần `std` (0 dependency, ~1,0 MB): `engine/`, `session/`, `nlp/`, `storage/` xuất C11 ABI v1 |
| `spec/` | Bộ kiểm thử vàng `test-vectors.json` (**1.111 vector**) khoá tương đương Swift ↔ Rust |
| `Apps/macOS`, `Apps/iOS`, `Apps/Shared` | Host Apple phân nhóm gọn (`Controller/`, `Panels/`, `Settings/`, `Writing/`, `Brand/`, `Intelligence/`, `Intents/`) |
| `Apps/linux`, `Apps/windows`, `Apps/android` | Addon `fcitx5-vitek` (C++20), `vitek-tsf` (COM TSF UTF-16) & Android IME (C11 JNI, 0 `INTERNET`) |
| `Tests/` | Unit tests Swift, `CVitekCoreSmoke` (C11), `InstallerSmoke` & QA tương thích macOS |
| `Casks/`, `site/` | Homebrew Cask (`Casks/vitek.rb`) & trang chủ GitHub Pages tương tác (`site/`) |
| `assets/brand/`, `scripts/` | Bộ nhận diện Cú Lạc, nền DMG Retina & script build/phát hành/kiểm thử |
| `docs/` | Kiến trúc, đặc tả engine, UX, cài đặt, App Store, lộ trình đa nền tảng & tương thích |

## Đóng góp & Giấy phép

Xem [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), [PRIVACY.md](PRIVACY.md), [SOURCES.md](SOURCES.md) và [mục lục tài liệu](docs/README.md).

**viTek** phát hành theo **[Giấy phép MIT](LICENSE)** (`Copyright © 2026 Binh Luong / viTek Contributors`).
