#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REQUIRE_FCITX5=0
if [[ "${1:-}" == "--require-fcitx5" ]]; then
  REQUIRE_FCITX5=1
fi

cd "$ROOT"
python3 -I "$ROOT/scripts/generate_rust_data.py" --check
cargo build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core

LIB_DIR="$ROOT/CoreRust/target/release"
INC_DIR="$ROOT/Sources/CVitekCoreHeaders/include"
ADAPTER_DIR="$ROOT/Apps/linux/fcitx5-vitek"

OUT_BIN="$(mktemp "${TMPDIR:-/tmp}/vitek-fcitx5-adapter-test.XXXXXX")"
BUILD_DIR=""
cleanup() {
  rm -f "$OUT_BIN"
  if [[ -n "$BUILD_DIR" && -d "$BUILD_DIR" ]]; then
    rm -rf "$BUILD_DIR"
  fi
}
trap cleanup EXIT

c++ -std=c++20 -Wall -Wextra -Werror -O2 \
  -I "$INC_DIR" \
  -I "$ADAPTER_DIR/src" \
  "$ADAPTER_DIR/src/vitek_fcitx5_adapter.cpp" \
  "$ADAPTER_DIR/tests/fcitx5_adapter_test.cpp" \
  -L "$LIB_DIR" -lvitek_core \
  -Wl,-rpath,"$LIB_DIR" \
  -o "$OUT_BIN"

"$OUT_BIN"

if command -v cmake >/dev/null 2>&1 && command -v pkg-config >/dev/null 2>&1 && pkg-config --exists Fcitx5Core; then
  BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vitek-fcitx5-cmake.XXXXXX")"
  cmake -S "$ADAPTER_DIR" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS="-Wall -Wextra -Werror" \
    -DVITEK_BUILD_FCITX5_ADDON=ON \
    -DVITEK_CORE_LIB_DIR="$LIB_DIR"
  cmake --build "$BUILD_DIR" --parallel
  ctest --test-dir "$BUILD_DIR" --output-on-failure
  test -f "$BUILD_DIR/vitek.so"
  test -f "$BUILD_DIR/vitek.conf"
  test -f "$BUILD_DIR/vitek-addon.conf"
  echo "PASS fcitx5-vitek full addon build (vitek.so + conf)"
elif [[ "$REQUIRE_FCITX5" -eq 1 ]]; then
  echo "ERROR: cmake + Fcitx5Core development files are required for --require-fcitx5" >&2
  exit 1
else
  echo "INFO: Fcitx5Core/CMake not installed locally; skipped vitek.so link check (verified in Linux CI)"
fi
