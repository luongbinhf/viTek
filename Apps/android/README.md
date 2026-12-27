# `viTek Keyboard for Android`

Bàn phím tiếng Việt **100% offline** (không xin quyền `INTERNET`, không GMS/Firebase) sử dụng lõi Rust **`CoreRust/vitek-core`** (~800 KB) qua C11 JNI (`libvitek_jni.so`), hỗ trợ **16 KB memory page** (Android 15+/16+).

## Cấu trúc
- `core-jni/`: cầu nối C11 JNI (`vitek_jni.c`, `-Wall -Wextra -Werror`, `-Wl,-z,max-page-size=16384`) + `CMakeLists.txt` + test JVM (`VitekJniSmokeTest.java`).
- `app/`: ứng dụng Kotlin + Jetpack Compose M3 (2 tab: *Bàn phím* & *Cài đặt*), `KeyPlaneView` (Canvas 120Hz + Split Layout cho Foldable/Tablet), `TouchInputRouter` đa chạm, `InputConnectionAdapter` (bảo vệ mật khẩu & ẩn danh), và `VitekInputMethodService` (hỗ trợ cả bàn phím cứng Bluetooth/DeX).
- `fdroid/`: công thức build tái lập cho **F-Droid**.

## Kiểm thử nhanh cầu nối JNI trên máy tính (không cần Emulator)
```bash
scripts/verify_android_jni.sh
```

## Build APK Android
```bash
chmod +x Apps/android/scripts/build_rust_android.sh
Apps/android/scripts/build_rust_android.sh
cd Apps/android && gradle assembleRelease
```
