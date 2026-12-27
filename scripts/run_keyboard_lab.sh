#!/usr/bin/env bash
# End-to-end iOS software keyboard verification runner (`KeyboardLab`).
# Creates an isolated iPhone Simulator by default so running on a developer machine never
# overwrites their global Simulator keyboard settings, and deletes it on exit (KEEP_SIMULATOR=1 keeps it).
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

created_sim=""
cleanup() {
  if [[ -n "$created_sim" && "${KEEP_SIMULATOR:-0}" != "1" ]]; then
    xcrun simctl shutdown "$created_sim" 2>/dev/null || true
    xcrun simctl delete "$created_sim" 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [[ -z "${SIMULATOR_ID:-}" ]]; then
  runtime="$(python3 -c 'import json,subprocess; rts=[r for r in json.loads(subprocess.check_output(["xcrun","simctl","list","runtimes","--json"],text=True))["runtimes"] if r.get("isAvailable") and r.get("platform")=="iOS"]; rts.sort(key=lambda r: r.get("version","0"), reverse=True); print(rts[0]["identifier"])')"
  sim_id=""
  while IFS= read -r dev_type; do
    [[ -z "$dev_type" ]] && continue
    if candidate="$(xcrun simctl create "viTek-KeyboardLab-$$" "$dev_type" "$runtime" 2>/dev/null)"; then
      sim_id="$candidate"
      break
    fi
  done < <(python3 -c 'import json,subprocess; ds=[d["identifier"] for d in json.loads(subprocess.check_output(["xcrun","simctl","list","devicetypes","--json"],text=True))["devicetypes"] if d.get("name","").startswith("iPhone")]; print(chr(10).join(ds))')
  [[ -n "$sim_id" ]] || { echo "Could not create an isolated iPhone Simulator for $runtime" >&2; exit 1; }
  created_sim="$sim_id"
  echo "Created isolated iPhone Simulator $sim_id ($runtime)"
else
  sim_id="$SIMULATOR_ID"
fi

echo "Booting Simulator $sim_id…"
xcrun simctl boot "$sim_id" 2>/dev/null || true
xcrun simctl bootstatus "$sim_id" -b

# Write keyboard preferences scoped INSIDE the target simulator (never Mac's global simulator defaults).
xcrun simctl spawn "$sim_id" defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || true

derived="${DERIVED_DATA_DIR:-$root/build/DerivedKeyboardLab.noindex}"
xcodegen generate --spec Apps/iOS/project.yml
xcodebuild -project Apps/iOS/viTekMobile.xcodeproj -scheme viTekMobile -configuration Debug \
  -destination "platform=iOS Simulator,id=$sim_id" \
  -derivedDataPath "$derived" \
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES build

app_path="$(find "$derived/Build/Products" -name "viTekMobile.app" -print -quit)"
[[ -d "$app_path" ]] || { echo "viTekMobile.app not found in $derived" >&2; exit 1; }

echo "Installing viTekMobile.app & enabling viTekKeyboard extension inside $sim_id…"
xcrun simctl install "$sim_id" "$app_path"
xcrun simctl spawn "$sim_id" defaults write -g AppleKeyboards -array \
  "io.github.luongbinhf.viTek.mobile.keyboard" \
  "en_US@sw=QWERTY;hw=Automatic"
xcrun simctl spawn "$sim_id" defaults write -g AppleKeyboardsExpanded -int 1
xcrun simctl spawn "$sim_id" defaults write com.apple.keyboard.preferences KeyboardLastUsed -string "io.github.luongbinhf.viTek.mobile.keyboard"
# Restart Simulator keyboard services so SpringBoard registers the newly written keyboard list.
xcrun simctl spawn "$sim_id" launchctl stop com.apple.SpringBoard 2>/dev/null || true
sleep 3

xcodegen generate --spec Apps/iOS/KeyboardTests/project.yml
uitest_derived="${UITEST_DERIVED_DATA_DIR:-$root/build/DerivedKeyboardLabUITests.noindex}"
set +e
xcodebuild -project Apps/iOS/KeyboardTests/KeyboardLab.xcodeproj -scheme KeyboardLab \
  -destination "platform=iOS Simulator,id=$sim_id" \
  -parallel-testing-enabled NO \
  -derivedDataPath "$uitest_derived" \
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES test 2>&1 \
  | tee "${KEYBOARD_LAB_LOG:-$root/build/keyboard-lab.log}"
test_status=${PIPESTATUS[0]}
set -e
if [[ $test_status -ne 0 ]]; then
  echo "KeyboardLab UI tests failed (exit $test_status). See log above." >&2
  exit "$test_status"
fi

echo "KeyboardLab software keyboard UI tests passed on Simulator $sim_id!"
