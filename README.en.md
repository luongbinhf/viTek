<div align="center">

<p>
  <img src="assets/brand/vitek-logo.png" alt="viTek Logo" width="92" height="92">
  &nbsp;&nbsp;&nbsp;
  <img src="assets/brand/vitek-mascot.png" alt="viTek Lac Owl Mascot" width="108" height="108">
</p>

# viTek

**Open-Source Cross-Platform Vietnamese Input Method · Spec-Locked Dual-Core (Swift 6 Native for Apple · Zero-Dep Rust for Linux, Windows & Android)**

**[🇻🇳 Tiếng Việt](README.md)** | **🇬🇧 English**

[Website & Live Demo](https://luongbinhf.github.io/viTek/) · [Releases](https://github.com/luongbinhf/viTek/releases) · [Docs](docs/README.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-0B66E4.svg)](LICENSE)
[![Apple](https://img.shields.io/badge/Apple-Swift%206%20Native-F05138.svg)](Package.swift)
[![Cross-Platform](https://img.shields.io/badge/Linux%20%7C%20Windows%20%7C%20Android-Rust%200--dep%20(C11%20ABI%20v1)-DEA584.svg)](CoreRust/vitek-core)
[![Parity](https://img.shields.io/badge/Golden%20Vectors-1%2C098%2F1%2C098-16A34A.svg)](spec/test-vectors.json)
[![Release](https://img.shields.io/badge/Release-20261128.1.001-F7B529.svg)](https://github.com/luongbinhf/viTek/releases)
[![Live Demo](https://img.shields.io/badge/Web%20Playground-Try%20Live-16A34A.svg)](https://luongbinhf.github.io/viTek/)

</div>

---

**viTek** is a **100% on-device** Vietnamese input method built on a **Spec-Locked Dual-Core, Native Hosts** architecture: **Swift 6 Native (zero FFI)** for Apple (`macOS 14+`, `iOS & iPadOS 26+`) and a **pure `std` Rust core (~991 KB, zero external crates)** exporting **C11 ABI v1** for **Linux, Windows, and Android**. Both cores are locked to 100% behavioral parity by **`spec/test-vectors.json` (1,098 golden vectors)**.

Try typing `vieetj vie65t reset server userName github.com ` → **`việt việt reset server userName github.com `**.

## Platform Matrix

| Platform | Core & Native Host | Status | Guide |
|---|---|---|---|
| **macOS 14+** *(Apple Silicon)* | Swift 6 Native (`InputMethodKit`) | Stable (`20261128.1.001`) | [macOS Install](docs/INSTALL.md) |
| **iOS & iPadOS 26+** | Swift 6 Native (`UIInputViewController`) | Stable | [App Store / TestFlight](docs/APPSTORE.md) |
| **Linux** *(Wayland / X11)* | Rust `vitek-core` + `fcitx5-vitek` (C++20) | MVP (CI green) | [fcitx5-vitek](Apps/linux/fcitx5-vitek/README.md) |
| **Windows 10/11** *(`x64` / `ARM64`)* | Rust `vitek-core` + `vitek-tsf` (COM TSF) | MVP (CI green) | [vitek-tsf](Apps/windows/vitek-tsf/README.md) |
| **Android** *(15/16, 16 KB page)* | Rust `vitek-core` + C11 JNI + Compose M3 | MVP (CI green) | [viTek Android](Apps/android/README.md) |
| **Web Playground** | JS engine synced to **855** Swift vectors | Live | [Try Online](https://luongbinhf.github.io/viTek/) |

## Core Capabilities

| Group | Highlights |
|---|---|
| **Bilingual Engine** | Per-word **Telex & VNI auto-detection** · smooth **`uô ↔ ươ`**, **`viw`/`yw`/`uyw`** Quick Telex, **>100 WPM** transposition recovery (`tieegns` → `tiếng`) · protects **306 English words** (`EnglishWords.all`), context disambiguation & **Smart Token Bypass** (`camelCase`, `snake_case`, URLs, emails) · auto-`EN` in Terminals/password fields & per-app **`VI/EN`** |
| **Calm Phrase Suggestions & Shortcuts** | **Zero underline & suggestions off by default across all 5 OSes** (opt-in) · zero `NSSpellChecker` stalls, complete multi-word phrases (`cơ sở ` → `dữ liệu`), **`Tab`** accept *(optional **`Tab or Space`** / **`⌥Space`**)*, `⌥Tab`/`⌃N`/`⌃P`, `⌥1–5`, `Esc` dismiss/undo · customizable **`VI ↔ EN`**, **Clipboard** (`⌃⌥V`), **Quick Actions** (`⌃⌥A`) |
| **Offline Tools & Macros** | **`=45k*12`** dual-output calculator (number + Vietnamese words) · **`:emoji`** shortcodes · **314 homophone/spelling pairs** (2- & 3-word) + **Offline Proofread & Sentence Polish** · **2,078 vocabulary entries** (1,011 unique words) · `SmartPunctuation` v2 (held-out question **F1=100%**) · `DiacriticRestorer`, `TeencodeNormalizer`, `VietnameseNumbers`, **`VNI`/`TCVN3` → `NFC`** · macros `{{date}}`, `{{time}}`, `{{clipboard}}`, `{{uuid}}`, `{{cursor}}` · tombstone-safe **`.vitekbackup` v1** across **all 5 OSes & CLI** |
| **Privacy & Performance** | **100% on-device** — macOS needs zero Accessibility for typing, iOS `RequestsOpenAccess = false`, Android **0 `INTERNET` permission** & no GMS, iCloud Sync off by default · Swift Apple Silicon p99 **`< 10 µs`** (CI `< 50 µs`), local prediction p50 **`19.5 µs`**, stripped Rust core **~991 KB** (0 external crates), clean-room provenance ([SOURCES.md](SOURCES.md)) |

## Architecture

```text
   Sources/VitekEngine  ·  Sources/VitekSession  ·  spec/test-vectors.json (1,098 vectors)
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

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/MULTIPLATFORM-ROADMAP.md](docs/MULTIPLATFORM-ROADMAP.md) for full details.

## Quick Install & Build

<div align="center">
  <img src="assets/brand/dmg-background@2x.png" alt="viTek Visual macOS DMG Installer" width="560">
</div>

- **macOS (Homebrew Cask):**
  ```sh
  brew tap luongbinhf/vitek https://github.com/luongbinhf/viTek
  brew install --cask luongbinhf/vitek/vitek
  ```
- **macOS (.DMG / Source):** Download `viTek-20261128.1.001.dmg` from [GitHub Releases](https://github.com/luongbinhf/viTek/releases) or run `CONFIGURATION=Release scripts/install_dev.sh`. See [docs/INSTALL.md](docs/INSTALL.md).
- **iOS & iPadOS:** Run `xcodegen generate --spec Apps/iOS/project.yml`, build to device, or follow the [App Store / TestFlight Guide](docs/APPSTORE.md).
- **Linux · Windows · Android:** Build the shared Rust core:
  ```sh
  cargo build --release --manifest-path CoreRust/Cargo.toml -p vitek-core
  ```
  Then follow the host-specific guide: [Linux (`fcitx5-vitek`)](Apps/linux/fcitx5-vitek/README.md) · [Windows (`vitek-tsf`)](Apps/windows/vitek-tsf/README.md) · [Android (`viTek Keyboard`)](Apps/android/README.md).

## Verification & Versioning (`YYYYMMDD.X.YYY`)

`VERSION` is the single source of truth (e.g. **`20261128.1.001`** on macOS/GitHub Releases; unpadded **`20261128.1.1`** for iOS App Store Connect).

```sh
# Apple & shared spec
scripts/version.sh check                                 # Sync VERSION, xcconfigs & Casks/vitek.rb
swift test -Xswiftc -warnings-as-errors                  # Engine, Session, CVitekCore & Repository tests
swift run vitek-spec --check spec/test-vectors.json      # Verify 1,098 cross-platform golden vectors
swift run -c release vitek-eval                          # Evaluate 11 suites (incl. 4 held-out suites)
swift run -c release vitek-bench                         # CPU-thread-time bench (CI gate p99 < 50 µs)

# Cross-platform (Rust Core + Linux / Windows / Android)
scripts/verify_rust_c_abi.sh                             # Rust 1,098 vectors + C11 ABI smoke test
scripts/verify_linux_fcitx5.sh                           # C++20 Linux Fcitx5 adapter (16/16 scenarios)
scripts/verify_windows_tsf.sh                            # C++20 UTF-16 Windows TSF adapter (17/17 scenarios)
scripts/verify_android_jni.sh                            # C11 JNI bridge in JVM (12/12 scenarios)

# Website & Web Playground
python3 -I scripts/generate_site_data.py --check         # Verify site data matches Swift engine
node --test scripts/test_site.mjs                        # Verify 855 Swift vectors against JS engine
```

## Repository Structure

| Path | Responsibility |
|---|---|
| `Sources/VitekEngine` | Orthography, Telex/VNI, bilingual disambiguation & Smart Bypass (pure Swift) |
| `Sources/VitekSession` | Organized by domain: `Session/`, `Prediction/`, `NLP/`, `Shortcuts/`, `English/`, `Storage/` (incl. `.vitekbackup` v1) |
| `Sources/CVitekCore*`, `Sources/vitek-*` | C11 ABI v1 headers (**27 symbols**), reference `CVitekCore`, CLI (`vitek`), `vitek-spec`, benchmarks & `vitek-eval` |
| `CoreRust/vitek-core` | Pure `std` Rust core (0 dependencies, ~991 KB): `engine/`, `session/`, `nlp/`, `storage/` exporting C11 ABI v1 |
| `spec/` | `test-vectors.json` (**1,098 golden vectors**) locking Swift ↔ Rust parity |
| `Apps/macOS`, `Apps/iOS`, `Apps/Shared` | Apple hosts organized by role (`Controller/`, `Panels/`, `Settings/`, `Writing/`, `Brand/`, `Intelligence/`, `Intents/`) |
| `Apps/linux`, `Apps/windows`, `Apps/android` | `fcitx5-vitek` (C++20), `vitek-tsf` (COM TSF UTF-16) & Android IME (C11 JNI, 0 `INTERNET`) |
| `Tests/` | Swift unit tests, `CVitekCoreSmoke` (C11), `InstallerSmoke` & macOS compatibility QA |
| `Casks/`, `site/` | Homebrew Cask (`Casks/vitek.rb`) & interactive GitHub Pages site (`site/`) |
| `assets/brand/`, `scripts/` | Lac Owl mascot, Retina DMG background & build/release/verification scripts |
| `docs/` | Architecture, engine spec, UX, install, App Store guide, multi-platform roadmap & compatibility |

## Contributing & License

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), [PRIVACY.md](PRIVACY.md), [SOURCES.md](SOURCES.md), and the [Documentation Index](docs/README.md).

**viTek** is released under the **[MIT License](LICENSE)** (`Copyright © 2026 Binh Luong / viTek Contributors`).
