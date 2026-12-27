/// Unified VI/EN language resolution precedence shared by macOS and iOS hosts:
/// 1. Secure input / Focus Filter (`preferEnglish`) → English
/// 2. Structured ASCII fields (URL, email, ASCII-capable) → English
/// 3. Excluded applications (`excludedBundleIDs`) → English (never overridden by `perAppModes`)
/// 4. Per-app / per-field manual override (when `rememberAppMode` or manual override is set)
/// 5. Global `vietnameseEnabled` fallback
public enum LanguageModeResolver {
    public static func effectiveVietnamese(
        globalEnabled: Bool,
        focusPreferEnglish: Bool = false,
        isSecureInput: Bool = false,
        isStructuredASCIIField: Bool = false,
        bundleID: String? = nil,
        excludedBundleIDs: Set<String> = [],
        rememberAppMode: Bool = false,
        perAppModes: [String: Bool] = [:],
        manualFieldOverride: Bool? = nil
    ) -> Bool {
        if isSecureInput || focusPreferEnglish || isStructuredASCIIField {
            return false
        }
        if let bundleID, excludedBundleIDs.contains(bundleID) {
            return false
        }
        if let manualFieldOverride {
            return manualFieldOverride
        }
        if rememberAppMode, let bundleID, let saved = perAppModes[bundleID] {
            return saved
        }
        return globalEnabled
    }
}
