#!/usr/bin/env bash
set -euo pipefail

# Cross-compiles CoreRust/vitek-core for Android ABIs and places libvitek_core.so into jniLibs/.
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT_ROOT="$ROOT/Apps/android/app/src/main/jniLibs"

# Enforce Android 15+/16+ 16 KB ELF page alignment.
export RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-Wl,-z,max-page-size=16384"

detect_ndk_root() {
  if [[ -n "${ANDROID_NDK_HOME:-}" && -d "$ANDROID_NDK_HOME" ]]; then
    echo "$ANDROID_NDK_HOME"
    return 0
  fi
  if [[ -n "${ANDROID_NDK_ROOT:-}" && -d "$ANDROID_NDK_ROOT" ]]; then
    echo "$ANDROID_NDK_ROOT"
    return 0
  fi
  local sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  if [[ -n "$sdk_root" && -d "$sdk_root/ndk" ]]; then
    local newest
    newest="$(find "$sdk_root/ndk" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)"
    if [[ -n "$newest" ]]; then
      echo "$newest"
      return 0
    fi
  fi
  return 1
}

detect_host_tag() {
  case "$(uname -s)" in
    Linux) echo "linux-x86_64" ;;
    Darwin) echo "darwin-x86_64" ;;
    *)
      echo "ERROR: unsupported host OS '$(uname -s)' for Android NDK prebuilt toolchain" >&2
      exit 1
      ;;
  esac
}

HAS_CARGO_NDK=0
if command -v cargo-ndk >/dev/null 2>&1; then
  HAS_CARGO_NDK=1
fi

NDK_BIN=""
if [[ "$HAS_CARGO_NDK" -eq 0 ]]; then
  if ! NDK_ROOT="$(detect_ndk_root)"; then
    echo "ERROR: cargo-ndk is not installed and no Android NDK was found (set ANDROID_NDK_HOME or ANDROID_HOME)." >&2
    exit 1
  fi
  HOST_TAG="$(detect_host_tag)"
  NDK_BIN="$NDK_ROOT/toolchains/llvm/prebuilt/$HOST_TAG/bin"
  if [[ ! -d "$NDK_BIN" ]]; then
    echo "ERROR: Android NDK LLVM toolchain directory not found: $NDK_BIN" >&2
    exit 1
  fi
fi

TARGETS=(
  "aarch64-linux-android:arm64-v8a:aarch64-linux-android26-clang:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"
  "armv7-linux-androideabi:armeabi-v7a:armv7a-linux-androideabi26-clang:CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER"
  "x86_64-linux-android:x86_64:x86_64-linux-android26-clang:CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER"
)

for entry in "${TARGETS[@]}"; do
  IFS=: read -r triple abi clang_bin linker_var <<< "$entry"
  rustup target add "$triple"
  if [[ "$HAS_CARGO_NDK" -eq 1 ]]; then
    cargo ndk -t "$abi" --platform 26 \
      build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core
  else
    linker_path="$NDK_BIN/$clang_bin"
    if [[ ! -x "$linker_path" ]]; then
      echo "ERROR: NDK clang linker not found or not executable: $linker_path" >&2
      exit 1
    fi
    env "$linker_var=$linker_path" \
      cargo build --release --target "$triple" --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core
  fi
  mkdir -p "$OUT_ROOT/$abi"
  cp "$ROOT/CoreRust/target/$triple/release/libvitek_core.so" "$OUT_ROOT/$abi/libvitek_core.so"
  echo "Copied $abi/libvitek_core.so"
done
