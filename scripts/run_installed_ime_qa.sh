#!/usr/bin/env bash
# Opt-in integration QA against the user's INSTALLED input method.
# WARNING: Intentionally terminates/restarts viTek and writes reversible fault-injection defaults
# (DEBUG builds only) in the real input-method preferences domain. Never run in CI automatically.
set -euo pipefail

if [[ "${CONFIRM_RESTART_IME:-}" != "YES" ]]; then
  echo "Refusing to restart the installed IME without explicit consent." >&2
  echo "Run as: CONFIRM_RESTART_IME=YES scripts/run_installed_ime_qa.sh" >&2
  exit 2
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
out="$(mktemp -d)/InstalledConnectionCheck"
swiftc -swift-version 6 -D DEBUG \
  Apps/macOS/Installer/Installation.swift \
  Apps/Shared/Settings/InputMethodConnection.swift \
  Tests/InstallerSmoke/InstalledConnectionCheck.swift \
  -o "$out"
"$out"
