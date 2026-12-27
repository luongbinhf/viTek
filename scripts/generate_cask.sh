#!/usr/bin/env bash
# Generates a Homebrew Cask definition (Casks/vitek.rb) for a given viTek release version.
# Requires a 64-character hex SHA-256 checksum by default; pass `--adhoc` only for unsigned local builds.
set -euo pipefail

adhoc=0
args=()
for arg in "$@"; do
  if [[ "$arg" == "--adhoc" ]]; then
    adhoc=1
  else
    args+=("$arg")
  fi
done

if [[ ${#args[@]} -ne 2 ]]; then
  echo "usage: scripts/generate_cask.sh [--adhoc] <version> <64-hex-sha256>" >&2
  exit 2
fi

version="${args[0]}"
sha="${args[1]}"
if [[ ! "$sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "generate_cask.sh: refusing invalid SHA-256 '$sha' (expected 64 hex chars)" >&2
  exit 2
fi

cat <<EOF
cask "vitek" do
  version "$version"
  sha256 "$sha"

  url "https://github.com/luongbinhf/viTek/releases/download/#{version}/viTek-#{version}.dmg"
  name "viTek"
  desc "100% Swift 6 Native Vietnamese input method for macOS"
  homepage "https://github.com/luongbinhf/viTek"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "Cài viTek.app"
EOF

if [[ "$adhoc" -eq 1 ]]; then
cat <<'EOF'

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Cài viTek.app"],
                   must_succeed: false
  end
EOF
fi

cat <<'EOF'

  uninstall quit:   "io.github.luongbinhf.inputmethod.viTek",
            delete: "~/Library/Input Methods/viTek.app"

  zap trash: [
    "~/Library/Input Methods/viTek.app",
    "~/Library/Preferences/io.github.luongbinhf.inputmethod.viTek.plist",
    "~/Library/Logs/viTek",
  ]

  caveats <<~EOS
    Mở "Cài viTek" trong Applications một lần để đăng ký và kích hoạt nguồn nhập tiếng Việt viTek.
  EOS
end
EOF
