#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REQUIRE_IBUS=0
if [[ "${1:-}" == "--require-ibus" ]]; then
  REQUIRE_IBUS=1
fi

cd "$ROOT"
python3 -I "$ROOT/scripts/generate_rust_data.py" --check
cargo build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core

LIB_DIR="$ROOT/CoreRust/target/release"
INC_DIR="$ROOT/Sources/CVitekCoreHeaders/include"
ADAPTER_DIR="$ROOT/Apps/linux/ibus-vitek"

OUT_BIN="$(mktemp "${TMPDIR:-/tmp}/vitek-ibus-adapter-test.XXXXXX")"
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
  "$ADAPTER_DIR/src/vitek_ibus_adapter.cpp" \
  "$ADAPTER_DIR/tests/ibus_adapter_test.cpp" \
  -L "$LIB_DIR" -lvitek_core \
  -Wl,-rpath,"$LIB_DIR" \
  -o "$OUT_BIN"

"$OUT_BIN"

if command -v cmake >/dev/null 2>&1 && command -v pkg-config >/dev/null 2>&1 && pkg-config --exists ibus-1.0; then
  BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/vitek-ibus-cmake.XXXXXX")"
  cmake -S "$ADAPTER_DIR" -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DVITEK_BUILD_IBUS_ENGINE=ON \
    -DVITEK_CORE_LIB_DIR="$LIB_DIR"
  cmake --build "$BUILD_DIR" --parallel
  ctest --test-dir "$BUILD_DIR" --output-on-failure
  test -f "$BUILD_DIR/ibus-engine-vitek"
  test -f "$BUILD_DIR/vitek.xml"
  "$BUILD_DIR/ibus-engine-vitek" --version
  "$BUILD_DIR/ibus-engine-vitek" --xml | grep -q "io.github.luongbinhf.viTek"
  echo "PASS ibus-vitek full engine build (ibus-engine-vitek + vitek.xml)"
elif [[ "$REQUIRE_IBUS" -eq 1 ]]; then
  echo "ERROR: cmake + ibus-1.0 development files are required for --require-ibus" >&2
  exit 1
else
  echo "INFO: ibus-1.0/CMake not installed locally; skipped ibus-engine-vitek link check (verified in Linux CI)"
fi
