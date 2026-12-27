#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

JAVA_HOME_PATH="${JAVA_HOME:-}"
if [[ -z "$JAVA_HOME_PATH" ]] && command -v /usr/libexec/java_home >/dev/null 2>&1; then
  JAVA_HOME_PATH="$(/usr/libexec/java_home 2>/dev/null || true)"
fi
if [[ -z "$JAVA_HOME_PATH" ]]; then
  JAVAC_BIN="$(command -v javac || true)"
  if [[ -n "$JAVAC_BIN" ]]; then
    JAVA_HOME_PATH="$(cd "$(dirname "$JAVAC_BIN")/.." && pwd)"
  fi
fi
if [[ -z "$JAVA_HOME_PATH" || ! -f "$JAVA_HOME_PATH/include/jni.h" ]]; then
  echo "ERROR: JDK with jni.h not found. Set JAVA_HOME." >&2
  exit 1
fi

python3 -I "$ROOT/scripts/generate_rust_data.py" --check
cargo build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core

LIB_DIR="$ROOT/CoreRust/target/release"
INC_DIR="$ROOT/Sources/CVitekCoreHeaders/include"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vitek-android-jni.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

OS_NAME="$(uname -s)"
if [[ "$OS_NAME" == "Darwin" ]]; then
  JNI_MD_INC="$JAVA_HOME_PATH/include/darwin"
  JNI_OUT="$TMP_DIR/libvitek_jni.dylib"
  SHARED_FLAGS=(-dynamiclib)
else
  JNI_MD_INC="$JAVA_HOME_PATH/include/linux"
  JNI_OUT="$TMP_DIR/libvitek_jni.so"
  SHARED_FLAGS=(-shared -fPIC)
fi

cc -std=c11 -Wall -Wextra -Werror -O2 "${SHARED_FLAGS[@]}" \
  -I "$JAVA_HOME_PATH/include" \
  -I "$JNI_MD_INC" \
  -I "$INC_DIR" \
  "$ROOT/Apps/android/core-jni/vitek_jni.c" \
  -L "$LIB_DIR" -lvitek_core \
  -Wl,-rpath,"$LIB_DIR" \
  -o "$JNI_OUT"

"$JAVA_HOME_PATH/bin/javac" -d "$TMP_DIR" \
  "$ROOT/Apps/android/app/src/main/java/io/github/luongbinhf/vitek/core/VitekCoreBridge.java" \
  "$ROOT/Apps/android/core-jni/tests/VitekJniSmokeTest.java"

"$JAVA_HOME_PATH/bin/java" \
  --enable-native-access=ALL-UNNAMED \
  -Djava.library.path="$TMP_DIR:$LIB_DIR" \
  -cp "$TMP_DIR" \
  VitekJniSmokeTest
