#!/usr/bin/env bash
# Pre-flight release readiness report for cutting an official multi-platform viTek tag.
# Checks version sync, git cleanliness, CHANGELOG entry, tag uniqueness, golden spec,
# generated data, and GitHub Actions signing secrets matrix.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

version="$(scripts/version.sh check)"
echo "== viTek Release Readiness Report: $version =="

status=0
ok()   { echo "  [OK]   $*"; }
warn() { echo "  [WARN] $*"; }
fail() { echo "  [FAIL] $*"; status=1; }

ok "VERSION synchronized across macOS, iOS, Cask, CVitekCore, Arch, Nix, Winget, Scoop & F-Droid ($version)"

if [[ -z "$(git status --porcelain)" ]]; then
  ok "Git working tree is clean"
else
  warn "Git working tree has uncommitted changes"
fi

if grep -q "$version" CHANGELOG.md; then
  ok "CHANGELOG.md includes section for $version"
else
  fail "CHANGELOG.md is missing entry for $version"
fi

if git rev-parse -q --verify "refs/tags/$version" >/dev/null 2>&1; then
  warn "Git tag '$version' already exists locally"
else
  ok "Git tag '$version' is unused locally"
fi

if python3 -I scripts/generate_rust_data.py --check >/dev/null 2>&1; then
  ok "Rust generated_data.rs matches Swift sources"
else
  fail "Rust generated_data.rs is out of date"
fi

if python3 -I scripts/generate_site_data.py --check >/dev/null 2>&1; then
  ok "Website JS engine data matches Swift sources"
else
  fail "Website JS engine data is out of date"
fi

if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  secrets="$(gh secret list --json name -q '.[].name' 2>/dev/null || true)"
  check_secret() {
    local name="$1" req="$2" desc="$3"
    if grep -Fxq "$name" <<< "$secrets"; then
      echo "  [OK]   secret $name ($req — $desc)"
    elif [[ "$req" == "REQUIRED" ]]; then
      echo "  [MISS] secret $name ($req — $desc)"
    else
      echo "  [OPT]  secret $name ($req — $desc)"
    fi
  }
  echo ""
  echo "-- GitHub Actions Signing Secrets --"
  check_secret "DEVELOPER_ID_APPLICATION" "REQUIRED" "macOS DMG codesign identity"
  check_secret "DEVELOPER_ID_CERT_BASE64" "REQUIRED" "macOS Developer ID .p12 (base64)"
  check_secret "DEVELOPER_ID_CERT_PASSWORD" "REQUIRED" "macOS Developer ID .p12 password"
  check_secret "DEVELOPMENT_TEAM" "REQUIRED" "Apple 10-char Team ID"
  check_secret "NOTARY_PROFILE" "REQUIRED" "notarytool profile name (e.g. vitek-notary)"
  check_secret "APPLE_TEAM_ID" "OPTIONAL" "iOS TestFlight / App Store Connect Team ID"
  check_secret "ASC_KEY_ID" "OPTIONAL" "App Store Connect API Key ID (macOS notary + iOS upload)"
  check_secret "ASC_ISSUER_ID" "OPTIONAL" "App Store Connect Issuer ID"
  check_secret "ASC_PRIVATE_KEY_BASE64" "OPTIONAL" "App Store Connect AuthKey .p8 (base64)"
  check_secret "ANDROID_KEYSTORE_BASE64" "OPTIONAL" "Android release keystore (base64)"
  check_secret "ANDROID_KEYSTORE_PASSWORD" "OPTIONAL" "Android keystore password"
  check_secret "ANDROID_KEY_ALIAS" "OPTIONAL" "Android key alias"
  check_secret "ANDROID_KEY_PASSWORD" "OPTIONAL" "Android key password"
  check_secret "WINDOWS_SIGNING_CERT_BASE64" "OPTIONAL" "Windows Authenticode .pfx (base64)"
  check_secret "WINDOWS_SIGNING_CERT_PASSWORD" "OPTIONAL" "Windows Authenticode .pfx password"
fi

echo ""
echo "Next steps when secrets are configured:"
echo "  git tag $version && git push origin $version"
exit "$status"
