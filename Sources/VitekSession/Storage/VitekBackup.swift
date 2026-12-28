import VitekEngine

public enum VitekBackupError: Error, Equatable, Sendable {
    case oversizedInput(Int)
    case malformedJSON(String)
    case unsupportedVersion(Int)
    case missingField(String)
}

/// Pure-Swift, zero-Foundation cross-platform `.vitekbackup` v1 sync bundle for settings,
/// shortcuts, custom English words, and pinned non-secret clipboard snippets.
///
/// Format guarantees:
/// - Deterministic key ordering for reproducible diffs across macOS, iOS, Windows, Linux & Android.
/// - Strict secret exclusion (`ClipboardHistory.looksLikeSecret`) on both `init`/`encode` and `decode`.
/// - Pinned-only clipboard export (bounded by `ClipboardHistory.maxPinned` and `maxCloudItemUTF8Bytes`).
public struct VitekBackupBundle: Sendable, Equatable {
    public static let currentFormatVersion = 1
    public static let maxBundleUTF8Bytes = 2 * 1_024 * 1_024
    public static let maxTombstones = 200

    public let formatVersion: Int
    public let exportedAt: Int
    public var settings: [String: String]
    public var shortcuts: [String: String]
    public var customEnglishWords: [String]
    public var pinnedClipboard: [ClipboardItem]
    public var deletedShortcuts: [String: Int]
    public var deletedCustomEnglishWords: [String: Int]
    public var deletedPinnedClipboard: [String: Int]

    public init(
        formatVersion: Int = Self.currentFormatVersion,
        exportedAt: Int = 0,
        settings: [String: String] = [:],
        shortcuts: [String: String] = [:],
        customEnglishWords: [String] = [],
        pinnedClipboard: [ClipboardItem] = [],
        deletedShortcuts: [String: Int] = [:],
        deletedCustomEnglishWords: [String: Int] = [:],
        deletedPinnedClipboard: [String: Int] = [:]
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = max(0, exportedAt)
        self.settings = settings
        self.shortcuts = shortcuts
        self.customEnglishWords = Self.normalizeWords(customEnglishWords)
        self.pinnedClipboard = Self.sanitizePinned(pinnedClipboard)
        self.deletedShortcuts = Self.sanitizeTombstones(deletedShortcuts, lowercased: false, filterSecrets: false)
        self.deletedCustomEnglishWords = Self.sanitizeTombstones(deletedCustomEnglishWords, lowercased: true, filterSecrets: false)
        self.deletedPinnedClipboard = Self.sanitizeTombstones(deletedPinnedClipboard, lowercased: false, filterSecrets: true)
    }

    public static func merge(local: VitekBackupBundle, incoming: VitekBackupBundle) -> VitekBackupBundle {
        let incomingWins = incoming.exportedAt >= local.exportedAt

        var mergedSettings = local.settings
        for (k, v) in incoming.settings {
            if incomingWins || mergedSettings[k] == nil {
                mergedSettings[k] = v
            }
        }

        // Union tombstones keeping newest deletion timestamp per key.
        var delShortcuts = unionTombstones(local.deletedShortcuts, incoming.deletedShortcuts)
        var mergedShortcuts: [String: String] = [:]
        for (k, v) in local.shortcuts {
            if local.exportedAt > (delShortcuts[k] ?? -1) {
                mergedShortcuts[k] = v
            }
        }
        for (k, v) in incoming.shortcuts {
            if incoming.exportedAt > (delShortcuts[k] ?? -1) {
                if incomingWins || mergedShortcuts[k] == nil {
                    mergedShortcuts[k] = v
                }
            }
        }
        for key in mergedShortcuts.keys {
            delShortcuts.removeValue(forKey: key)
        }

        var delWords = unionTombstones(local.deletedCustomEnglishWords, incoming.deletedCustomEnglishWords)
        var survivingWords = Set<String>()
        for word in local.customEnglishWords where local.exportedAt > (delWords[word] ?? -1) {
            survivingWords.insert(word)
        }
        for word in incoming.customEnglishWords where incoming.exportedAt > (delWords[word] ?? -1) {
            survivingWords.insert(word)
        }
        for word in survivingWords {
            delWords.removeValue(forKey: word)
        }
        let mergedWords = survivingWords.sorted()

        var delPinned = unionTombstones(local.deletedPinnedClipboard, incoming.deletedPinnedClipboard)
        var byText: [String: ClipboardItem] = [:]
        for item in sanitizePinned(local.pinnedClipboard) {
            let effTS = item.timestamp > 0 ? item.timestamp : local.exportedAt
            if effTS > (delPinned[item.text] ?? -1) {
                byText[item.text] = item
            }
        }
        for item in sanitizePinned(incoming.pinnedClipboard) {
            let effTS = item.timestamp > 0 ? item.timestamp : incoming.exportedAt
            guard effTS > (delPinned[item.text] ?? -1) else { continue }
            if let existing = byText[item.text] {
                if item.timestamp > existing.timestamp || (item.timestamp == existing.timestamp && incomingWins) {
                    byText[item.text] = item
                }
            } else {
                byText[item.text] = item
            }
        }
        for text in byText.keys {
            delPinned.removeValue(forKey: text)
        }
        let mergedPinned = Array(
            byText.values
                .sorted {
                    if $0.timestamp != $1.timestamp { return $0.timestamp > $1.timestamp }
                    return $0.text < $1.text
                }
                .prefix(ClipboardHistory.maxPinned)
        )

        return VitekBackupBundle(
            formatVersion: currentFormatVersion,
            exportedAt: max(local.exportedAt, incoming.exportedAt),
            settings: mergedSettings,
            shortcuts: mergedShortcuts,
            customEnglishWords: mergedWords,
            pinnedClipboard: mergedPinned,
            deletedShortcuts: delShortcuts,
            deletedCustomEnglishWords: delWords,
            deletedPinnedClipboard: delPinned
        )
    }

    public func encode() -> String {
        var out = "{\n"
        out.append("  \"formatVersion\": \(formatVersion),\n")
        out.append("  \"exportedAt\": \(exportedAt),\n")

        out.append("  \"settings\": ")
        appendStringMap(settings, to: &out)
        out.append(",\n")

        out.append("  \"shortcuts\": ")
        appendStringMap(shortcuts, to: &out)
        out.append(",\n")

        let words = Self.normalizeWords(customEnglishWords)
        out.append("  \"customEnglishWords\": ")
        if words.isEmpty {
            out.append("[]")
        } else {
            out.append("[\n")
            for (idx, word) in words.enumerated() {
                out.append("    \"")
                appendEscaped(word, to: &out)
                out.append(idx + 1 < words.count ? "\",\n" : "\"\n")
            }
            out.append("  ]")
        }
        out.append(",\n")

        let pinned = Self.sanitizePinned(pinnedClipboard)
        out.append("  \"pinnedClipboard\": ")
        if pinned.isEmpty {
            out.append("[]")
        } else {
            out.append("[\n")
            for (idx, item) in pinned.enumerated() {
                out.append("    {\"text\": \"")
                appendEscaped(item.text, to: &out)
                out.append("\", \"alias\": \"")
                appendEscaped(item.alias, to: &out)
                out.append("\", \"ts\": \(item.timestamp)}")
                out.append(idx + 1 < pinned.count ? ",\n" : "\n")
            }
            out.append("  ]")
        }
        let delShortcuts = Self.sanitizeTombstones(deletedShortcuts, lowercased: false, filterSecrets: false)
        if !delShortcuts.isEmpty {
            out.append(",\n  \"deletedShortcuts\": ")
            appendIntMap(delShortcuts, to: &out)
        }
        let delWords = Self.sanitizeTombstones(deletedCustomEnglishWords, lowercased: true, filterSecrets: false)
        if !delWords.isEmpty {
            out.append(",\n  \"deletedCustomEnglishWords\": ")
            appendIntMap(delWords, to: &out)
        }
        let delPinned = Self.sanitizeTombstones(deletedPinnedClipboard, lowercased: false, filterSecrets: true)
        if !delPinned.isEmpty {
            out.append(",\n  \"deletedPinnedClipboard\": ")
            appendIntMap(delPinned, to: &out)
        }
        out.append("\n}\n")
        return out
    }

    public static func decode(_ json: String) throws -> VitekBackupBundle {
        let byteCount = json.utf8.count
        if byteCount > maxBundleUTF8Bytes {
            throw VitekBackupError.oversizedInput(byteCount)
        }
        var parser = JSONReader(json)
        let root = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.isAtEnd else {
            throw VitekBackupError.malformedJSON("trailing characters")
        }
        guard case .object(let map) = root else {
            throw VitekBackupError.malformedJSON("expected root object")
        }

        guard let versionVal = map["formatVersion"] else {
            throw VitekBackupError.missingField("formatVersion")
        }
        guard case .int(let version) = versionVal else {
            throw VitekBackupError.malformedJSON("formatVersion must be integer")
        }
        guard version >= 1 && version <= currentFormatVersion else {
            throw VitekBackupError.unsupportedVersion(version)
        }

        let exportedAt: Int
        if let tsVal = map["exportedAt"] {
            guard case .int(let ts) = tsVal else {
                throw VitekBackupError.malformedJSON("exportedAt must be integer")
            }
            exportedAt = max(0, ts)
        } else {
            exportedAt = 0
        }

        let settings = try decodeStringMap(map["settings"], field: "settings")
        let shortcuts = try decodeStringMap(map["shortcuts"], field: "shortcuts")

        var words: [String] = []
        if let wordsVal = map["customEnglishWords"] {
            guard case .array(let arr) = wordsVal else {
                throw VitekBackupError.malformedJSON("customEnglishWords must be array")
            }
            words.reserveCapacity(arr.count)
            for elem in arr {
                guard case .string(let s) = elem else {
                    throw VitekBackupError.malformedJSON("customEnglishWords entries must be strings")
                }
                words.append(s)
            }
        }

        var pinned: [ClipboardItem] = []
        if let clipVal = map["pinnedClipboard"] {
            guard case .array(let arr) = clipVal else {
                throw VitekBackupError.malformedJSON("pinnedClipboard must be array")
            }
            pinned.reserveCapacity(arr.count)
            for elem in arr {
                guard case .object(let obj) = elem else {
                    throw VitekBackupError.malformedJSON("pinnedClipboard entry must be object")
                }
                guard case .string(let text) = obj["text"] else {
                    throw VitekBackupError.malformedJSON("pinnedClipboard entry missing text")
                }
                let alias: String
                if let aliasVal = obj["alias"] {
                    guard case .string(let a) = aliasVal else {
                        throw VitekBackupError.malformedJSON("pinnedClipboard alias must be string")
                    }
                    alias = a
                } else {
                    alias = ""
                }
                let ts: Int
                if let tsVal = obj["ts"] {
                    guard case .int(let t) = tsVal else {
                        throw VitekBackupError.malformedJSON("pinnedClipboard ts must be integer")
                    }
                    ts = t
                } else {
                    ts = 0
                }
                pinned.append(ClipboardItem(text: text, alias: alias, isPinned: true, timestamp: ts))
            }
        }

        let delShortcuts = try decodeIntMap(map["deletedShortcuts"], field: "deletedShortcuts")
        let delWords = try decodeIntMap(map["deletedCustomEnglishWords"], field: "deletedCustomEnglishWords")
        let delPinned = try decodeIntMap(map["deletedPinnedClipboard"], field: "deletedPinnedClipboard")

        return VitekBackupBundle(
            formatVersion: version,
            exportedAt: exportedAt,
            settings: settings,
            shortcuts: shortcuts,
            customEnglishWords: words,
            pinnedClipboard: pinned,
            deletedShortcuts: delShortcuts,
            deletedCustomEnglishWords: delWords,
            deletedPinnedClipboard: delPinned
        )
    }

    // MARK: - Helpers

    private static func normalizeWords(_ words: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in words {
            let trimmed = raw.trimmingCharactersSimple()
            let lower = TextConverter.lowercaseVietnamese(trimmed)
            guard !lower.isEmpty, lower.utf8.count <= 80, seen.insert(lower).inserted else { continue }
            result.append(lower)
        }
        return result.sorted()
    }

    private static func sanitizePinned(_ items: [ClipboardItem]) -> [ClipboardItem] {
        var seen = Set<String>()
        var out: [ClipboardItem] = []
        for item in items {
            guard item.isPinned,
                  ClipboardHistory.isValidText(item.text),
                  item.text.utf8.count <= ClipboardHistory.maxCloudItemUTF8Bytes,
                  !ClipboardHistory.looksLikeSecret(item.text),
                  item.kind != .otp,
                  seen.insert(item.text).inserted else { continue }
            out.append(ClipboardItem(
                text: item.text,
                alias: ClipboardItem.sanitizeAlias(item.alias),
                isPinned: true,
                timestamp: max(0, item.timestamp)
            ))
            if out.count >= ClipboardHistory.maxPinned { break }
        }
        return out
    }

    private static func unionTombstones(_ a: [String: Int], _ b: [String: Int]) -> [String: Int] {
        var out = a
        for (k, v) in b {
            out[k] = max(out[k] ?? 0, max(0, v))
        }
        return out
    }

    private static func sanitizeTombstones(_ raw: [String: Int], lowercased: Bool, filterSecrets: Bool) -> [String: Int] {
        var cleaned: [String: Int] = [:]
        for (rawKey, ts) in raw {
            let trimmed = rawKey.trimmingCharactersSimple()
            let key = lowercased ? TextConverter.lowercaseVietnamese(trimmed) : trimmed
            guard !key.isEmpty, key.utf8.count <= ClipboardHistory.maxCloudItemUTF8Bytes else { continue }
            if filterSecrets {
                if ClipboardHistory.looksLikeSecret(key) || ClipboardItem(text: key, isPinned: true).kind == .otp {
                    continue
                }
            }
            cleaned[key] = max(cleaned[key] ?? 0, max(0, ts))
        }
        if cleaned.count <= maxTombstones { return cleaned }
        let kept = cleaned.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }.prefix(maxTombstones)
        var capped: [String: Int] = [:]
        for (k, v) in kept { capped[k] = v }
        return capped
    }

    private static func decodeIntMap(_ value: JSONValue?, field: String) throws -> [String: Int] {
        guard let value else { return [:] }
        guard case .object(let obj) = value else {
            throw VitekBackupError.malformedJSON("\(field) must be object")
        }
        var out: [String: Int] = [:]
        out.reserveCapacity(obj.count)
        for (k, v) in obj {
            guard case .int(let n) = v else {
                throw VitekBackupError.malformedJSON("\(field).\(k) must be integer")
            }
            out[k] = max(0, n)
        }
        return out
    }

    private func appendIntMap(_ map: [String: Int], to out: inout String) {
        let sortedKeys = map.keys.sorted()
        out.append("{\n")
        for (idx, key) in sortedKeys.enumerated() {
            out.append("    \"")
            appendEscaped(key, to: &out)
            out.append("\": \(map[key] ?? 0)")
            out.append(idx + 1 < sortedKeys.count ? ",\n" : "\n")
        }
        out.append("  }")
    }

    private static func decodeStringMap(_ value: JSONValue?, field: String) throws -> [String: String] {
        guard let value else { return [:] }
        guard case .object(let obj) = value else {
            throw VitekBackupError.malformedJSON("\(field) must be object")
        }
        var out: [String: String] = [:]
        out.reserveCapacity(obj.count)
        for (k, v) in obj {
            guard case .string(let s) = v else {
                throw VitekBackupError.malformedJSON("\(field).\(k) must be string")
            }
            out[k] = s
        }
        return out
    }

    private func appendStringMap(_ map: [String: String], to out: inout String) {
        if map.isEmpty {
            out.append("{}")
            return
        }
        let sortedKeys = map.keys.sorted()
        out.append("{\n")
        for (idx, key) in sortedKeys.enumerated() {
            out.append("    \"")
            appendEscaped(key, to: &out)
            out.append("\": \"")
            appendEscaped(map[key] ?? "", to: &out)
            out.append(idx + 1 < sortedKeys.count ? "\",\n" : "\"\n")
        }
        out.append("  }")
    }

    private func appendEscaped(_ value: String, to out: inout String) {
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out.append("\\\"")
            case 0x5C: out.append("\\\\")
            case 0x08: out.append("\\b")
            case 0x0C: out.append("\\f")
            case 0x0A: out.append("\\n")
            case 0x0D: out.append("\\r")
            case 0x09: out.append("\\t")
            case 0x00...0x1F:
                let hex = String(scalar.value, radix: 16, uppercase: false)
                out.append("\\u" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
    }

    // MARK: - Minimal Zero-Foundation RFC 8259 JSON Reader

    private enum JSONValue {
        case null
        case bool(Bool)
        case int(Int)
        case string(String)
        case array([JSONValue])
        case object([String: JSONValue])
    }

    private struct JSONReader {
        let scalars: [Unicode.Scalar]
        var pos: Int = 0

        init(_ text: String) {
            self.scalars = Array(text.unicodeScalars)
        }

        var isAtEnd: Bool { pos >= scalars.count }

        mutating func skipWhitespace() {
            while pos < scalars.count {
                switch scalars[pos].value {
                case 0x20, 0x09, 0x0A, 0x0D: pos += 1
                default: return
                }
            }
        }

        mutating func parseValue() throws -> JSONValue {
            skipWhitespace()
            guard pos < scalars.count else {
                throw VitekBackupError.malformedJSON("unexpected end of input")
            }
            switch scalars[pos].value {
            case 0x7B: return try parseObject()
            case 0x5B: return try parseArray()
            case 0x22: return .string(try parseString())
            case 0x74:
                try expectLiteral("true")
                return .bool(true)
            case 0x66:
                try expectLiteral("false")
                return .bool(false)
            case 0x6E:
                try expectLiteral("null")
                return .null
            case 0x2D, 0x30...0x39:
                return .int(try parseInt())
            default:
                throw VitekBackupError.malformedJSON("unexpected token")
            }
        }

        private mutating func expectLiteral(_ lit: StaticString) throws {
            for b in lit.utf8Start.withMemoryRebound(to: UInt8.self, capacity: lit.utf8CodeUnitCount, { UnsafeBufferPointer(start: $0, count: lit.utf8CodeUnitCount) }) {
                guard pos < scalars.count, scalars[pos].value == UInt32(b) else {
                    throw VitekBackupError.malformedJSON("invalid literal")
                }
                pos += 1
            }
        }

        private mutating func parseInt() throws -> Int {
            let start = pos
            if pos < scalars.count && scalars[pos].value == 0x2D { pos += 1 }
            let digitsStart = pos
            while pos < scalars.count, (0x30...0x39).contains(scalars[pos].value) {
                pos += 1
            }
            guard pos > digitsStart else {
                throw VitekBackupError.malformedJSON("invalid number")
            }
            var str = ""
            for i in start..<pos { str.unicodeScalars.append(scalars[i]) }
            guard let value = Int(str) else {
                throw VitekBackupError.malformedJSON("integer overflow")
            }
            return value
        }

        private mutating func parseHex4() throws -> UInt32 {
            guard pos + 4 <= scalars.count else {
                throw VitekBackupError.malformedJSON("truncated unicode escape")
            }
            var acc: UInt32 = 0
            for _ in 0..<4 {
                let v = scalars[pos].value
                pos += 1
                let digit: UInt32
                switch v {
                case 0x30...0x39: digit = v - 0x30
                case 0x41...0x46: digit = v - 0x41 + 10
                case 0x61...0x66: digit = v - 0x61 + 10
                default: throw VitekBackupError.malformedJSON("invalid hex digit")
                }
                acc = (acc << 4) | digit
            }
            return acc
        }

        private mutating func parseString() throws -> String {
            guard pos < scalars.count, scalars[pos].value == 0x22 else {
                throw VitekBackupError.malformedJSON("expected '\"'")
            }
            pos += 1
            var out = ""
            while pos < scalars.count {
                let sc = scalars[pos]
                pos += 1
                if sc.value == 0x22 { return out }
                if sc.value == 0x5C {
                    guard pos < scalars.count else {
                        throw VitekBackupError.malformedJSON("unterminated escape")
                    }
                    let esc = scalars[pos]
                    pos += 1
                    switch esc.value {
                    case 0x22: out.append("\"")
                    case 0x5C: out.append("\\")
                    case 0x2F: out.append("/")
                    case 0x62: out.append("\u{0008}")
                    case 0x66: out.append("\u{000C}")
                    case 0x6E: out.append("\n")
                    case 0x72: out.append("\r")
                    case 0x74: out.append("\t")
                    case 0x75:
                        let high = try parseHex4()
                        if (0xD800...0xDBFF).contains(high) {
                            guard pos + 2 <= scalars.count, scalars[pos].value == 0x5C, scalars[pos + 1].value == 0x75 else {
                                throw VitekBackupError.malformedJSON("missing low surrogate")
                            }
                            pos += 2
                            let low = try parseHex4()
                            guard (0xDC00...0xDFFF).contains(low) else {
                                throw VitekBackupError.malformedJSON("invalid low surrogate")
                            }
                            let combined = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
                            guard let decoded = Unicode.Scalar(combined) else {
                                throw VitekBackupError.malformedJSON("invalid scalar")
                            }
                            out.unicodeScalars.append(decoded)
                        } else if let decoded = Unicode.Scalar(high) {
                            out.unicodeScalars.append(decoded)
                        } else {
                            throw VitekBackupError.malformedJSON("invalid unicode scalar")
                        }
                    default:
                        throw VitekBackupError.malformedJSON("unknown escape sequence")
                    }
                } else if sc.value < 0x20 {
                    throw VitekBackupError.malformedJSON("unescaped control character")
                } else {
                    out.unicodeScalars.append(sc)
                }
            }
            throw VitekBackupError.malformedJSON("unterminated string")
        }

        private mutating func parseArray() throws -> JSONValue {
            pos += 1
            var arr: [JSONValue] = []
            skipWhitespace()
            if pos < scalars.count && scalars[pos].value == 0x5D {
                pos += 1
                return .array(arr)
            }
            while true {
                arr.append(try parseValue())
                skipWhitespace()
                guard pos < scalars.count else {
                    throw VitekBackupError.malformedJSON("unterminated array")
                }
                if scalars[pos].value == 0x2C {
                    pos += 1
                } else if scalars[pos].value == 0x5D {
                    pos += 1
                    return .array(arr)
                } else {
                    throw VitekBackupError.malformedJSON("expected ',' or ']'")
                }
            }
        }

        private mutating func parseObject() throws -> JSONValue {
            pos += 1
            var map: [String: JSONValue] = [:]
            skipWhitespace()
            if pos < scalars.count && scalars[pos].value == 0x7D {
                pos += 1
                return .object(map)
            }
            while true {
                skipWhitespace()
                let key = try parseString()
                skipWhitespace()
                guard pos < scalars.count, scalars[pos].value == 0x3A else {
                    throw VitekBackupError.malformedJSON("expected ':'")
                }
                pos += 1
                map[key] = try parseValue()
                skipWhitespace()
                guard pos < scalars.count else {
                    throw VitekBackupError.malformedJSON("unterminated object")
                }
                if scalars[pos].value == 0x2C {
                    pos += 1
                } else if scalars[pos].value == 0x7D {
                    pos += 1
                    return .object(map)
                } else {
                    throw VitekBackupError.malformedJSON("expected ',' or '}'")
                }
            }
        }
    }
}

private extension String {
    func trimmingCharactersSimple() -> String {
        var start = startIndex
        var end = endIndex
        while start < end, self[start].isWhitespace { start = index(after: start) }
        while end > start {
            let prev = index(before: end)
            if self[prev].isWhitespace { end = prev } else { break }
        }
        return start == startIndex && end == endIndex ? self : String(self[start..<end])
    }
}
