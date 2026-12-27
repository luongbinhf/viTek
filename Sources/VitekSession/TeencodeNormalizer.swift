import VitekEngine

/// Pure-Swift, zero-Foundation Vietnamese teencode and chat-abbreviation normalizer.
///
/// Converts informal Vietnamese chat spelling (`ko`, `đc`, `mng`, `fải`, `mìh`, `đẹpppp`, `8h30`)
/// back into standard Vietnamese while resolving context-dependent abbreviations (`đk`, `bt`, `bh`,
/// `dc`, `ck`, `bn`, `kh`) and strictly preserving URLs, emails, code identifiers, and English words.
public enum TeencodeNormalizer {
    public struct Options: Sendable, Equatable {
        /// Expand numeric time/unit shorthands such as `8h` → `8 giờ`, `8h30` → `8 giờ 30`.
        public var expandTimeShorthands: Bool
        /// Collapse expressive letter elongations (`đẹpppppp` → `đẹp`, `nhéeee` → `nhé`).
        public var collapseElongations: Bool
        /// Apply orthography-verified morphological rules (`fải` → `phải`, `mìh` → `mình`, `đag` → `đang`).
        public var applyMorphologicalRules: Bool
        /// Expand single-letter Vietnamese pronouns (`e` → `em`, `a` → `anh`, `c` → `chị`) when
        /// surrounded by Vietnamese context.
        public var expandContextualPronouns: Bool
        /// Allow context-ambiguous shorthands (`đk`, `dc`, `bh`, `bt`, `s`, `h`...) that require
        /// surrounding sentence look-ahead. Disabled for real-time word-by-word typing.
        public var allowAmbiguousContextual: Bool

        public static let `default` = Options()
        public static let live = Options(
            expandTimeShorthands: false,
            collapseElongations: true,
            applyMorphologicalRules: true,
            expandContextualPronouns: false,
            allowAmbiguousContextual: false
        )

        public init(
            expandTimeShorthands: Bool = true,
            collapseElongations: Bool = true,
            applyMorphologicalRules: Bool = true,
            expandContextualPronouns: Bool = true,
            allowAmbiguousContextual: Bool = true
        ) {
            self.expandTimeShorthands = expandTimeShorthands
            self.collapseElongations = collapseElongations
            self.applyMorphologicalRules = applyMorphologicalRules
            self.expandContextualPronouns = expandContextualPronouns
            self.allowAmbiguousContextual = allowAmbiguousContextual
        }
    }

    // MARK: - Public API

    /// Normalizes all teencode and chat abbreviations across an entire text while preserving
    /// whitespace, punctuation, URLs, emails, code identifiers, and English tokens.
    public static func normalize(_ text: String, options: Options = .default) -> String {
        guard !text.isEmpty else { return "" }
        let normalized = TextConverter.normalizeNFC(text)
        let pieces = tokenize(normalized)
        guard !pieces.isEmpty else { return normalized }

        // Gather word positions for contextual look-behind and look-ahead (ignoring separators).
        var wordIndices: [Int] = []
        wordIndices.reserveCapacity(pieces.count / 2 + 1)
        for (idx, piece) in pieces.enumerated() where piece.isWord {
            wordIndices.append(idx)
        }

        // Precompute lightweight folded words for context inspection from unmodified source tokens.
        var outputPieces = pieces.map(\.text)
        for (pos, pieceIdx) in wordIndices.enumerated() {
            let raw = pieces[pieceIdx].text
            let prevWord: String? = pos > 0 ? pieces[wordIndices[pos - 1]].text : nil
            let nextWord: String? = pos + 1 < wordIndices.count ? pieces[wordIndices[pos + 1]].text : nil
            let prevSeparator = pieceIdx > 0 ? pieces[pieceIdx - 1].text : ""
            let nextSeparator = pieceIdx + 1 < pieces.count ? pieces[pieceIdx + 1].text : ""

            // Never rewrite inside technical tokens (URL, email, path, domain, snake_case).
            if isAdjacentToTechnicalBoundary(prevSeparator: prevSeparator, nextSeparator: nextSeparator) {
                continue
            }
            if let replacement = normalizeWord(raw, previousWord: prevWord, nextWord: nextWord, options: options) {
                outputPieces[pieceIdx] = replacement
            }
        }
        return outputPieces.joined()
    }

    /// Normalizes a single word token if it is recognized as Vietnamese teencode or chat shorthand.
    /// Returns `nil` when the word should remain unchanged.
    public static func normalizeWord(
        _ word: String,
        previousWord: String? = nil,
        nextWord: String? = nil,
        options: Options = .default
    ) -> String? {
        guard !word.isEmpty, word.count <= 32 else { return nil }
        if isProtectedTechnicalWord(word) { return nil }

        // 1. Numeric time shorthands: `8h` -> `8 giờ`, `8h30` -> `8 giờ 30`, `14h05` -> `14 giờ 05`
        if options.expandTimeShorthands, let timeExpanded = expandTimeShorthand(word) {
            return timeExpanded
        }

        let lower = TextConverter.lowercaseVietnamese(word)

        // Never alter built-in English words unless in explicit Vietnamese teencode context.
        if EnglishWords.contains(lower), !contextAmbiguousKeys.contains(lower) {
            return nil
        }

        // 2. Context-dependent abbreviations (`đk`, `bt`, `bh`, `dc`, `ck`, `bn`, `kh`, `tr`, `h`, `e`, `a`, `c`, `vs`, `v`, `s`, `r`, `mk`)
        if options.allowAmbiguousContextual,
           let contextual = resolveContextual(lower, previousWord: previousWord, nextWord: nextWord, options: options) {
            return applyCase(contextual, matching: word)
        }

        var validSyllableCache: Bool?
        func isValidSyllable(_ token: String) -> Bool {
            if let cached = validSyllableCache, token == lower { return cached }
            let valid = Spelling.isValidVietnameseSyllable(token)
            if token == lower { validSyllableCache = valid }
            return valid
        }

        // 3. Direct unambiguous dictionary — never rewrite a valid standard Vietnamese syllable in live mode.
        if let direct = directMap[lower], direct != lower {
            if options.allowAmbiguousContextual || !isValidSyllable(lower) {
                return applyCase(direct, matching: word)
            }
        }

        // 4. Expressive elongation collapse (`đẹpppppp` -> `đẹp`, `nhéeee` -> `nhé`, `kóooo` -> `có`)
        var working = lower
        var collapsedChanged = false
        if options.collapseElongations, let collapsed = collapseElongation(lower) {
            working = collapsed
            collapsedChanged = true
            if let direct = directMap[working] {
                return applyCase(direct, matching: word)
            }
        }

        // 5. Orthography-verified morphological rules (`fải` -> `phải`, `mìh` -> `mình`, `đag` -> `đang`, `đj` -> `đi`)
        if options.applyMorphologicalRules,
           hasMorphologicalTrigger(working),
           !isValidSyllable(working),
           !commonEnglishKeepSet.contains(working),
           let decoded = decodeMorphology(working) {
            return applyCase(decoded, matching: word)
        }

        if collapsedChanged, isValidSyllable(working) {
            return applyCase(working, matching: word)
        }
        return nil
    }

    private static let curatedSuggestions: [String: [String]] = [
        "dk": ["đăng ký", "được"],
        "dc": ["được", "địa chỉ"],
        "bh": ["bây giờ", "bao giờ", "bảo hiểm"],
        "bt": ["bình thường", "biết", "bài tập"],
        "kh": ["không", "khách hàng"],
        "bn": ["bạn", "bao nhiêu"],
        "ck": ["chuyển khoản", "chồng"],
        "mk": ["mình", "mật khẩu"],
    ]

    /// Non-destructive suggestions for common teencode abbreviations given a typed prefix.
    /// Surfaced on the suggestion bar only (never auto-replaced mid-session), so ambiguous words
    /// like `dk`/`dc` offer choices to the user instead of guessing at Space.
    public static func suggestions(forPrefix prefix: String, limit: Int = 3) -> [String] {
        guard limit > 0, prefix.count >= 2, prefix.count <= 12,
              prefix.utf8.allSatisfy({ $0 < 128 }),
              prefix.allSatisfy(\.isLetter), !isProtectedTechnicalWord(prefix) else { return [] }
        let lower = TextConverter.lowercaseVietnamese(prefix)
        // Never attach teencode hints to valid unmarked Vietnamese syllables (`hoc`, `ngan`…) or
        // partial prefix strings — only exact chat abbreviations.
        if Spelling.isValidVietnameseSyllable(lower) { return [] }

        let raw: [String]
        if let list = curatedSuggestions[lower] {
            raw = list
        } else if let direct = directMap[lower], direct != lower {
            raw = [direct]
        } else {
            return []
        }

        var results: [String] = []
        for value in raw {
            let formatted: String
            if let first = prefix.first, first.isUppercase {
                formatted = TextConverter.uppercaseVietnamese(String(value.prefix(1))) + value.dropFirst()
            } else {
                formatted = value
            }
            if !results.contains(where: { $0.lowercased() == formatted.lowercased() }) {
                results.append(formatted)
                if results.count == limit { break }
            }
        }
        return results
    }

    private static func hasMorphologicalTrigger(_ working: String) -> Bool {
        let utf8 = working.utf8
        guard utf8.count >= 2, utf8.count <= 10, let first = utf8.first, let last = utf8.last else { return false }
        if first == UInt8(ascii: "f") || first == UInt8(ascii: "w") || first == UInt8(ascii: "k") { return true }
        if last == UInt8(ascii: "h") || last == UInt8(ascii: "k") || last == UInt8(ascii: "g") { return true }
        return utf8.contains(UInt8(ascii: "j"))
    }

    // MARK: - Tokenization & Protection

    private struct Piece {
        let text: String
        let isWord: Bool
    }

    private static func tokenize(_ text: String) -> [Piece] {
        var result: [Piece] = []
        var current = ""
        var currentIsWord: Bool?

        for ch in text {
            let isWordChar = ch.isLetter || ch.isNumber
            if let active = currentIsWord, active == isWordChar {
                current.append(ch)
            } else {
                if let active = currentIsWord {
                    result.append(Piece(text: current, isWord: active))
                }
                current = String(ch)
                currentIsWord = isWordChar
            }
        }
        if let active = currentIsWord {
            result.append(Piece(text: current, isWord: active))
        }
        return result
    }

    private static func isAdjacentToTechnicalBoundary(prevSeparator: String, nextSeparator: String) -> Bool {
        if let prevLast = prevSeparator.last,
           prevLast == "/" || prevLast == "\\" || prevLast == "@" || prevLast == "_" || prevLast == "$" || prevLast == "#" {
            return true
        }
        if let nextFirst = nextSeparator.first,
           nextFirst == "@" || nextFirst == "_" || nextFirst == "\\" {
            return true
        }
        if prevSeparator.contains("=") || nextSeparator.contains("=")
            || prevSeparator.contains("+") || nextSeparator.contains("+")
            || prevSeparator.contains("<") || nextSeparator.contains("<")
            || prevSeparator.contains(">") || nextSeparator.contains(">") {
            return true
        }
        if nextSeparator.starts(with: "://") || prevSeparator.hasSuffix("://") {
            return true
        }
        // Domain / member access: `github.com`, `self.view` (single `.` without space)
        if prevSeparator == "." || nextSeparator == "." {
            return true
        }
        return false
    }

    private static func isProtectedTechnicalWord(_ word: String) -> Bool {
        // camelCase or PascalCase with internal uppercase letter (`userName`, `iOS`, `macOS`, `HTTPClient`)
        var hasLower = false
        var hasInternalUpper = false
        for (idx, ch) in word.enumerated() {
            if ch.isLowercase {
                hasLower = true
            } else if ch.isUppercase && idx > 0 {
                hasInternalUpper = true
            }
        }
        if hasLower && hasInternalUpper { return true }
        return false
    }

    // MARK: - Numeric Time Shorthands

    private static func expandTimeShorthand(_ word: String) -> String? {
        let bytes = Array(word.utf8)
        guard bytes.count >= 2, bytes.count <= 6 else { return nil }
        guard let hIndex = bytes.firstIndex(where: { $0 == UInt8(ascii: "h") || $0 == UInt8(ascii: "H") }),
              hIndex >= 1, hIndex <= 2 else { return nil }
        for idx in 0..<hIndex {
            guard bytes[idx] >= UInt8(ascii: "0") && bytes[idx] <= UInt8(ascii: "9") else { return nil }
        }
        let hourStr = String(decoding: bytes[0..<hIndex], as: UTF8.self)
        guard let hour = Int(hourStr), (0...24).contains(hour) else { return nil }

        let tailCount = bytes.count - hIndex - 1
        if tailCount == 0 {
            return "\(hourStr) giờ"
        }
        guard tailCount == 2 else { return nil }
        for idx in (hIndex + 1)..<bytes.count {
            guard bytes[idx] >= UInt8(ascii: "0") && bytes[idx] <= UInt8(ascii: "9") else { return nil }
        }
        let minStr = String(decoding: bytes[(hIndex + 1)..<bytes.count], as: UTF8.self)
        guard let minute = Int(minStr), (0...59).contains(minute) else { return nil }
        return "\(hourStr) giờ \(minStr)"
    }

    // MARK: - Contextual Disambiguation

    private static let contextAmbiguousKeys: Set<String> = [
        "đk", "dk", "bt", "bh", "dc", "ck", "bn", "kh", "tr", "h",
        "e", "a", "c", "vs", "v", "s", "r", "j", "z", "mk", "nv", "cn",
        "t2", "t3", "t4", "t5", "t6", "t7",
    ]

    private static func resolveContextual(
        _ lower: String,
        previousWord: String?,
        nextWord: String?,
        options: Options
    ) -> String? {
        guard contextAmbiguousKeys.contains(lower) else { return nil }
        let prev = previousWord.map { TextConverter.lowercaseVietnamese($0) }
        let next = nextWord.map { TextConverter.lowercaseVietnamese($0) }
        let prevFolded = prev.map { TextConverter.stripVietnameseAccents($0) }
        let nextFolded = next.map { TextConverter.stripVietnameseAccents($0) }
        let hasViNeighbor = isVietnameseCue(prev) || isVietnameseCue(next)

        switch lower {
        case "đk", "dk":
            let conditionPrev: Set<String> = ["du", "co", "theo", "dap", "thoa", "dat", "yeu", "coi", "xem"]
            let conditionNext: Set<String> = ["gi", "nao", "can", "de", "la", "tot", "khong", "chua", "kinh", "song"]
            if (prevFolded.map { conditionPrev.contains($0) } ?? false) && (nextFolded.map { conditionNext.contains($0) } ?? false) {
                return "điều kiện"
            }
            if prevFolded == "du" || prevFolded == "thoa" || nextFolded == "kinh" || nextFolded == "song" {
                return "điều kiện"
            }
            let registerNext: Set<String> = [
                "tai", "lop", "hoc", "thi", "tham", "mon", "the", "kenh", "goi", "dich", "lich", "su", "thanh", "khoa", "ngay", "som",
            ]
            if nextFolded.map({ registerNext.contains($0) }) ?? false {
                return "đăng ký"
            }
            let registerPrev: Set<String> = ["di", "vua", "da", "muon", "can", "phai", "form", "link", "don"]
            if prevFolded.map({ registerPrev.contains($0) }) ?? false, nextFolded != nil,
               nextFolded != "khong", nextFolded != "ko", nextFolded != "k", nextFolded != "chua", nextFolded != "roi" {
                return "đăng ký"
            }
            return "được"

        case "bt":
            let knowPrev: Set<String> = ["k", "ko", "kh", "khong", "chua", "co", "dau", "ai", "sao", "cha", "chang", "moi", "tu", "de", "cho", "biet"]
            if prevFolded.map({ knowPrev.contains($0) }) ?? false {
                return "biết"
            }
            let homeworkPrev: Set<String> = ["lam", "nop", "chua", "giai", "giao", "nhieu", "xong", "bai", "on", "hoc"]
            let homeworkNext: Set<String> = ["toan", "ly", "hoa", "van", "anh", "ve", "nha", "nhom", "lon"]
            if (prevFolded.map({ homeworkPrev.contains($0) }) ?? false) || (nextFolded.map({ homeworkNext.contains($0) }) ?? false) {
                return "bài tập"
            }
            return "bình thường"

        case "bh":
            let insurancePrev: Set<String> = ["mua", "dong", "the", "so", "tien", "goi", "ben", "co", "phi"]
            let insuranceNext: Set<String> = ["y", "xa", "nhan", "xe", "suc", "that"]
            if (prevFolded.map({ insurancePrev.contains($0) }) ?? false) || (nextFolded.map({ insuranceNext.contains($0) }) ?? false) {
                return "bảo hiểm"
            }
            let whenNext: Set<String> = ["moi", "thi", "ve", "xong", "di", "co", "het", "nua", "ra", "den", "toi"]
            let whenPrev: Set<String> = ["den", "toi", "khi", "tu", "khong", "ko", "k", "chua"]
            if (nextFolded.map({ whenNext.contains($0) }) ?? false) || (prevFolded.map({ whenPrev.contains($0) }) ?? false) {
                return "bao giờ"
            }
            return "bây giờ"

        case "dc":
            let addressPrev: Set<String> = ["gui", "xin", "cho", "nhap", "ghi", "dung", "sai", "tim", "xem", "cap", "doi"]
            let addressNext: Set<String> = ["nha", "cong", "van", "giao", "nhan", "mail", "email", "ip", "moi", "cu", "nay"]
            if (prevFolded.map({ addressPrev.contains($0) }) ?? false) && (nextFolded.map({ addressNext.contains($0) }) ?? false) {
                return "địa chỉ"
            }
            if nextFolded == "nha" || nextFolded == "giao" || nextFolded == "email" || nextFolded == "mail" {
                return "địa chỉ"
            }
            return "được"

        case "ck":
            let husbandCues: Set<String> = ["vo", "vk", "hai", "ong", "nha", "lay", "yeu", "nho", "cua", "con"]
            if (prevFolded.map({ husbandCues.contains($0) }) ?? false) || (nextFolded.map({ husbandCues.contains($0) }) ?? false) {
                return "chồng"
            }
            let transferCues: Set<String> = [
                "tien", "stk", "ngan", "hang", "thanh", "toan", "da", "vua", "moi", "se", "can", "nho",
                "nhan", "ngay", "luon", "nhe", "nha", "roi", "chua", "xong", "qua", "sang", "vao", "cho", "bill",
            ]
            if (prevFolded.map({ transferCues.contains($0) }) ?? false) || (nextFolded.map({ transferCues.contains($0) }) ?? false) {
                return "chuyển khoản"
            }
            return "chuyển khoản"

        case "bn":
            let howMuchPrev: Set<String> = ["het", "gia", "mat", "la", "tam", "khoang", "con", "co", "duoc", "dc", "bao", "tong"]
            let howMuchNext: Set<String> = ["tien", "lau", "nguoi", "ngay", "phut", "gio", "tuoi", "cai", "chiec", "phan", "tram", "vay", "nhi", "a"]
            if (prevFolded.map({ howMuchPrev.contains($0) }) ?? false) || (nextFolded.map({ howMuchNext.contains($0) }) ?? false) {
                return "bao nhiêu"
            }
            return "bạn"

        case "kh":
            let customerPrev: Set<String> = ["ben", "gui", "cho", "cua", "voi", "gap", "goi", "cham", "ho", "tu", "nhieu", "cac", "mot"]
            let customerNext: Set<String> = ["hang", "moi", "cu", "vip", "yeu", "hoi", "mua", "dat", "phan", "bao"]
            if (prevFolded.map({ customerPrev.contains($0) }) ?? false) || (nextFolded.map({ customerNext.contains($0) }) ?? false) {
                return "khách hàng"
            }
            return "không"

        case "mk":
            let passwordPrev: Set<String> = ["nhap", "doi", "quen", "gui", "cho", "sai", "dung", "wifi", "tai", "may", "khoa"]
            let passwordNext: Set<String> = ["wifi", "la", "moi", "cu", "sai", "dung", "nhe", "nha"]
            if (prevFolded.map({ passwordPrev.contains($0) }) ?? false) || (nextFolded.map({ passwordNext.contains($0) }) ?? false) {
                return "mật khẩu"
            }
            return "mình"

        case "nv":
            let staffPrev: Set<String> = ["cac", "mot", "doi", "ban", "tuyen", "lam", "cua", "cho", "anh", "chi", "em"]
            let staffNext: Set<String> = ["moi", "cu", "van", "kinh", "ban", "ky", "cong", "ty"]
            if (prevFolded.map({ staffPrev.contains($0) }) ?? false) || (nextFolded.map({ staffNext.contains($0) }) ?? false) {
                return "nhân viên"
            }
            return "như vậy"

        case "tr":
            let beforeNext: Set<String> = ["nha", "mat", "kia", "do", "khi", "ngay", "sau", "het", "tien", "nhe", "nha", "di"]
            if nextFolded.map({ beforeNext.contains($0) }) ?? false {
                return "trước"
            }
            return nil

        case "h":
            guard hasViNeighbor else { return nil }
            return "giờ"

        case "e":
            guard options.expandContextualPronouns, hasViNeighbor else { return nil }
            return "em"

        case "a":
            guard options.expandContextualPronouns, hasViNeighbor else { return nil }
            return "anh"

        case "c":
            guard options.expandContextualPronouns, hasViNeighbor else { return nil }
            return "chị"

        case "vs":
            guard hasViNeighbor else { return nil }
            return "với"

        case "v":
            guard hasViNeighbor else { return nil }
            return "vậy"

        case "s":
            guard hasViNeighbor else { return nil }
            let saoPrev: Set<String> = ["lam", "tai", "vi", "co", "ra", "the", "khong", "ko", "k", "chang"]
            let saoNext: Set<String> = ["the", "vay", "zay", "z", "roi", "khong", "ko", "k", "ma", "lai", "duoc", "dc", "nhi", "ta"]
            if (prevFolded.map({ saoPrev.contains($0) }) ?? false) || (nextFolded.map({ saoNext.contains($0) }) ?? false) {
                return "sao"
            }
            return nil

        case "r":
            guard hasViNeighbor else { return nil }
            return "rồi"

        case "j":
            guard hasViNeighbor || prevFolded == nil else { return nil }
            return "gì"

        case "z":
            guard hasViNeighbor else { return nil }
            return "vậy"

        case "cn":
            let scheduleCues: Set<String> = ["thu", "ngay", "tuan", "sang", "chieu", "toi", "cuoi", "hen", "hop", "di", "nghi", "nay", "sau", "truoc"]
            if (prevFolded.map({ scheduleCues.contains($0) }) ?? false) || (nextFolded.map({ scheduleCues.contains($0) }) ?? false) {
                return "chủ nhật"
            }
            return nil

        case "t2", "t3", "t4", "t5", "t6", "t7":
            if prevFolded == "thu" { return nil }
            let scheduleCues: Set<String> = ["ngay", "tuan", "sang", "chieu", "toi", "hen", "hop", "di", "lam", "hoc", "nay", "sau", "truoc", "den", "tu", "vao", "luc"]
            if (prevFolded.map({ scheduleCues.contains($0) }) ?? false) || (nextFolded.map({ scheduleCues.contains($0) }) ?? false) {
                return "thứ \(lower.dropFirst())"
            }
            return nil

        default:
            return nil
        }
    }

    private static func isVietnameseCue(_ word: String?) -> Bool {
        guard let word, !word.isEmpty else { return false }
        // Any Vietnamese diacritic immediately confirms Vietnamese context.
        for scalar in word.unicodeScalars where scalar.value > 127 {
            return true
        }
        let folded = TextConverter.stripVietnameseAccents(word)
        if directMap[folded] != nil { return true }
        return commonVietnameseContextWords.contains(folded)
    }

    private static let commonVietnameseContextWords: Set<String> = [
        "anh", "chi", "em", "minh", "toi", "ban", "cau", "ong", "ba", "con", "nha",
        "khong", "chua", "roi", "dang", "se", "da", "cung", "rat", "qua", "lam", "di",
        "ve", "an", "uong", "ngu", "hoc", "hop", "gui", "xem", "giup", "nho", "cho",
        "voi", "cua", "nay", "kia", "do", "day", "nhe", "nha", "oi", "nhi",
        "sao", "dau", "gi", "ai", "may", "bao", "nhieu", "hom", "mai", "sang", "chieu", "toi",
        "tuan", "thang", "nam", "gio", "phut", "tien", "hang", "don", "cong", "viec",
        "thay", "biet", "muon", "can", "phai", "nen", "duoc", "the", "vay", "nhung",
    ]

    // MARK: - Direct Unambiguous Teencode Lexicon

    private static let directMap: [String: String] = [
        // Negations & core chat particles
        "k": "không", "ko": "không", "khg": "không", "khum": "không", "hok": "không",
        "hem": "không", "hông": "không", "hong": "không", "hk": "không", "k0": "không",
        "khôg": "không", "khog": "không", "kô": "không",
        "đc": "được", "đx": "được", "dx": "được",
        "cx": "cũng", "cg": "cũng", "cũg": "cũng", "cug": "cũng",
        "rùi": "rồi", "rui": "rồi", "ròi": "rồi", "roài": "rồi",
        "lun": "luôn", "luon": "luôn",
        "mún": "muốn", "mun": "muốn",
        "pùn": "buồn",
        "bik": "biết", "bít": "biết", "biếc": "biết", "bit": "biết",
        "đg": "đang", "đag": "đang", "dag": "đang",
        "nhìu": "nhiều", "nhiu": "nhiều", "nhìeu": "nhiều",
        "nhg": "nhưng", "nhưg": "nhưng", "nhug": "nhưng",
        "zậy": "vậy", "zay": "vậy", "dzậy": "vậy",
        "zui": "vui", "dzui": "vui",
        "zề": "về", "dzề": "về", "zìa": "về",
        "zới": "với", "dzới": "với",
        "zô": "vô", "dzô": "vô",
        "zì": "gì", "dzì": "gì", "gj": "gì",
        "lmj": "làm gì", "lg": "làm gì",
        "ntn": "như thế nào", "tn": "tin nhắn", "nt": "nhắn tin",
        "mik": "mình", "mìh": "mình", "mjh": "mình", "mjnh": "mình", "mìn": "mình",
        "ng": "người", "ngta": "người ta", "nta": "người ta",
        "mng": "mọi người", "mn": "mọi người", "m.n": "mọi người",
        "cv": "công việc", "cty": "công ty", "ct": "công ty",
        "đt": "điện thoại", "dt": "điện thoại", "sđt": "số điện thoại", "sdt": "số điện thoại",
        "tks": "cảm ơn", "ths": "cảm ơn", "tkx": "cảm ơn", "camon": "cảm ơn",
        "xl": "xin lỗi", "sry": "xin lỗi",
        "sd": "sử dụng", "sp": "sản phẩm", "sl": "số lượng",
        "gd": "gia đình", "gđ": "gia đình",
        "tgian": "thời gian", "tg": "thời gian",
        "hqua": "hôm qua", "hnay": "hôm nay", "nmai": "ngày mai",
        "vk": "vợ", "ny": "người yêu", "nyc": "người yêu cũ", "nym": "người yêu mới",
        "iu": "yêu", "yew": "yêu",
        "thik": "thích", "thix": "thích", "thík": "thích",
        "fải": "phải", "pải": "phải",
        "wá": "quá", "qá": "quá", "quớ": "quá",
        "wên": "quên", "qên": "quên",
        "đj": "đi", "đy": "đi",
        "thui": "thôi", "hoy": "thôi", "thoy": "thôi",
        "kó": "có", "kái": "cái", "kủa": "của", "kũng": "cũng",
        "chx": "chưa", "chưaa": "chưa",
        "đb": "đặc biệt", "đbiệt": "đặc biệt",
        "bth": "bình thường", "bthg": "bình thường",
        "qtam": "quan tâm", "qtrong": "quan trọng",
        "tbinh": "trung bình", "tt": "thông tin",
        "bnhiu": "bao nhiêu", "bnh": "bao nhiêu", "bnheu": "bao nhiêu",
        "lm": "làm", "ns": "nói", "nc": "nói chuyện", "nch": "nói chuyện",
        "ngủm": "ngủ", "chj": "chị", "chs": "chơi",
        "đh": "đại học", "sv": "sinh viên", "hs": "học sinh",
        "gv": "giáo viên", "bs": "bác sĩ", "bv": "bệnh viện",
        "tp": "thành phố", "hn": "Hà Nội", "sg": "Sài Gòn", "hcm": "TP. Hồ Chí Minh",
        "cmnd": "CCCD", "stk": "số tài khoản", "mst": "mã số thuế",
        "kb": "kết bạn", "ib": "nhắn tin riêng", "cmt": "bình luận",
        "rep": "trả lời",
        "tđn": "thế nào", "cgai": "con gái", "ctrai": "con trai",
        "xih": "xinh", "xjnh": "xinh",
        "nhah": "nhanh",
        "trc": "trước",
        "đou": "đâu", "đêy": "đây",
        "nèo": "nào",
        "ukm": "ừm", "uh": "ừ", "uhm": "ừm", "ừk": "ừ",
        "ạk": "ạ", "ak": "ạ",
    ]

    // MARK: - Expressive Elongation Collapse

    private static func collapseElongation(_ lower: String) -> String? {
        guard lower.utf8.count >= 3 else { return nil }
        // Fast zero-allocation pre-scan: skip ~99.5% of normal words with no repeated adjacent char
        // and no non-ASCII char followed by an ASCII char (like `quáaaaa`).
        var mayHaveElongation = false
        var scanIdx = lower.startIndex
        var prevChar = lower[scanIdx]
        scanIdx = lower.index(after: scanIdx)
        while scanIdx < lower.endIndex {
            let curr = lower[scanIdx]
            if curr == prevChar || (!prevChar.isASCII && curr.isASCII) {
                mayHaveElongation = true
                break
            }
            prevChar = curr
            scanIdx = lower.index(after: scanIdx)
        }
        guard mayHaveElongation else { return nil }

        let chars = Array(lower)
        guard chars.count >= 3 else { return nil }
        var collapsed: [Character] = []
        collapsed.reserveCapacity(chars.count)
        var changed = false
        var idx = 0
        while idx < chars.count {
            let ch = chars[idx]
            var runEnd = idx + 1
            while runEnd < chars.count && chars[runEnd] == ch {
                runEnd += 1
            }
            // Also collapse trailing plain-base elongations after an accented vowel (`quáaaaa` -> `quá`, `nhéeee` -> `nhé`).
            if runEnd == idx + 1, ch.unicodeScalars.contains(where: { $0.value > 127 }) {
                let chBase = Spelling.lookupKey(String(ch))
                if chBase.count == 1, let baseChar = chBase.first {
                    var plainEnd = runEnd
                    while plainEnd < chars.count && chars[plainEnd] == baseChar {
                        plainEnd += 1
                    }
                    if plainEnd - runEnd >= 2 {
                        collapsed.append(ch)
                        changed = true
                        idx = plainEnd
                        continue
                    }
                }
            }
            let runLen = runEnd - idx
            if runLen >= 3 {
                collapsed.append(ch)
                changed = true
            } else if runLen == 2 {
                // Keep valid double-o in `xoong`, `boong`, `soong`; collapse trailing doubled vowels/consonants
                // only when the whole word isn't already a valid Vietnamese syllable.
                if ch == "o" && idx > 0 && runEnd < chars.count {
                    collapsed.append(ch)
                    collapsed.append(ch)
                } else if !Spelling.isValidVietnameseSyllable(lower) && runEnd == chars.count {
                    collapsed.append(ch)
                    changed = true
                } else {
                    collapsed.append(ch)
                    collapsed.append(ch)
                }
            } else {
                collapsed.append(ch)
            }
            idx = runEnd
        }
        guard changed else { return nil }
        return String(collapsed)
    }

    // MARK: - Orthography-Verified Morphological Rules

    private static func decodeMorphology(_ lower: String) -> String? {
        guard lower.count >= 2, lower.count <= 10 else { return nil }

        var candidates: [String] = []

        // Rule 1: `f` onset -> `ph` (`fải` -> `phải`, `fòng` -> `phòng`, `fát` -> `phát`)
        if lower.hasPrefix("f") {
            candidates.append("ph" + lower.dropFirst())
        }

        // Rule 2: `w` onset -> `qu` (`wá` -> `quá`, `wên` -> `quên`, `wán` -> `quán`)
        if lower.hasPrefix("w") {
            candidates.append("qu" + lower.dropFirst())
        }

        // Rule 3: `j` vowel substitution -> `i` (`đj` -> `đi`, `tjm` -> `tìm`, `mjnh` -> `mình`)
        if lower.contains("j") {
            candidates.append(String(lower.map { $0 == "j" ? "i" : $0 }))
        }

        // Rule 4: `h` coda -> `nh` (`mìh` -> `mình`, `tìh` -> `tình`, `nhah` -> `nhanh`, `thàh` -> `thành`)
        if lower.hasSuffix("h"), !lower.hasSuffix("nh"), !lower.hasSuffix("ch"), !lower.hasSuffix("th"), !lower.hasSuffix("kh"), !lower.hasSuffix("gh"), !lower.hasSuffix("ph") {
            candidates.append(String(lower.dropLast()) + "nh")
        }

        // Rule 5: `k` coda -> `ch` (`thik` -> `thích`, `sạk` -> `sạch`, `lịk` -> `lịch`, `cák` -> `cách`)
        if lower.hasSuffix("k") {
            candidates.append(String(lower.dropLast()) + "ch")
        }

        // Rule 6: `g` coda -> `ng` (`đag` -> `đang`, `nhưg` -> `nhưng`, `ság` -> `sáng`, `đúg` -> `đúng`)
        if lower.hasSuffix("g"), !lower.hasSuffix("ng") {
            candidates.append(String(lower.dropLast()) + "ng")
        }

        // Rule 7: `k` onset before non-front vowel -> `c` (`kó` -> `có`, `kủa` -> `của`, `kác` -> `các`)
        if lower.hasPrefix("k"), lower.count >= 2 {
            let second = lower[lower.index(after: lower.startIndex)]
            let foldedSecond = TextConverter.stripVietnameseAccents(String(second))
            if foldedSecond != "e" && foldedSecond != "i" && foldedSecond != "y" && foldedSecond != "h" {
                candidates.append("c" + lower.dropFirst())
            }
        }

        // Accept the first candidate that forms a valid Vietnamese syllable AND contains a Vietnamese diacritic
        // or starts/ends with an unmistakable Vietnamese teencode pattern (avoiding accidental English distortion).
        for candidate in candidates {
            if Spelling.isValidVietnameseSyllable(candidate) {
                let hasAccent = candidate.unicodeScalars.contains { $0.value > 127 }
                if hasAccent || lower.hasPrefix("f") && candidate.hasPrefix("ph") && lower.count <= 5 {
                    return candidate
                }
                // Allow unaccented morphological fixes only for clear Vietnamese endings (`nhah` -> `nhanh`, `xah` -> `xanh`, `đag` -> `đang`)
                if lower.hasSuffix("h") && candidate.hasSuffix("nh") && !commonEnglishKeepSet.contains(lower) {
                    return candidate
                }
            }
        }
        return nil
    }

    private static let commonEnglishKeepSet: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "have", "will", "your",
        "work", "file", "code", "test", "push", "pull", "main", "path", "flag", "blog",
        "link", "disk", "task", "desk", "mask", "risk", "bank", "rank", "sync", "ping",
        "bug", "log", "tag", "bag", "big", "dog", "fog", "dig", "gig", "leg", "peg",
        "app", "api", "url", "sql", "ssh", "git", "npm", "mac", "ios", "dev", "ops",
        "ok", "okay", "hi", "hey", "bye", "yes", "no", "wow", "lol", "omg", "bro",
        "fix", "run", "set", "get", "put", "add", "new", "old", "now", "how", "why",
        "who", "what", "when", "where", "which", "then", "than", "also", "just", "only",
        "like", "love", "good", "best", "fast", "slow", "high", "low", "true", "false",
        "null", "void", "func", "let", "var", "const", "class", "struct", "enum", "import",
        "return", "switch", "case", "guard", "defer", "async", "await", "throw", "catch",
        "print", "debug", "build", "check", "start", "stop", "open", "close", "save", "load",
        "send", "read", "write", "copy", "paste", "undo", "redo", "find", "next", "back",
        "home", "page", "menu", "view", "list", "item", "data", "info", "help", "note",
        "chat", "mail", "call", "meet", "zoom", "team", "plan", "goal", "done", "todo",
        "cash", "card", "shop", "sale", "deal", "free", "paid", "bill", "cost", "rate",
        "fish", "dish", "wish", "wash", "push", "rush", "bush", "hash", "dash", "rash",
        "math", "bath", "path", "both", "with", "yeah", "blah", "oh", "ah", "eh", "uh",
        "book", "look", "took", "cook", "hook", "week", "seek", "peek", "back", "pack",
        "hack", "jack", "lack", "rack", "sack", "tack", "lock", "mock", "rock", "sock",
        "dock", "pick", "kick", "sick", "tick", "wick", "duck", "luck", "suck", "tuck",
        "dark", "mark", "park", "bark", "fork", "pork", "work", "cork", "pink", "sink",
        "wink", "tank", "rank", "bank", "junk", "punk", "funk", "milk", "silk", "bulk",
        "flag", "drag", "brag", "snag", "stag", "plug", "slug", "drug", "frog", "smog",
        "blog", "clog", "flog", "twig", "swig", "brig", "king", "ring", "sing", "wing",
    ]

    // MARK: - Case Preservation

    private static func applyCase(_ replacement: String, matching source: String) -> String {
        guard !source.isEmpty else { return replacement }
        // If replacement already starts with an uppercase proper noun (e.g. `Hà Nội`, `TP. Hồ Chí Minh`, `CCCD`),
        // only uppercase everything when source is ALL CAPS.
        let replacementHasProperCase = replacement.first?.isUppercase == true
        let isAllUpper = source.count > 1 && source == TextConverter.uppercaseVietnamese(source)
            && source != TextConverter.lowercaseVietnamese(source)
        if isAllUpper {
            return TextConverter.uppercaseVietnamese(replacement)
        }
        if replacementHasProperCase {
            return replacement
        }
        if let first = source.first, first.isUppercase {
            let head = TextConverter.uppercaseVietnamese(String(replacement.prefix(1)))
            return head + replacement.dropFirst()
        }
        return replacement
    }
}
