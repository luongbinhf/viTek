/// Local calendar components injected by the host for dynamic shortcut placeholders
/// (`{{date}}`, `{{time}}`, `{{datetime}}`, `{{iso_date}}`, `{{weekday}}`).
public struct MacroTimestamp: Sendable, Equatable {
    public var year: Int
    public var month: Int
    public var day: Int
    public var hour: Int
    public var minute: Int
    /// Gregorian weekday (`1` = Chủ Nhật, `2` = Thứ Hai, …, `7` = Thứ Bảy). Optional for backwards compatibility.
    public var weekday: Int?

    public init(year: Int, month: Int, day: Int, hour: Int, minute: Int, weekday: Int? = nil) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.weekday = weekday
    }

    public var formattedDate: String {
        "\(Self.pad2(day))/\(Self.pad2(month))/\(Self.pad4(year))"
    }

    public var formattedISODate: String {
        "\(Self.pad4(year))-\(Self.pad2(month))-\(Self.pad2(day))"
    }

    public var formattedTime: String {
        "\(Self.pad2(hour)):\(Self.pad2(minute))"
    }

    public var formattedDateTime: String {
        "\(formattedTime) \(formattedDate)"
    }

    public var formattedWeekday: String {
        switch weekday {
        case 1: "Chủ Nhật"
        case 2: "Thứ Hai"
        case 3: "Thứ Ba"
        case 4: "Thứ Tư"
        case 5: "Thứ Năm"
        case 6: "Thứ Sáu"
        case 7: "Thứ Bảy"
        default: ""
        }
    }

    private static func pad2(_ value: Int) -> String {
        let clamped = max(0, value)
        return clamped < 10 ? "0\(clamped)" : "\(clamped)"
    }

    private static func pad4(_ value: Int) -> String {
        let clamped = max(0, value)
        if clamped < 10 { return "000\(clamped)" }
        if clamped < 100 { return "00\(clamped)" }
        if clamped < 1000 { return "0\(clamped)" }
        return "\(clamped)"
    }
}

/// Text shortcuts expanded when a word ends: `ko` → `không`. Matching ignores case and the
/// expansion follows the case the user typed (`Ko` → `Không`, `KO` → `KHÔNG`), with optional
/// dynamic placeholders (`{{date}}`, `{{time}}`, `{{datetime}}`, `{{iso_date}}`, `{{weekday}}`,
/// `{{clipboard}}`, `{{uuid}}`, and `{{cursor}}`).
public struct Shortcuts: Sendable, Equatable {
    public static let cursorMarker = "{{cursor}}"

    private var table: [String: String]
    private var sortedKeys: [String]
    private var prefixes: Set<String>
    private var topKeysByPrefix: [String: [String]]
    public let usesClipboardMacro: Bool
    private var timestampProvider: (@Sendable () -> MacroTimestamp)?
    private var clipboardProvider: (@Sendable () -> String)?
    private var uuidProvider: (@Sendable () -> String)?

    private static let topPrefixLengthMax = 8
    private static let topPrefixBucketCap = 6

    public init(
        _ entries: [String: String] = [:],
        timestampProvider: (@Sendable () -> MacroTimestamp)? = nil,
        clipboardProvider: (@Sendable () -> String)? = nil,
        uuidProvider: (@Sendable () -> String)? = nil
    ) {
        var normalized: [String: String] = [:]
        var allPrefixes: Set<String> = []
        var hasClipboard = false
        for (abbreviation, expansion) in entries {
            let lower = abbreviation.lowercased()
            guard !lower.isEmpty else { continue }
            normalized[lower] = expansion
            if !hasClipboard, expansion.contains("{{clipboard}}") {
                hasClipboard = true
            }
            var current = ""
            for ch in lower {
                current.append(ch)
                allPrefixes.insert(current)
            }
        }
        let sortedByLex = normalized.keys.sorted()
        let sortedByPriority = normalized.keys.sorted {
            if $0.count != $1.count { return $0.count < $1.count }
            return $0 < $1
        }
        var prefixBuckets: [String: [String]] = [:]
        for key in sortedByPriority {
            guard let rawExpansion = normalized[key],
                  !rawExpansion.contains("{{uuid}}"),
                  !rawExpansion.contains("\n"),
                  !rawExpansion.contains("\r") else { continue }
            var prefix = ""
            var len = 0
            for ch in key {
                prefix.append(ch)
                len += 1
                if len < 2 { continue }
                if len > Self.topPrefixLengthMax { break }
                if prefixBuckets[prefix, default: []].count < Self.topPrefixBucketCap {
                    prefixBuckets[prefix, default: []].append(key)
                }
            }
        }
        self.table = normalized
        self.sortedKeys = sortedByLex
        self.prefixes = allPrefixes
        self.topKeysByPrefix = prefixBuckets
        self.usesClipboardMacro = hasClipboard
        self.timestampProvider = timestampProvider
        self.clipboardProvider = clipboardProvider
        self.uuidProvider = uuidProvider
    }

    /// Returns a shallow copy sharing all prebuilt prefix/lookup indices with a new `clipboardProvider`.
    public func withClipboardProvider(_ provider: (@Sendable () -> String)?) -> Shortcuts {
        var copy = self
        copy.clipboardProvider = provider
        return copy
    }

    public static func == (lhs: Shortcuts, rhs: Shortcuts) -> Bool {
        lhs.table == rhs.table
            && (lhs.timestampProvider == nil) == (rhs.timestampProvider == nil)
            && (lhs.clipboardProvider == nil) == (rhs.clipboardProvider == nil)
            && (lhs.uuidProvider == nil) == (rhs.uuidProvider == nil)
    }

    public var isEmpty: Bool { table.isEmpty }

    /// Abbreviations that differ only in case count once.
    public var count: Int { table.count }

    /// True when `prefix` (case-insensitive) is a prefix of at least one registered shortcut abbreviation.
    public func hasPrefix(_ prefix: String) -> Bool {
        guard !prefix.isEmpty, !prefixes.isEmpty else { return false }
        return prefixes.contains(prefix.lowercased())
    }

    public func expansion(of word: String) -> String? {
        guard !word.isEmpty, let rawExpansion = table[word.lowercased()] else { return nil }
        return applyCase(resolveMacros(in: rawExpansion, allowRandomUUID: true), matching: word)
    }

    /// Returns candidate shortcut expansions whose abbreviation matches `prefix` or `rawPrefix` (at least 2 chars).
    public func candidateExpansions(forPrefix prefix: String, rawPrefix: String? = nil, limit: Int = 2) -> [String] {
        guard limit > 0, !table.isEmpty else { return [] }
        var queries: [String] = []
        if prefix.count >= 2 { queries.append(prefix) }
        if let rawPrefix, rawPrefix.count >= 2, rawPrefix != prefix { queries.append(rawPrefix) }
        guard !queries.isEmpty else { return [] }

        var results: [String] = []
        var seen = Set<String>()
        for query in queries {
            let qLower = query.lowercased()
            guard prefixes.contains(qLower) else { continue }

            func considerKey(_ key: String) -> Bool {
                guard let rawExpansion = table[key],
                      !rawExpansion.contains("{{uuid}}") else { return false }
                let rawFormatted = applyCase(resolveMacros(in: rawExpansion, allowRandomUUID: false), matching: prefix)
                let formatted = Self.extractCursorOffset(from: rawFormatted).text
                guard formatted.count <= 60,
                      !formatted.contains("\n"), !formatted.contains("\r"),
                      formatted != prefix else { return false }
                if seen.insert(formatted.lowercased()).inserted {
                    results.append(formatted)
                    if results.count == limit { return true }
                }
                return false
            }

            // O(1) precomputed bucket for prefixes of length 2...8.
            // Keys are stored in strict `(length, lexicographical)` order so exact matches lead.
            if qLower.count <= Self.topPrefixLengthMax, let bucket = topKeysByPrefix[qLower] {
                for key in bucket {
                    if considerKey(key) { return results }
                }
                if bucket.count < Self.topPrefixBucketCap {
                    continue
                }
            }

            // Fallback binary search when `qLower.count > 8` or the precomputed bucket was saturated and filtered down.
            let startIdx = lowerBound(for: qLower)
            var topKeys: [String] = []
            topKeys.reserveCapacity(limit + 2)

            if table[qLower] != nil {
                topKeys.append(qLower)
            }
            var idx = startIdx
            while idx < sortedKeys.count {
                let key = sortedKeys[idx]
                if !key.hasPrefix(qLower) { break }
                idx += 1
                if key == qLower { continue }
                if topKeys.count < limit + 4 {
                    topKeys.append(key)
                    topKeys.sort {
                        if ($0 == qLower) != ($1 == qLower) { return $0 == qLower }
                        if $0.count != $1.count { return $0.count < $1.count }
                        return $0 < $1
                    }
                } else if let worst = topKeys.last,
                          (key.count < worst.count || (key.count == worst.count && key < worst)) {
                    topKeys[topKeys.count - 1] = key
                    topKeys.sort {
                        if ($0 == qLower) != ($1 == qLower) { return $0 == qLower }
                        if $0.count != $1.count { return $0.count < $1.count }
                        return $0 < $1
                    }
                }
            }
            for key in topKeys {
                if considerKey(key) { return results }
            }
        }
        return results
    }

    private func lowerBound(for target: String) -> Int {
        var lo = 0
        var hi = sortedKeys.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if sortedKeys[mid] < target {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return lo
    }

    private func applyCase(_ resolved: String, matching word: String) -> String {
        if word == word.lowercased() { return resolved }
        if word.count > 1, word == word.uppercased() { return resolved.uppercased() }
        if let first = word.first, first.isUppercase {
            return resolved.prefix(1).uppercased() + resolved.dropFirst()
        }
        return resolved
    }

    /// Extracts an optional `{{cursor}}` placeholder from an expanded shortcut, returning the
    /// cleaned text to insert and how many UTF-16 code units the host should move the caret left.
    public static func extractCursorOffset(from text: String) -> (text: String, utf16Backtrack: Int) {
        let placed = extractCursorPlacement(from: text)
        return (placed.text, placed.utf16Backtrack)
    }

    /// Extracts `{{cursor}}`, returning cleaned text and exact backtrack distance in both UTF-16
    /// code units (macOS IMK/AppKit) and Swift `Character`s (iOS `adjustTextPosition`).
    public static func extractCursorPlacement(from text: String) -> (text: String, utf16Backtrack: Int, characterBacktrack: Int) {
        guard let range = text.firstRange(of: cursorMarker) else {
            return (text, 0, 0)
        }
        let prefix = text[..<range.lowerBound]
        let suffix = String(text[range.upperBound...]).replacing(cursorMarker, with: "")
        return (String(prefix) + suffix, suffix.utf16.count, suffix.count)
    }

    private func resolveMacros(in text: String, allowRandomUUID: Bool) -> String {
        guard text.utf8.count >= 8, text.contains("{{") else { return text }
        var result = text
        if let ts = timestampProvider?() {
            result = result.replacing("{{datetime}}", with: ts.formattedDateTime)
            result = result.replacing("{{iso_date}}", with: ts.formattedISODate)
            result = result.replacing("{{date}}", with: ts.formattedDate)
            result = result.replacing("{{time}}", with: ts.formattedTime)
            if !ts.formattedWeekday.isEmpty {
                result = result.replacing("{{weekday}}", with: ts.formattedWeekday)
            }
        }
        if result.contains("{{clipboard}}"), let clip = clipboardProvider?() {
            var trimmed = clip
            while trimmed.hasSuffix("\n") || trimmed.hasSuffix("\r") { trimmed.removeLast() }
            if trimmed.count > 1024 { trimmed = String(trimmed.prefix(1024)) }
            result = result.replacing("{{clipboard}}", with: trimmed)
        }
        if allowRandomUUID, result.contains("{{uuid}}"), let uuid = uuidProvider?() {
            result = result.replacing("{{uuid}}", with: uuid)
        }
        return result
    }
}

/// Curated, ready-to-import pure-Swift shortcut packs for common Vietnamese workflows.
public struct ShortcutPack: Sendable, Equatable {
    public let id: String
    public let title: String
    public let summary: String
    public let entries: [ShortcutEntry]

    public static let builtinPacks: [ShortcutPack] = [
        ShortcutPack(
            id: "teencode",
            title: "Chuẩn hoá chat & teencode",
            summary: "Tự bung các từ viết tắt phổ biến sang tiếng Việt chuẩn.",
            entries: [
                ShortcutEntry(abbreviation: "ko", expansion: "không"),
                ShortcutEntry(abbreviation: "dc", expansion: "được"),
                ShortcutEntry(abbreviation: "đc", expansion: "được"),
                ShortcutEntry(abbreviation: "mng", expansion: "mọi người"),
                ShortcutEntry(abbreviation: "ntn", expansion: "như thế nào"),
                ShortcutEntry(abbreviation: "cx", expansion: "cũng"),
                ShortcutEntry(abbreviation: "tks", expansion: "cảm ơn"),
                ShortcutEntry(abbreviation: "hnay", expansion: "hôm nay"),
                ShortcutEntry(abbreviation: "hqua", expansion: "hôm qua"),
                ShortcutEntry(abbreviation: "tgian", expansion: "thời gian"),
            ]
        ),
        ShortcutPack(
            id: "office",
            title: "Văn phòng & Email",
            summary: "Lời chào, chữ ký, ngày giờ động cho email công sở.",
            entries: [
                ShortcutEntry(abbreviation: "ttco", expansion: "Trân trọng cảm ơn,"),
                ShortcutEntry(abbreviation: "kgu", expansion: "Kính gửi Anh/Chị,"),
                ShortcutEntry(abbreviation: "ngaydt", expansion: "{{date}}"),
                ShortcutEntry(abbreviation: "homnay", expansion: "{{weekday}}, ngày {{date}}"),
                ShortcutEntry(abbreviation: "gionay", expansion: "{{datetime}}"),
                ShortcutEntry(abbreviation: "chuc", expansion: "Chúc bạn một ngày làm việc hiệu quả!"),
            ]
        ),
        ShortcutPack(
            id: "developer",
            title: "Lập trình viên",
            summary: "Markdown link, ngày ISO, UUID và ghi chú kỹ thuật.",
            entries: [
                ShortcutEntry(abbreviation: "isod", expansion: "{{iso_date}}"),
                ShortcutEntry(abbreviation: "mdlink", expansion: "[{{cursor}}]({{clipboard}})"),
                ShortcutEntry(abbreviation: "guid", expansion: "{{uuid}}"),
                ShortcutEntry(abbreviation: "lgtm", expansion: "Looks good to me! ✅"),
            ]
        ),
    ]
}
