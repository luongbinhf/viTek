#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

python3 -I "$ROOT/scripts/generate_rust_data.py" --check
cargo build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core

LIB_DIR="$ROOT/CoreRust/target/release"
INC_DIR="$ROOT/Sources/CVitekCoreHeaders/include"
TSF_DIR="$ROOT/Apps/windows/vitek-tsf"

OUT_BIN="$(mktemp "${TMPDIR:-/tmp}/vitek-tsf-adapter-test.XXXXXX")"
trap 'rm -f "$OUT_BIN"' EXIT

c++ -std=c++20 -Wall -Wextra -Werror -O2 \
  -I "$INC_DIR" \
  -I "$TSF_DIR/src" \
  "$TSF_DIR/src/vitek_tsf_adapter.cpp" \
  "$TSF_DIR/src/tsf_settings_store.cpp" \
  "$TSF_DIR/tests/tsf_adapter_test.cpp" \
  -L "$LIB_DIR" -lvitek_core \
  -Wl,-rpath,"$LIB_DIR" \
  -o "$OUT_BIN"

"$OUT_BIN"
