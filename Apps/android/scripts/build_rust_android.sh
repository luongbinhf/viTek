#!/usr/bin/env bash
set -euo pipefail

# Cross-compiles CoreRust/vitek-core for Android ABIs and places libvitek_core.so into jniLibs/.
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT_ROOT="$ROOT/Apps/android/app/src/main/jniLibs"

TARGETS=(
  "aarch64-linux-android:arm64-v8a"
  "armv7-linux-androideabi:armeabi-v7a"
  "x86_64-linux-android:x86_64"
)

for entry in "${TARGETS[@]}"; do
  triple="${entry%%:*}"
  abi="${entry##*:}"
  rustup target add "$triple"
  if command -v cargo-ndk >/dev/null 2>&1; then
    cargo ndk -t "$abi" --platform 26 \
      build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core
  else
    cargo build --release --target "$triple" --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core
  fi
  mkdir -p "$OUT_ROOT/$abi"
  cp "$ROOT/CoreRust/target/$triple/release/libvitek_core.so" "$OUT_ROOT/$abi/libvitek_core.so"
  echo "Copied $abi/libvitek_core.so"
done
