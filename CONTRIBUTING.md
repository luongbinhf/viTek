# Đóng góp cho viTek

viTek là dự án **mã nguồn mở theo giấy phép [MIT](LICENSE)**. Mọi báo lỗi, cải tiến chính tả, tối ưu hiệu năng và Pull Request từ cộng đồng đều được chào đón. Vui lòng đọc [SOURCES.md](SOURCES.md) trước khi thêm dữ liệu hoặc thư viện mới để bảo đảm nguồn gốc sạch.

## Ranh giới module

- `VitekEngine` chỉ phụ thuộc thư viện chuẩn Swift.
- `VitekSession` chỉ phụ thuộc engine; quy tắc chỉnh văn bản và gợi ý có thể kiểm thử ngoài host.
- `CVitekCore` (`Sources/CVitekCore*`) chỉ xuất C11 ABI v1 thuần Swift không Foundation làm chuẩn tham chiếu.
- `CoreRust/vitek-core` chỉ dùng Rust `std` (0 crate bên thứ ba); bảng dữ liệu sinh qua `scripts/generate_rust_data.py` và phải khớp 100% `spec/test-vectors.json` (1.057 vector).
- Host native (`Apps/macOS`, `Apps/iOS`, `Apps/linux/fcitx5-vitek`, `Apps/windows/vitek-tsf`, `Apps/android`) chỉ chuyển sự kiện và áp lệnh của session; không dùng Backspace/`SendInput` giả.
- Duy trì cấu trúc thư mục hiện có; cập nhật XcodeGen khi đổi vị trí nguồn Apple. Không commit `.xcodeproj` sinh tự động hay thư mục build.

## Kiểm trước khi gửi thay đổi

```sh
# Kiểm tra chung & Apple
scripts/version.sh check
python3 -I scripts/generate_site_data.py --check
node --test scripts/test_site.mjs
swift test -Xswiftc -warnings-as-errors
swift run vitek-spec --check spec/test-vectors.json
swift run vitek-spec --verify spec/test-vectors.json
swift run -c release vitek-eval
swift run -c release vitek-bench
scripts/verify_c_abi.sh
scripts/run_macos_compatibility_checks.sh

# Kiểm tra đa nền tảng (Rust Core + Linux / Windows / Android)
python3 -I scripts/generate_rust_data.py --check
scripts/verify_rust_c_abi.sh
scripts/verify_linux_fcitx5.sh
scripts/verify_windows_tsf.sh
scripts/verify_android_jni.sh

# Build Xcode macOS
xcodegen generate --spec Apps/macOS/project.yml
xcodebuild -project Apps/macOS/viTek.xcodeproj -scheme viTekInstaller \
  -configuration Debug -derivedDataPath build/DerivedData.noindex \
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  GCC_TREAT_WARNINGS_AS_ERRORS=YES build
```

`scripts/version.sh bump build` đồng bộ luôn dòng `version` trong `Casks/vitek.rb`; phần `sha256` được cập nhật tự động từ `release.yml` khi build DMG phát hành thật (không tự sửa `sha256` thủ công).

Khi sửa đường gõ, chạy thêm `swift run -c release vitek-bench` (đo CPU thread time và tự `exit(1)` nếu p99 ≥ 50 µs; script đã tự chạy trong CI). Các bài QA không chạy trong CI thông thường: `scripts/build_input_qa.sh` (QA tiêm phím thật `SystemKeyboardQA`/`FocusRaceQA`/`DelayedSuggestionQA`/`StressKeyboardQA` trên ứng dụng mục tiêu thật — chạy tay theo [COMPATIBILITY.md](docs/COMPATIBILITY.md)) và `CONFIRM_RESTART_IME=YES scripts/run_installed_ime_qa.sh` (**cảnh báo**: cố ý khởi động lại bộ gõ đang cài trên máy, chỉ chạy khi tự nguyện kiểm thử bản cài local). Khi sửa host/gợi ý, kiểm trực tiếp theo [COMPATIBILITY.md](docs/COMPATIBILITY.md); ghi ứng dụng, phiên bản, phím gõ, kỳ vọng và kết quả. Không đánh dấu đạt nếu chỉ dán văn bản hoặc điền DOM.

Nếu sandbox chặn cache Swift, đặt `CLANG_MODULE_CACHE_PATH` và `SWIFTPM_MODULECACHE_OVERRIDE` vào thư mục tạm có quyền ghi. Các test Cocoa và build Xcode vẫn cần môi trường macOS phù hợp.

## iOS

```sh
xcodegen generate --spec Apps/iOS/project.yml
```

Mở `Apps/iOS/viTekMobile.xcodeproj`, chọn Simulator hoặc thiết bị. Với thiết bị thật, cấu hình nhóm ký ứng dụng. Xem [harness bàn phím iOS](Apps/iOS/KeyboardTests/README.md).

## Phiên bản và phát hành

`VERSION` là nguồn duy nhất. Dùng `scripts/version.sh bump build` khi chuẩn bị bản phát hành; không sửa riêng `Version.xcconfig`. Cài bản dev qua `CONFIGURATION=Release scripts/install_dev.sh`. Xem [INSTALL.md](docs/INSTALL.md) về DMG, ký và notarization.

## Báo lỗi

Dùng mẫu issue trong `.github/ISSUE_TEMPLATE`. Luôn ghi:

1. Phiên bản viTek, nền tảng (macOS / iOS / Linux / Windows / Android), ứng dụng và loại ô nhập.
2. Chuỗi phím chính xác, vị trí con trỏ/vùng chọn và thao tác đổi focus.
3. Kết quả mong đợi và thực tế, tần suất tái hiện.
4. Nguồn nhập đang chọn, gợi ý bật/tắt, quyền Trợ năng nếu lỗi vị trí thanh.

Dùng dữ liệu giả. Không đính kèm nội dung công việc riêng tư, mật khẩu, token hoặc toàn bộ log hệ thống.
