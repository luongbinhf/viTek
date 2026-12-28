# Checklist Phát hành Chính thức Đa nền tảng (`20YYYYMMDD.X.YYY`)

Tài liệu này hướng dẫn các bước cấu hình chữ ký số và cắt tag phát hành chính thức cho cả **5 nền tảng** (`macOS`, `iOS/iPadOS`, `Linux Fcitx5 + IBus`, `Windows TSF + viTekSettings.exe`, `Android 3-ABI APK`).

## 1. Kiểm tra tự động trước khi cắt tag

```bash
scripts/check_release_readiness.sh
```

Đảm bảo:
- `VERSION` khớp đồng bộ cả **10 tệp**: `VERSION`, `Apps/macOS/Config/Version.xcconfig`, `Apps/iOS/Config/Version.xcconfig`, `Casks/vitek.rb`, `Sources/CVitekCore/VitekCoreABI.swift`, `Apps/linux/packaging/arch/PKGBUILD`, `Apps/linux/packaging/nix/default.nix`, `Apps/windows/packaging/winget/luongbinhf.viTek.yaml`, `Apps/windows/packaging/scoop/vitek.json`, `Apps/android/fdroid/io.github.luongbinhf.vitek.yml`.
- `CHANGELOG.md` có mục tương ứng cho phiên bản mới.
- Toàn bộ `ci.yml` (**11/11 job**) xanh trên `main`.

## 2. Cấu hình GitHub Actions Secrets

Mở **GitHub → Settings → Secrets and variables → Actions** (hoặc dùng `gh secret set <NAME>`):

### macOS (bắt buộc để cắt tag release có ký & notarization)
| Secret | Mô tả |
|---|---|
| `DEVELOPER_ID_APPLICATION` | Tên chứng chỉ, ví dụ `Developer ID Application: Your Name (TEAMID)` |
| `DEVELOPER_ID_CERT_BASE64` | Nội dung tệp `.p12` mã hoá base64 (`base64 -i devid.p12 \| tr -d '\n'`) |
| `DEVELOPER_ID_CERT_PASSWORD` | Mật khẩu xuất tệp `.p12` |
| `DEVELOPMENT_TEAM` | Apple Team ID 10 ký tự |
| `NOTARY_PROFILE` | Tên profile `notarytool`, ví dụ `vitek-notary` |
| `ASC_KEY_ID` / `ASC_ISSUER_ID` / `ASC_PRIVATE_KEY_BASE64` | Dùng để đăng ký `notarytool` tự động trên CI (hoặc thay bằng `APPLE_ID` + `APPLE_APP_SPECIFIC_PASSWORD`) |

### iOS / iPadOS (TestFlight & App Store Connect — `.github/workflows/appstore.yml`)
- `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY_BASE64`.
- **Ghi chú tuân thủ xuất khẩu mã hoá (Export Compliance):** viTek giữ `ITSAppUsesNonExemptEncryption = false` trong `Apps/iOS/viTek/Info.plist` vì tính năng đồng bộ mã hoá tuỳ chọn `.viteksync` v1 sử dụng chuẩn mã hoá công khai **ChaCha20-Poly1305 / PBKDF2-HMAC-SHA256** (mã nguồn mở MIT). Khi nộp App Store Review có tích hợp mã hoá chuẩn cho ứng dụng thương mại/miễn phí tại một số quốc gia, hãy khai báo/nộp thông báo mã nguồn mở tiêu chuẩn (BIS ECCN 5D992 / French declaration nếu phân phối tại Pháp) theo hướng dẫn của Apple App Store Connect.

### Android (tuỳ chọn — nếu bỏ trống sẽ đóng gói APK unsigned để tự ký hoặc build qua F-Droid)
- `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
- Công thức tái lập F-Droid: `Apps/android/fdroid/io.github.luongbinhf.vitek.yml`.

### Windows (tuỳ chọn — nếu bỏ trống DLL/EXE chưa ký Authenticode)
- `WINDOWS_SIGNING_CERT_BASE64`, `WINDOWS_SIGNING_CERT_PASSWORD` (dùng `signtool.exe` SHA-256 timestamp `http://timestamp.digicert.com`).

### Linux (`fcitx5-vitek` & `ibus-vitek`)
- Không cần secret; CI đóng gói cả hai tarball `viTek-<version>-linux-x86_64-fcitx5.tar.gz` và `viTek-<version>-linux-x86_64-ibus.tar.gz` kèm `SHA256SUMS.txt`.

## 3. Cắt tag & Phát hành

```bash
VERSION="$(scripts/version.sh show)"
git tag "$VERSION"
git push origin "$VERSION"
```

Workflow `.github/workflows/release.yml` sẽ tự động:
1. Build, ký số, notarize, staple và kiểm định macOS DMG + cập nhật `Casks/vitek.rb`.
2. Build & đóng gói Linux `fcitx5-vitek` + `ibus-vitek` `.tar.gz`.
3. Build, kiểm thử `viTekSettings --check-headless`, tuỳ chọn ký Authenticode và đóng gói Windows `viTek-<version>-win-x64.zip`.
4. Cross-compile Rust & đóng gói Android 3-ABI APK (xác minh 0 quyền `INTERNET`).
5. Xuất bản GitHub Release bất biến kèm `SHA256SUMS.txt` và đồng bộ `Casks/vitek.rb` về `main`.
