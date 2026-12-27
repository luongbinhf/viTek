<div align="center">

<p>
  <img src="assets/brand/vitek-logo.png" alt="viTek Logo" width="96" height="96">
  &nbsp;&nbsp;&nbsp;
  <img src="assets/brand/vitek-mascot.png" alt="viTek Lac Owl Mascot" width="112" height="112">
</p>

# viTek

**100% Swift 6 Native Vietnamese Input Method · MIT Open Source for Apple Silicon, iPhone & iPad**

**[🇻🇳 Tiếng Việt](README.md)** | **🇬🇧 English**

[Website & Live Demo](https://luongbinhf.github.io/viTek/) · [Releases](https://github.com/luongbinhf/viTek/releases) · [Docs](docs/README.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-0B66E4.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%2014%2B%20%7C%20iOS%20%26%20iPadOS%2026%2B-053A8F.svg)](#getting-started)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Strict-F05138.svg)](Package.swift)
[![Release](https://img.shields.io/badge/Release-20261128.1.001-F7B529.svg)](https://github.com/luongbinhf/viTek/releases)
[![Live Demo](https://img.shields.io/badge/GitHub%20Pages-Try%20Live-16A34A.svg)](https://luongbinhf.github.io/viTek/)

</div>

---

**viTek** is a **100% Swift 6 Native** Vietnamese input method built exclusively for **macOS 14+** and **iOS / iPadOS 26+**. The orthography engine (`VitekEngine`) and editing session (`VitekSession`) run completely on-device — zero FFI bridges, zero Accessibility permission required for typing, and zero telemetry.

Try typing `vieetj vie65t reset server userName github.com ` → expected result: **`việt việt reset server userName github.com `**.

## Why viTek? (6 Core Advantages)

1. **100% Swift 6 Native — Zero FFI Bridges:** One shared pure-Swift core across macOS, iOS, and iPadOS, compiled under `SWIFT_STRICT_CONCURRENCY = complete` with zero warnings.
2. **Type Without Accessibility (macOS) & Without Full Access (iOS):** Typing runs through standard InputMethodKit with no character-key tap; if Accessibility is already granted, an optional `.listenOnly` `flagsChanged`-only tap counts Command presses without reading text keys. iOS keyboard declares `RequestsOpenAccess = false`.
3. **Smart English & Code Protection:** Protects **304+ everyday English words**, disambiguates sentence context (`been`, `soon`, `noon`, `lose`, `as`/`á`), and applies **Smart Token Bypass** for `camelCase`, `snake_case`, URLs, emails, and `self.view`.
4. **Rock-Solid in Browsers & Electron:** `DocumentSession` verifies UTF-16 ranges before replacing text, supports Chrome/Safari/Spotlight inline autocomplete, and avoids synthetic Backspace hacks.
5. **Microsecond Latency on Apple Silicon:** Measured by `vitek-bench` (CPU thread time, 52,400 keys, real `.character` path) at **~1 µs** p50 and under **20 µs** p99 (CI gate: 50 µs p99; actual numbers vary slightly with machine load).
6. **MIT Open Source, Clean Data & SHA-256 Updates:** Strict clean-room provenance ([SOURCES.md](SOURCES.md)) and 1-click **SHA-256 verified** updates from GitHub Releases.

## Key Features

| Group | Capabilities |
|---|---|
| **1. Smart Bilingual & ANE Typing** | Per-word **Telex & VNI auto-detection** · Smooth **`uô ↔ ươ`** switching, **`viw` / `yw` / `uyw`** Quick Telex & **100+ WPM transposition recovery** (`tieegns` → `tiếng`) · Off-critical-path **ANE Core ML (`20 KB`)** sentence context disambiguation · Instant **`VI ↔ EN`** toggle & **`Esc`** raw-key undo |
| **2. Smart Macros, Semantic Ranking & Clipboard v2** | Automatic **collision-free shortcut mining** from repeated phrases (`cob → cảm ơn bạn`), case-preserving macros & **`{{date}}` / `{{time}}` / `{{datetime}}`** · **Trigram + `SemanticRanker`** prediction (`⌥ Space` / `⌥ 1–5`) · **Swift 27 Liquid Glass Clipboard** (`⌃⌥V` macOS & iOS **`📋`** / Smart Paste, URL/OTP/Phone/Hex/Code badges, concept-aware accent-insensitive search, **iCloud sync**) |
| **3. Cursor Quick Actions (`⌃⌥A`) & Apple Intelligence** | Floating **`⌃⌥A`** Liquid Glass palette replacing selected text in-place · **5 on-device `@Generable` Apple Intelligence modes** (*Restore Vietnamese Diacritics*, *Homophone Proofreader*, *Professional*, *Friendly*, *Clipboard Analyzer*) · Pure-Swift `TextConverter` (**`VNI` / `TCVN3` → `Unicode NFC`**) & **Apple Shortcuts** |
| **4. 120Hz iOS & iPadOS 26 Liquid Glass Keyboard** | Zero-Auto-Layout **`< 0.5 ms`** frame renderer, **`0 ms`** touch response, **Vietnamese Glide / Swipe typing (`GlideDecoder`)** & **`UIGlassEffect`** callouts · **Full-Size iPad Pro Layout** (`Tab`, `;/:`, `, / !`, `. / ?`, auto-collapsing in Floating Keyboard) · One-Handed, Split, 3-mode Duo Bridge & **Magic Keyboard** |

## Getting Started

<div align="center">
  <img src="assets/brand/dmg-background@2x.png" alt="viTek Visual macOS DMG Installer" width="600">
</div>

- **macOS (Homebrew Cask):**
  ```sh
  brew tap luongbinhf/vitek https://github.com/luongbinhf/viTek
  brew install --cask luongbinhf/vitek/vitek
  ```
- **macOS (Visual .DMG):** Download `viTek-20261128.1.001.dmg` from [GitHub Releases](https://github.com/luongbinhf/viTek/releases), drag **Cài viTek** to `Applications`, and open it once to register **viTek** (`🌐` or `⌃ Space`). See [macOS Install Guide](docs/INSTALL.md).
- **Build from Source (macOS):** Run `CONFIGURATION=Release scripts/install_dev.sh` (Apple Silicon, Xcode with macOS 26+ SDK, XcodeGen).
- **iPhone & iPad:** Run `xcodegen generate --spec Apps/iOS/project.yml`, build or follow [App Store / TestFlight Guide](docs/APPSTORE.md), and enable **viTek** in **Settings → General → Keyboard → Keyboards**.

## Versioning (`YYYYMMDD.X.YYY`) & Verification

- **Format:** `YYYYMMDD` (release date) · `X` (major release counter) · `YYY` (3-digit padded build for macOS/GitHub Releases, e.g. **`20261128.1.001`**; unpadded **`20261128.1.1`** for iOS App Store Connect).

```sh
scripts/version.sh check                  # Verify macOS, iOS & Casks/vitek.rb versions match
swift test -Xswiftc -warnings-as-errors   # Engine/Session/Repository unit tests (warnings as errors)
python3 -I scripts/generate_site_data.py --check # Verify website data & vectors match Swift engine
node --test scripts/test_site.mjs         # Check 849 Swift vectors against web playground engine
swift run -c release vitek-eval           # Orthography, bilingual (oracle hint) & semantic ranking
swift run -c release vitek-bench          # CPU-thread-time bench (CI gate p99 < 50 µs, exits 1 on breach)
swift run -c release vitek-prediction-bench # Local word lookup bench (excludes Emoji/UI/NSSpellChecker)
scripts/release.sh --local                # Build local test DMG
```

## Repository Structure

| Path | Responsibility |
|---|---|
| `Sources/VitekEngine` | Vietnamese orthography, Telex/VNI, bilingual disambiguation & Smart Bypass (pure Swift) |
| `Sources/VitekSession` | `DocumentSession`, `InputSession`, macros, predictions, `EmojiSuggestions`, `PersonalFrequency`, `TextConverter` |
| `Sources/vitek-*` | CLI (`vitek`), keystroke & prediction benchmarks, wordlist generator |
| `Apps/macOS` | InputMethodKit host (`viTek`), `VI ↔ EN` Liquid Glass HUD, Settings window, SHA-256 updater & `viTekInstaller` |
| `Apps/iOS` | `viTekMobile` host app, `viTekKeyboard` (`Aa` tools, hardware keyboard, Split/One-Handed UI), `viTekWidgets`, `UITests` |
| `Apps/Shared` | Apple Intelligence (`WritingView`), `AppIntents`, `CloudSettingsSync`, `IOSKeyboardSettings`, `BrandMascot`, Privacy Manifest |
| `Tests` | Engine/Session/Repository tests, Cocoa harness, Installer smoke test & macOS compatibility tests |
| `Casks` & `site` | Homebrew Cask (`Casks/vitek.rb`) & interactive GitHub Pages landing site (`site/`) |
| `assets/brand` & `scripts` | Lac Owl mascot, squircle logos, Retina DMG background & build/release/versioning scripts |
| `docs` | Architecture, engine spec, UX, install, App Store guide, roadmap & compatibility matrix |

## Contributing & License

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), [PRIVACY.md](PRIVACY.md), and [Documentation Index](docs/README.md).

**viTek** is released under the **[MIT License](LICENSE)** (`Copyright © 2026 Binh Luong / viTek Contributors`).
