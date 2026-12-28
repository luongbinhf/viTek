#!/usr/bin/env bash
# Single source of truth for the version is ./VERSION (YYYYMMDD.X.YYY, docs/ARCHITECTURE.md §8).
# Synchronizes macOS/iOS xcconfig, Homebrew Cask, CVitekCore ABI literal, Arch PKGBUILD,
# Nix default.nix, Winget, Scoop, and Android F-Droid metadata.
#
#   scripts/version.sh show
#   scripts/version.sh check
#   scripts/version.sh bump build|release|date
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version_file="$root/VERSION"
macos_xcconfig="$root/Apps/macOS/Config/Version.xcconfig"
ios_xcconfig="$root/Apps/iOS/Config/Version.xcconfig"
cask_file="$root/Casks/vitek.rb"
c_abi_swift="$root/Sources/CVitekCore/VitekCoreABI.swift"
arch_pkgbuild="$root/Apps/linux/packaging/arch/PKGBUILD"
nix_default="$root/Apps/linux/packaging/nix/default.nix"
winget_yaml="$root/Apps/windows/packaging/winget/luongbinhf.viTek.yaml"
scoop_json="$root/Apps/windows/packaging/scoop/vitek.json"
fdroid_yml="$root/Apps/android/fdroid/io.github.luongbinhf.vitek.yml"
pattern='^[0-9]{8}\.[0-9]+\.[0-9]{3}$'

die() { echo "version.sh: $*" >&2; exit 1; }

read_version() {
  [[ -f "$version_file" ]] || die "missing $version_file"
  tr -d '[:space:]' < "$version_file"
}

ios_version_for() {
  local ymd minor build
  IFS=. read -r ymd minor build <<< "$1"
  printf '%d.%d.%d' "$((10#$ymd))" "$((10#$minor))" "$((10#$build))"
}

replace_in_file() {
  local file="$1"
  local script="$2"
  [[ -f "$file" ]] || return 0
  python3 - "$file" "$script" <<'PY'
import re, sys
path, expr = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()
new_text = eval(expr, {"re": re, "text": text})
if new_text != text:
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(new_text)
PY
}

write_version() {
  local v="$1"
  [[ "$v" =~ $pattern ]] || die "refusing to write malformed version '$v'"
  local ios_v; ios_v="$(ios_version_for "$v")"
  mkdir -p "$(dirname "$macos_xcconfig")" "$(dirname "$ios_xcconfig")"
  printf '%s\n' "$v" > "$version_file"
  printf 'MARKETING_VERSION = %s\nCURRENT_PROJECT_VERSION = %s\n' "$v" "$v" > "$macos_xcconfig"
  printf 'MARKETING_VERSION = %s\nCURRENT_PROJECT_VERSION = %s\n' "$ios_v" "$ios_v" > "$ios_xcconfig"
  if [[ -f "$cask_file" ]]; then
    replace_in_file "$cask_file" "re.sub(r'^([ \t]*version[ \t]+\")[^\"]+(\")', r'\g<1>${v}\g<2>', text, count=1, flags=re.M)"
  fi
  if [[ -f "$c_abi_swift" ]]; then
    replace_in_file "$c_abi_swift" "re.sub(r'(private let coreVersionLiteral: StaticString = \")[^\"]+(\")', r'\g<1>${v}\g<2>', text, count=1)"
  fi
  if [[ -f "$arch_pkgbuild" ]]; then
    replace_in_file "$arch_pkgbuild" "re.sub(r'^(pkgver=)[^\n]+', r'\g<1>${v}', text, count=1, flags=re.M)"
  fi
  if [[ -f "$nix_default" ]]; then
    replace_in_file "$nix_default" "re.sub(r'^(  version = \")[^\"]+(\";)', r'\g<1>${v}\g<2>', text, count=1, flags=re.M)"
  fi
  if [[ -f "$winget_yaml" ]]; then
    replace_in_file "$winget_yaml" "re.sub(r'20\d{6}\.\d+\.\d{3}', '${v}', text)"
  fi
  if [[ -f "$scoop_json" ]]; then
    replace_in_file "$scoop_json" "re.sub(r'20\d{6}\.\d+\.\d{3}', '${v}', text)"
  fi
  if [[ -f "$fdroid_yml" ]]; then
    replace_in_file "$fdroid_yml" "re.sub(r'(versionName: )[^\n]+', r'\g<1>${ios_v}', re.sub(r'(commit: )[^\n]+', r'\g<1>${v}', text))"
  fi
}

cmd_check() {
  local v; v="$(read_version)"
  [[ "$v" =~ $pattern ]] || die "VERSION '$v' is not YYYYMMDD.X.YYY"
  [[ -f "$macos_xcconfig" ]] || die "missing $macos_xcconfig"
  [[ -f "$ios_xcconfig" ]] || die "missing $ios_xcconfig"
  [[ -f "$cask_file" ]] || die "missing $cask_file"
  local expected_mac expected_ios ios_v actual_mac actual_ios
  ios_v="$(ios_version_for "$v")"
  expected_mac="$(printf 'MARKETING_VERSION = %s\nCURRENT_PROJECT_VERSION = %s\n' "$v" "$v")"
  expected_ios="$(printf 'MARKETING_VERSION = %s\nCURRENT_PROJECT_VERSION = %s\n' "$ios_v" "$ios_v")"
  actual_mac="$(tr -d '\r' < "$macos_xcconfig")"
  actual_ios="$(tr -d '\r' < "$ios_xcconfig")"
  [[ "$actual_mac" == "$expected_mac" ]] || die "$macos_xcconfig does not match VERSION $v"
  [[ "$actual_ios" == "$expected_ios" ]] || die "$ios_xcconfig does not match iOS version $ios_v"
  grep -Fq "version \"$v\"" "$cask_file" || die "$cask_file does not match VERSION $v"
  if [[ -f "$c_abi_swift" ]]; then
    grep -Fq "coreVersionLiteral: StaticString = \"$v\"" "$c_abi_swift" || die "$c_abi_swift does not match VERSION $v"
  fi
  if [[ -f "$arch_pkgbuild" ]]; then
    grep -Fq "pkgver=$v" "$arch_pkgbuild" || die "$arch_pkgbuild does not match VERSION $v"
  fi
  if [[ -f "$nix_default" ]]; then
    grep -Fq "version = \"$v\";" "$nix_default" || die "$nix_default does not match VERSION $v"
  fi
  if [[ -f "$winget_yaml" ]]; then
    grep -Fq "PackageVersion: $v" "$winget_yaml" || die "$winget_yaml does not match VERSION $v"
  fi
  if [[ -f "$scoop_json" ]]; then
    grep -Fq "\"version\": \"$v\"" "$scoop_json" || die "$scoop_json does not match VERSION $v"
  fi
  if [[ -f "$fdroid_yml" ]]; then
    grep -Fq "versionName: $ios_v" "$fdroid_yml" || die "$fdroid_yml versionName does not match $ios_v"
    grep -Fq "commit: $v" "$fdroid_yml" || die "$fdroid_yml commit does not match $v"
  fi
  echo "$v"
}

cmd_bump() {
  local kind="${1:-}"
  local v; v="$(cmd_check)"
  local ymd minor build today
  IFS=. read -r ymd minor build <<< "$v"
  today="$(date +%Y%m%d)"
  case "$kind" in
    build)
      if (( 10#$today > 10#$ymd )); then
        ymd="$today"
        build=1
      else
        build=$((10#$build + 1))
        (( build <= 999 )) || die "build counter overflow; bump release instead"
      fi
      ;;
    release)
      if (( 10#$today > 10#$ymd )); then
        ymd="$today"
      fi
      minor=$((10#$minor + 1))
      build=1
      ;;
    date)
      (( 10#$today > 10#$ymd )) || die "VERSION date is already $ymd"
      ymd="$today"
      build=1
      ;;
    *) die "usage: bump build|release|date" ;;
  esac
  local next; next="$(printf '%08d.%d.%03d' "$((10#$ymd))" "$((10#$minor))" "$((10#$build))")"
  write_version "$next"
  echo "$v -> $next"
}

case "${1:-}" in
  show)  read_version; echo ;;
  check) cmd_check ;;
  bump)  cmd_bump "${2:-}" ;;
  *)     die "usage: version.sh show|check|bump build|release|date" ;;
esac
