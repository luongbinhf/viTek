#!/usr/bin/env bash
# Compiles and runs the non-destructive macOS compatibility / unit QA executables in
# Tests/macOSCompatibility (which live outside Package.swift and carry @main entry points).
# Also typechecks AppleSiliconWritingBench; pass --bench to actually run its 24s Apple Intelligence run.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

build="$root/build/CompatibilityChecks.noindex"
lib="$build/lib"
mod="$build/modules"
bin="$build/bin"
mkdir -p "$lib" "$mod" "$bin"

echo "Building VitekEngine + VitekSession dylibs for QA harnesses…"
swiftc -O -swift-version 6 -package-name viTek \
  -emit-module -emit-library -module-name VitekEngine \
  Sources/VitekEngine/*.swift \
  -o "$lib/libVitekEngine.dylib" -emit-module-path "$mod/VitekEngine.swiftmodule"
swiftc -O -swift-version 6 -package-name viTek \
  -emit-module -emit-library -module-name VitekSession \
  -I "$mod" -L "$lib" -lVitekEngine \
  Sources/VitekSession/*.swift \
  -o "$lib/libVitekSession.dylib" -emit-module-path "$mod/VitekSession.swiftmodule"

session_flags=(-swift-version 6 -warnings-as-errors -I "$mod" -L "$lib" -lVitekEngine -lVitekSession -Xlinker -rpath -Xlinker "$lib")

echo "1/5 CommandPressCheck"
swiftc -swift-version 6 -warnings-as-errors \
  Apps/macOS/viTek/CommandModifierMonitor.swift \
  Tests/macOSCompatibility/CommandPressCheck.swift \
  -o "$bin/CommandPressCheck"
"$bin/CommandPressCheck"

echo "2/5 KeyMapCheck"
swiftc "${session_flags[@]}" \
  Apps/macOS/viTek/KeyMap.swift \
  Tests/macOSCompatibility/KeyMapCheck.swift \
  -o "$bin/KeyMapCheck"
"$bin/KeyMapCheck"

echo "3/5 DocumentReadbackCheck"
swiftc "${session_flags[@]}" \
  Apps/macOS/viTek/IMKDocumentClient.swift \
  Tests/macOSCompatibility/DocumentReadbackCheck.swift \
  -o "$bin/DocumentReadbackCheck"
"$bin/DocumentReadbackCheck"

echo "4/5 WritingPreparationCheck"
swiftc -swift-version 6 -warnings-as-errors \
  Apps/Shared/WritingPreparation.swift \
  Apps/Shared/WritingSuggestion.swift \
  Tests/macOSCompatibility/WritingPreparationCheck.swift \
  -o "$bin/WritingPreparationCheck"
"$bin/WritingPreparationCheck"

echo "5/5 AppleIntegrationCheck"
swiftc -swift-version 6 -warnings-as-errors \
  Apps/Shared/WritingLink.swift \
  Apps/Shared/WritingPreparation.swift \
  Apps/Shared/WritingSuggestion.swift \
  Apps/Shared/ContinueWritingIntent.swift \
  Tests/macOSCompatibility/AppleIntegrationCheck.swift \
  -o "$bin/AppleIntegrationCheck"
"$bin/AppleIntegrationCheck"

echo "Typechecking AppleSiliconWritingBench (run with --bench to execute generation benchmark)"
swiftc -swift-version 6 -warnings-as-errors -parse-as-library \
  Apps/Shared/WritingPreparation.swift \
  Apps/Shared/WritingSuggestion.swift \
  Tests/macOSCompatibility/AppleSiliconWritingBench.swift \
  -o "$bin/AppleSiliconWritingBench"
if [[ "${1:-}" == "--bench" ]]; then
  "$bin/AppleSiliconWritingBench"
fi

echo "All non-destructive macOS compatibility QA checks passed."
