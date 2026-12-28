#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build --product VitekCore
BIN_DIR="$(swift build --show-bin-path)"
OUT_BIN="$(mktemp "${TMPDIR:-/tmp}/vitek-c-abi-smoke.XXXXXX")"
trap 'rm -f "$OUT_BIN"' EXIT

CC_BIN="${CC:-}"
if [[ -z "$CC_BIN" ]]; then
  for candidate in cc clang gcc; do
    if command -v "$candidate" >/dev/null 2>&1; then
      CC_BIN="$candidate"
      break
    fi
  done
fi
if [[ -z "$CC_BIN" ]]; then
  echo "ERROR: no C compiler (cc, clang, gcc) found in PATH" >&2
  exit 1
fi

"$CC_BIN" -std=c11 -Wall -Wextra -Werror \
  -I "$ROOT/Sources/CVitekCoreHeaders/include" \
  "$ROOT/Tests/CVitekCoreSmoke/c_smoke.c" \
  -L "$BIN_DIR" -lVitekCore \
  -Wl,-rpath,"$BIN_DIR" \
  -o "$OUT_BIN"

"$OUT_BIN"
