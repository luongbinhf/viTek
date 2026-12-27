#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

python3 -I "$ROOT/scripts/generate_rust_data.py" --check
cargo build --release --manifest-path "$ROOT/CoreRust/Cargo.toml" -p vitek-core

LIB_DIR="$ROOT/CoreRust/target/release"
OUT_BIN="$(mktemp "${TMPDIR:-/tmp}/vitek-rust-c-abi-smoke.XXXXXX")"
trap 'rm -f "$OUT_BIN"' EXIT

cc -std=c11 -Wall -Wextra -Werror \
  -I "$ROOT/Sources/CVitekCoreHeaders/include" \
  "$ROOT/Tests/CVitekCoreSmoke/c_smoke.c" \
  -L "$LIB_DIR" -lvitek_core \
  -Wl,-rpath,"$LIB_DIR" \
  -o "$OUT_BIN"

"$OUT_BIN"

for lib in "$LIB_DIR"/libvitek_core.dylib "$LIB_DIR"/libvitek_core.so; do
  if [[ -f "$lib" ]]; then
    ls -lh "$lib"
  fi
done
