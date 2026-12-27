#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build --product VitekCore
BIN_DIR="$(swift build --show-bin-path)"
OUT_BIN="$(mktemp "${TMPDIR:-/tmp}/vitek-c-abi-smoke.XXXXXX")"
trap 'rm -f "$OUT_BIN"' EXIT

cc -std=c11 -Wall -Wextra -Werror \
  -I "$ROOT/Sources/CVitekCoreHeaders/include" \
  "$ROOT/Tests/CVitekCoreSmoke/c_smoke.c" \
  -L "$BIN_DIR" -lVitekCore \
  -Wl,-rpath,"$BIN_DIR" \
  -o "$OUT_BIN"

"$OUT_BIN"
