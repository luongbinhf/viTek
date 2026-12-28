/// Pure-Swift, zero-Foundation Vietnamese number-to-words converter and lightweight inline calculator.
public enum VietnameseNumbers {
    private static let digits = ["không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín"]
    private static let groupUnits = ["", "nghìn", "triệu", "tỷ", "nghìn tỷ", "triệu tỷ"]

    /// Spells out a Vietnamese integer string (accepting thousand separators `.`, `,`, spaces,
    /// optional leading `-`, and optional currency suffix `đ`/`vnd`/`vnđ`) into standard Vietnamese words.
    ///
    /// Examples:
    /// - `"1.250.000"` → `"Một triệu hai trăm năm mươi nghìn"`
    /// - `"1.250.000đ"` → `"Một triệu hai trăm năm mươi nghìn đồng"`
    /// - `"105"` → `"Một trăm linh năm"`
    /// - `"21"` → `"Hai mươi mốt"`
    public static func spellOut(_ input: String, appendCurrency: Bool? = nil) -> String? {
        let trimmed = trimWhitespace(input)
        guard !trimmed.isEmpty else { return nil }

        var working = trimmed
        var wantsCurrency = appendCurrency ?? false

        // Detect currency suffix (`đ`, `₫`, `vnd`, `vnđ`, `đồng`)
        let lower = TextConverter.lowercaseVietnamese(working)
        let currencySuffixes = ["đồng", "vnđ", "vnd", "₫", "đ"]
        for suffix in currencySuffixes where lower.hasSuffix(suffix) {
            working = trimWhitespace(String(working.dropLast(suffix.count)))
            if appendCurrency == nil { wantsCurrency = true }
            break
        }
        guard !working.isEmpty else { return nil }

        var isNegative = false
        if working.hasPrefix("-") {
            isNegative = true
            working = trimWhitespace(String(working.dropFirst()))
        } else if working.hasPrefix("+") {
            working = trimWhitespace(String(working.dropFirst()))
        }
        guard !working.isEmpty else { return nil }

        // Validate grouping strictly so dates (`2026.12.03`), versions (`1.2.3`), and decimals
        // (`1,5`, `0,5`) are parsed accurately instead of blindly stripping separators.
        let parsed = parseStructuredNumber(working)
        guard let parsed else { return nil }
        var cleanDigits = parsed.integerDigits
        let fractionalDigits = parsed.fractionalDigits

        // Remove leading zeros
        while cleanDigits.count > 1 && cleanDigits.first == 0 {
            cleanDigits.removeFirst()
        }
        // Limit to 18 digits (hundreds of triệu tỷ)
        guard cleanDigits.count <= 18 else { return nil }

        var parts: [String] = []
        if isNegative && !(cleanDigits.count == 1 && cleanDigits[0] == 0 && fractionalDigits.isEmpty) {
            parts.append("âm")
        }

        if cleanDigits.count == 1 && cleanDigits[0] == 0 {
            parts.append("không")
        } else {
            // Split into 3-digit groups from right to left
            var groups: [Int] = []
            var idx = cleanDigits.count
            while idx > 0 {
                let start = max(0, idx - 3)
                var val = 0
                for i in start..<idx {
                    val = val * 10 + cleanDigits[i]
                }
                groups.append(val)
                idx = start
            }

            let highestGroup = groups.count - 1
            for groupIndex in stride(from: highestGroup, through: 0, by: -1) {
                let value = groups[groupIndex]
                if value == 0 { continue }
                let isFirstNonZero = parts.isEmpty || (parts.count == 1 && isNegative)
                let chunk = readThreeDigits(value, forceHundreds: !isFirstNonZero)
                parts.append(chunk)
                let unit = groupUnits[groupIndex]
                if !unit.isEmpty {
                    parts.append(unit)
                }
            }
        }

        if !fractionalDigits.isEmpty {
            parts.append("phẩy")
            if fractionalDigits.count == 2, fractionalDigits[0] > 0 {
                parts.append(readThreeDigits(fractionalDigits[0] * 10 + fractionalDigits[1], forceHundreds: false))
            } else {
                for d in fractionalDigits {
                    parts.append(digits[d])
                }
            }
        }

        if wantsCurrency {
            parts.append("đồng")
        }
        let sentence = parts.joined(separator: " ")
        guard !sentence.isEmpty else { return nil }
        let head = TextConverter.uppercaseVietnamese(String(sentence.prefix(1)))
        return head + sentence.dropFirst()
    }

    private static func parseStructuredNumber(_ raw: String) -> (integerDigits: [Int], fractionalDigits: [Int])? {
        guard !raw.isEmpty else { return nil }
        // Ensure only digits and valid separators exist
        for ch in raw {
            if let b = ch.asciiValue, b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") { continue }
            if ch == "." || ch == "," || ch == " " || ch == "_" { continue }
            return nil
        }

        let dotCount = raw.filter { $0 == "." }.count
        let commaCount = raw.filter { $0 == "," }.count

        let integerPart: Substring
        let fractionalPart: Substring?

        if commaCount == 1 {
            let split = raw.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
            let lhs = split[0]
            let rhs = split[1]
            guard !lhs.isEmpty, !rhs.isEmpty, rhs.allSatisfy(\.isASCII), rhs.allSatisfy(\.isNumber) else { return nil }
            if dotCount == 0 && rhs.count == 3 && lhs.count <= 3 && lhs.allSatisfy(\.isNumber) {
                // Ambiguous `1,000` (US-style thousands) vs decimal — treat 3 digits with 1..3 leading digits as thousands.
                integerPart = raw[...]
                fractionalPart = nil
            } else {
                // Vietnamese decimal comma (`1,5`, `0,5`, `1.250,75`)
                integerPart = lhs
                fractionalPart = rhs
            }
        } else if commaCount > 1 {
            // Multiple commas: valid only as strict 3-digit thousand groups without dots (`1,250,000`).
            guard dotCount == 0, hasValidThousandGroups(raw[...], separator: ",") else { return nil }
            integerPart = raw[...]
            fractionalPart = nil
        } else {
            integerPart = raw[...]
            fractionalPart = nil
        }

        // Validate `.` grouping in integerPart (`1.2.3` and `2026.12.03` fail because groups != 3 digits)
        if integerPart.contains(".") {
            guard hasValidThousandGroups(integerPart, separator: ".") else { return nil }
        }
        if integerPart.contains(" ") {
            guard hasValidThousandGroups(integerPart, separator: " ") else { return nil }
        }

        var intDigits: [Int] = []
        for ch in integerPart {
            if let b = ch.asciiValue, b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") {
                intDigits.append(Int(b - UInt8(ascii: "0")))
            }
        }
        guard !intDigits.isEmpty else { return nil }

        var fracDigits: [Int] = []
        if let fractionalPart {
            for ch in fractionalPart {
                guard let b = ch.asciiValue, b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") else { return nil }
                fracDigits.append(Int(b - UInt8(ascii: "0")))
            }
            guard !fracDigits.isEmpty, fracDigits.count <= 6 else { return nil }
        }
        return (intDigits, fracDigits)
    }

    private static func hasValidThousandGroups(_ slice: Substring, separator: Character) -> Bool {
        let groups = slice.split(separator: separator, omittingEmptySubsequences: false)
        guard groups.count >= 2 else { return false }
        guard let first = groups.first, (1...3).contains(first.count),
              first.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        for group in groups.dropFirst() {
            guard group.count == 3, group.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        }
        return true
    }

    /// Converts standalone numeric amounts in `text` (or the whole text if it's a single number).
    public static func convertNumbersInText(_ text: String) -> String {
        if let direct = spellOut(text) {
            return direct
        }
        // Scan whitespace-delimited tokens and convert valid standalone numbers/amounts in prose.
        var out = ""
        out.reserveCapacity(text.utf8.count * 2)
        var idx = text.startIndex
        var isStartOfText = true
        while idx < text.endIndex {
            let ch = text[idx]
            if ch.isWhitespace || ch.isNewline {
                out.append(ch)
                idx = text.index(after: idx)
                continue
            }
            var end = idx
            while end < text.endIndex && !text[end].isWhitespace && !text[end].isNewline {
                end = text.index(after: end)
            }
            let token = String(text[idx..<end])
            // Preserve trailing sentence punctuation attached to a number (`50000đ.`)
            var coreEnd = token.endIndex
            while coreEnd > token.startIndex {
                let prev = token.index(before: coreEnd)
                let c = token[prev]
                if c == "." || c == "," || c == "!" || c == "?" || c == ";" || c == ":" || c == ")" {
                    coreEnd = prev
                } else {
                    break
                }
            }
            let core = String(token[..<coreEnd])
            let suffixPunct = String(token[coreEnd...])
            if core.contains(where: \.isNumber), let spelled = spellOut(core) {
                let formatted = isStartOfText ? spelled : TextConverter.lowercaseVietnamese(spelled)
                out += formatted + suffixPunct
            } else {
                out += token
            }
            isStartOfText = false
            idx = end
        }
        return out
    }

    private static func readThreeDigits(_ n: Int, forceHundreds: Bool) -> String {
        let hundreds = n / 100
        let tens = (n % 100) / 10
        let ones = n % 10
        var out: [String] = []

        if hundreds > 0 || forceHundreds {
            out.append("\(digits[hundreds]) trăm")
        }
        if tens > 1 {
            out.append("\(digits[tens]) mươi")
            if ones == 1 {
                out.append("mốt")
            } else if ones == 4 {
                out.append("tư")
            } else if ones == 5 {
                out.append("lăm")
            } else if ones > 0 {
                out.append(digits[ones])
            }
        } else if tens == 1 {
            out.append("mười")
            if ones == 5 {
                out.append("lăm")
            } else if ones > 0 {
                out.append(digits[ones])
            }
        } else {
            if ones > 0 {
                if hundreds > 0 || forceHundreds {
                    out.append("linh")
                }
                out.append(digits[ones])
            }
        }
        return out.joined(separator: " ")
    }

    private static func trimWhitespace(_ text: String) -> String {
        var s = text.startIndex
        var e = text.endIndex
        while s < e && text[s].isWhitespace { s = text.index(after: s) }
        while e > s {
            let p = text.index(before: e)
            if text[p].isWhitespace { e = p } else { break }
        }
        return String(text[s..<e])
    }
}

/// Safe, pure-Swift recursive-descent inline arithmetic evaluator for expressions typed right
/// at the caret (`=45000*12`, `=45k*12`, `=(120+80)/4`, `=1.5tr*2`).
public enum InlineCalculator {
    private static let maxLength = 64
    private static let maxDepth = 16

    /// Evaluates an expression starting with `=` (or raw arithmetic expression when `requireLeadingEquals` is false).
    /// Returns a formatted result string (using `.` thousand separators for integers >= 1000), or `nil`
    /// if the input is not a valid arithmetic expression with at least one operator or unit multiplier.
    public static func evaluate(_ input: String, requireLeadingEquals: Bool = true) -> String? {
        var expr = input
        if requireLeadingEquals {
            guard expr.hasPrefix("=") else { return nil }
            expr.removeFirst()
        } else if expr.hasPrefix("=") {
            expr.removeFirst()
        }
        if expr.hasSuffix("=") {
            expr.removeLast()
        }
        guard !expr.isEmpty, expr.count <= maxLength else { return nil }

        // Require at least one operator or Vietnamese unit multiplier (`k`, `tr`, `ty`, `%`)
        // so plain `=123` doesn't fire prematurely.
        var hasOperation = false
        for ch in expr {
            if "+-*/×÷%kK".contains(ch) { hasOperation = true; break }
        }
        if !hasOperation {
            let lower = expr.lowercased()
            if lower.contains("tr") || lower.contains("ty") || lower.contains("tỷ") {
                hasOperation = true
            }
        }
        guard hasOperation else { return nil }

        var parser = Parser(expr)
        guard let value = parser.parseExpression(depth: 0),
              parser.isAtEnd,
              value.isFinite,
              abs(value) < 1e15 else {
            return nil
        }
        return formatResult(value)
    }

    /// Formats a computed Double cleanly (Vietnamese `.` grouping for integers >= 1000, compact decimals).
    public static func formatResult(_ value: Double) -> String {
        let rounded = value.rounded()
        if abs(value - rounded) < 1e-9, abs(rounded) < 9e14 {
            return formatGroupedInteger(Int64(rounded))
        }
        // Round to up to 4 decimal places and strip trailing zeros.
        let scaled = (value * 10_000.0).rounded()
        let isNeg = scaled < 0
        let absScaled = Int64(abs(scaled))
        let intPart = absScaled / 10_000
        let fracPart = absScaled % 10_000
        if fracPart == 0 {
            return (isNeg ? "-" : "") + formatGroupedInteger(intPart)
        }
        var fracStr = ""
        var div: Int64 = 1000
        for _ in 0..<4 {
            let d = (fracPart / div) % 10
            fracStr.append(Character(Unicode.Scalar(UInt8(ascii: "0") + UInt8(d))))
            div /= 10
        }
        while fracStr.hasSuffix("0") { fracStr.removeLast() }
        let groupedInt = formatGroupedInteger(intPart)
        return (isNeg ? "-" : "") + groupedInt + "," + fracStr
    }

    private static func formatGroupedInteger(_ n: Int64) -> String {
        if n == 0 { return "0" }
        let neg = n < 0
        let digits = Array(String(neg ? -n : n))
        guard digits.count >= 4 else { return String(n) }
        var out = ""
        out.reserveCapacity(digits.count + digits.count / 3 + (neg ? 1 : 0))
        if neg { out.append("-") }
        for (idx, ch) in digits.enumerated() {
            let remaining = digits.count - idx
            if idx > 0 && remaining % 3 == 0 {
                out.append(".")
            }
            out.append(ch)
        }
        return out
    }

    private struct Parser {
        let chars: [Character]
        var pos = 0

        init(_ s: String) {
            self.chars = Array(s)
        }

        var isAtEnd: Bool {
            var p = pos
            while p < chars.count && chars[p] == " " { p += 1 }
            return p >= chars.count
        }

        private mutating func skipSpaces() {
            while pos < chars.count && chars[pos] == " " { pos += 1 }
        }

        mutating func parseExpression(depth: Int) -> Double? {
            guard depth < InlineCalculator.maxDepth else { return nil }
            guard var lhs = parseTerm(depth: depth + 1) else { return nil }
            while true {
                skipSpaces()
                guard pos < chars.count else { break }
                let op = chars[pos]
                if op == "+" || op == "-" {
                    pos += 1
                    guard let rhs = parseTerm(depth: depth + 1) else { return nil }
                    lhs = (op == "+") ? (lhs + rhs) : (lhs - rhs)
                } else {
                    break
                }
            }
            return lhs
        }

        mutating func parseTerm(depth: Int) -> Double? {
            guard depth < InlineCalculator.maxDepth else { return nil }
            guard var lhs = parseUnary(depth: depth + 1) else { return nil }
            while true {
                skipSpaces()
                guard pos < chars.count else { break }
                let op = chars[pos]
                if op == "*" || op == "×" || op == "/" || op == "÷" {
                    pos += 1
                    guard let rhs = parseUnary(depth: depth + 1) else { return nil }
                    if op == "*" || op == "×" {
                        lhs *= rhs
                    } else {
                        guard abs(rhs) > 1e-12 else { return nil }
                        lhs /= rhs
                    }
                } else {
                    break
                }
            }
            return lhs
        }

        mutating func parseUnary(depth: Int) -> Double? {
            guard depth < InlineCalculator.maxDepth else { return nil }
            skipSpaces()
            guard pos < chars.count else { return nil }
            if chars[pos] == "+" {
                pos += 1
                return parseUnary(depth: depth + 1)
            }
            if chars[pos] == "-" {
                pos += 1
                return parseUnary(depth: depth + 1).map { -$0 }
            }
            return parsePrimary(depth: depth + 1)
        }

        mutating func parsePrimary(depth: Int) -> Double? {
            guard depth < InlineCalculator.maxDepth else { return nil }
            skipSpaces()
            guard pos < chars.count else { return nil }
            if chars[pos] == "(" {
                pos += 1
                guard let inner = parseExpression(depth: depth + 1) else { return nil }
                skipSpaces()
                guard pos < chars.count, chars[pos] == ")" else { return nil }
                pos += 1
                return applyPostfixModifiers(inner)
            }
            guard let num = parseNumber() else { return nil }
            return applyPostfixModifiers(num)
        }

        private mutating func applyPostfixModifiers(_ base: Double) -> Double {
            var val = base
            skipSpaces()
            if pos < chars.count {
                let ch = chars[pos]
                if ch == "%" {
                    pos += 1
                    val /= 100.0
                } else if ch == "k" || ch == "K" {
                    pos += 1
                    val *= 1_000.0
                } else if pos + 1 < chars.count {
                    let pair = String([chars[pos], chars[pos + 1]]).lowercased()
                    if pair == "tr" {
                        pos += 2
                        val *= 1_000_000.0
                    } else if pair == "ty" || pair == "tỷ" {
                        pos += 2
                        val *= 1_000_000_000.0
                    }
                }
            }
            return val
        }

        private mutating func parseNumber() -> Double? {
            let start = pos
            var rawChars: [Character] = []
            while pos < chars.count {
                let ch = chars[pos]
                if let b = ch.asciiValue, b >= UInt8(ascii: "0"), b <= UInt8(ascii: "9") {
                    rawChars.append(ch)
                    pos += 1
                } else if ch == "." || ch == "," {
                    rawChars.append(ch)
                    pos += 1
                } else {
                    break
                }
            }
            guard pos > start else { return nil }
            let raw = String(rawChars)
            // Treat `.` or `,` as thousand separators when forming strict 3-digit groups (`1.000`, `1,000`, `1.250.000`)
            // while preserving decimals like `1.5`, `3.14`, `2,5`, `1.5tr`.
            if !raw.contains(","), raw.contains(".") {
                let groups = raw.split(separator: ".", omittingEmptySubsequences: false)
                let isThousands = groups.count >= 2
                    && (1...3).contains(groups[0].count)
                    && groups.dropFirst().allSatisfy { $0.count == 3 && $0.allSatisfy(\.isNumber) }
                let normalized = isThousands ? raw.replacing(".", with: "") : raw
                return Double(normalized)
            }
            if !raw.contains("."), raw.contains(",") {
                let groups = raw.split(separator: ",", omittingEmptySubsequences: false)
                let isThousands = groups.count >= 2
                    && (1...3).contains(groups[0].count)
                    && groups.dropFirst().allSatisfy { $0.count == 3 && $0.allSatisfy(\.isNumber) }
                let normalized = isThousands ? raw.replacing(",", with: "") : raw.replacing(",", with: ".")
                return Double(normalized)
            }
            if raw.contains(".") && raw.contains(",") {
                // Vietnamese `1.250,5` -> `1250.5`
                let normalized = raw.replacing(".", with: "").replacing(",", with: ".")
                return Double(normalized)
            }
            return Double(raw)
        }
    }
}
