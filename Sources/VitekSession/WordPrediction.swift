import VitekEngine

public struct WordCandidate: Sendable, Equatable {
    public enum Source: String, Sendable { case dictionary, phrase, identifier, keyword, system, emoji, calculation, correction }
    public let text: String
    public let source: Source
    public let score: Int
    public let appendsSpace: Bool
    /// When set, accepting this candidate replaces this many UTF-16 code units immediately before
    /// the caret (used for inline `=expr` calculator results, `:emoji` shortcodes, and homophone fixes).
    public let replacementUTF16Length: Int?
    /// Exact text expected immediately before the caret when `replacementUTF16Length` is used,
    /// allowing hosts to verify context before replacing.
    public let expectedReplacedSuffix: String?
    public var insertion: String { text + (appendsSpace ? " " : "") }

    public init(
        text: String,
        source: Source,
        score: Int,
        appendsSpace: Bool,
        replacementUTF16Length: Int? = nil,
        expectedReplacedSuffix: String? = nil
    ) {
        self.text = text
        self.source = source
        self.score = score
        self.appendsSpace = appendsSpace
        self.replacementUTF16Length = replacementUTF16Length
        self.expectedReplacedSuffix = expectedReplacedSuffix
    }
}

/// Non-intrusive Vietnamese homophone and common spelling suggestions (2-word and 3-word phrases).
/// Every entry is project-authored from standard Vietnamese orthography (SOURCES.md compliant).
public enum HomophoneHints {
    public static let allPairs: [String: String] = pairs

    private static let pairs: [String: String] = [
        "sử lý": "xử lý",
        "xúc tích": "súc tích",
        "bổ xung": "bổ sung",
        "chính sác": "chính xác",
        "sác suất": "xác suất",
        "xác xuất": "xác suất",
        "sát xuất": "xác suất",
        "sát nhập": "sáp nhập",
        "xác nhập": "sáp nhập",
        "suất sắc": "xuất sắc",
        "xơ suất": "sơ suất",
        "sơ xuất": "sơ suất",
        "kết suất": "kết xuất",
        "xắp xếp": "sắp xếp",
        "sắp sếp": "sắp xếp",
        "xắp sếp": "sắp xếp",
        "sáng lạng": "sáng lạn",
        "xán lạng": "sáng lạn",
        "suôn sẽ": "suôn sẻ",
        "xôn sao": "xôn xao",
        "xung sướng": "sung sướng",
        "cọ sát": "cọ xát",
        "súc phạm": "xúc phạm",
        "đường xá": "đường sá",
        "sứng đáng": "xứng đáng",
        "chia sẽ": "chia sẻ",
        "sây dựng": "xây dựng",
        "kiểm xuát": "kiểm soát",
        "sản suát": "sản xuất",
        "sản suất": "sản xuất",
        "xuất xắc": "xuất sắc",
        "xắc xảo": "sắc sảo",
        "sắc sỡ": "sặc sỡ",
        "xử dụng": "sử dụng",
        "xự kiện": "sự kiện",
        "xuất xỉ": "xấp xỉ",
        "sắp xỉ": "xấp xỉ",
        "sâm phạm": "xâm phạm",
        "sâm nhập": "xâm nhập",
        "sát sảo": "sắc sảo",
        "xâu sắc": "sâu sắc",
        "xâu xa": "sâu xa",
        "sương xáo": "xương sáo",
        "xôi nổi": "sôi nổi",
        "sao xuyến": "xao xuyến",
        "sao lãng": "xao lãng",
        "xẵn sàng": "sẵn sàng",
        "xở thích": "sở thích",
        "xở hữu": "sở hữu",
        "xạch sẽ": "sạch sẽ",
        "sạch xẽ": "sạch sẽ",
        "xáng tạo": "sáng tạo",
        "xáng suốt": "sáng suốt",
        "sơ xài": "sơ sài",
        "xơ sài": "sơ sài",
        "xem xet": "xem xét",
        "xem sét": "xem xét",
        "xửa chữa": "sửa chữa",
        "xửa đổi": "sửa đổi",
        "xuốt ngày": "suốt ngày",
        "bức xức": "bức xúc",
        "bức súc": "bức xúc",
        "cảm súc": "cảm xúc",
        "sinh xôi": "sinh sôi",
        "sổ xố": "xổ số",
        "sổ số": "xổ số",
        "xắc suất": "xác suất",
        "xức khỏe": "sức khỏe",
        "số xánh": "so sánh",
        "so xánh": "so sánh",
        "sếp hạng": "xếp hạng",
        "xay sát": "xây xát",
        "hồ xơ": "hồ sơ",
        "kỹ xư": "kỹ sư",
        "bác xĩ": "bác sĩ",
        "lịch xự": "lịch sự",
        "công xở": "công sở",
        "nhân xự": "nhân sự",
        "chính xách": "chính sách",
        "ngân xách": "ngân sách",
        "xả hội": "xã hội",
        "xổ tay": "sổ tay",
        "xản phẩm": "sản phẩm",
        "xuốt đời": "suốt đời",
        "mục xở": "mục sở",
        "xắp tới": "sắp tới",
        "tối xầm": "tối sầm",
        "màu xắc": "màu sắc",
        "hiệu xuất": "hiệu suất",
        "năng xuất": "năng suất",
        "tần xuất": "tần suất",
        "sét xử": "xét xử",
        "sét nghiệm": "xét nghiệm",
        "đề suất": "đề xuất",
        "phát xình": "phát sinh",
        "tương sứng": "tương xứng",
        "xuất sưởng": "xuất xưởng",
        "xao nhãng": "sao nhãng",
        "tựu chung": "tựu trung",
        "vô hình chung": "vô hình trung",
        "chường hợp": "trường hợp",
        "chau chuốt": "trau chuốt",
        "trí mạng": "chí mạng",
        "chuyền thuyết": "truyền thuyết",
        "chậm chễ": "chậm trễ",
        "chăn trở": "trăn trở",
        "trăn chối": "trăn trối",
        "chau dồi": "trau dồi",
        "trỉnh sửa": "chỉnh sửa",
        "truẩn bị": "chuẩn bị",
        "trân chọng": "trân trọng",
        "chân trọng": "trân trọng",
        "chách nhiệm": "trách nhiệm",
        "chương chình": "chương trình",
        "trương trình": "chương trình",
        "chiển khai": "triển khai",
        "chực tiếp": "trực tiếp",
        "chực tuyến": "trực tuyến",
        "chuyền tải": "truyền tải",
        "chuyền thông": "truyền thông",
        "trất lượng": "chất lượng",
        "trính tả": "chính tả",
        "trính xác": "chính xác",
        "trân thành": "chân thành",
        "trọn lựa": "chọn lựa",
        "trăm sóc": "chăm sóc",
        "trủ động": "chủ động",
        "trủ đề": "chủ đề",
        "trứng minh": "chứng minh",
        "chắc trắn": "chắc chắn",
        "trắc chắn": "chắc chắn",
        "tập chung": "tập trung",
        "chung tâm": "trung tâm",
        "chung thực": "trung thực",
        "chung thành": "trung thành",
        "chung bình": "trung bình",
        "tình chạng": "tình trạng",
        "hiện chạng": "hiện trạng",
        "chạng thái": "trạng thái",
        "chì hoãn": "trì hoãn",
        "phát chiển": "phát triển",
        "hỗ chợ": "hỗ trợ",
        "bổ chợ": "bổ trợ",
        "cạnh chanh": "cạnh tranh",
        "triết khấu": "chiết khấu",
        "chao đổi": "trao đổi",
        "chải nghiệm": "trải nghiệm",
        "chanh luận": "tranh luận",
        "chiệu chứng": "triệu chứng",
        "chở ngại": "trở ngại",
        "dành giật": "giành giật",
        "giành dụm": "dành dụm",
        "dành mạch": "rành mạch",
        "dục dịch": "rục rịch",
        "dục dã": "giục giã",
        "dải quyết": "giải quyết",
        "giữ liệu": "dữ liệu",
        "giự án": "dự án",
        "diao diện": "giao diện",
        "diao tiếp": "giao tiếp",
        "diao hàng": "giao hàng",
        "diảm giá": "giảm giá",
        "diải thích": "giải thích",
        "diải pháp": "giải pháp",
        "dàng buộc": "ràng buộc",
        "giàng buộc": "ràng buộc",
        "dõ dàng": "rõ ràng",
        "rõ dàng": "rõ ràng",
        "dút kinh nghiệm": "rút kinh nghiệm",
        "rành riêng": "dành riêng",
        "giành riêng": "dành riêng",
        "dành giải": "giành giải",
        "rủi do": "rủi ro",
        "dủi ro": "rủi ro",
        "dắc rối": "rắc rối",
        "giắc rối": "rắc rối",
        "gióng nhau": "giống nhau",
        "dống nhau": "giống nhau",
        "rễ ràng": "dễ dàng",
        "dễ rạng": "dễ dàng",
        "giá chị": "giá trị",
        "dá trị": "giá trị",
        "dám sát": "giám sát",
        "rám sát": "giám sát",
        "diúp đỡ": "giúp đỡ",
        "dữ gìn": "giữ gìn",
        "dữ vững": "giữ vững",
        "giớ thiệu": "giới thiệu",
        "dới thiệu": "giới thiệu",
        "dới hạn": "giới hạn",
        "diảm thiểu": "giảm thiểu",
        "chỉnh chu": "chỉn chu",
        "dư giả": "dư dả",
        "phát triễn": "phát triển",
        "lổi chính tả": "lỗi chính tả",
        "lổi kỹ thuật": "lỗi kỹ thuật",
        "lổi hệ thống": "lỗi hệ thống",
        "sữa lỗi": "sửa lỗi",
        "sửa chửa": "sửa chữa",
        "sữa chữa": "sửa chữa",
        "sữa đổi": "sửa đổi",
        "sữa sang": "sửa sang",
        "hổ trợ": "hỗ trợ",
        "mã hoã": "mã hóa",
        "dữ liểu": "dữ liệu",
        "tổ chửc": "tổ chức",
        "biểu diển": "biểu diễn",
        "diển đàn": "diễn đàn",
        "diển ra": "diễn ra",
        "miển phí": "miễn phí",
        "hướng dẩn": "hướng dẫn",
        "nổ lực": "nỗ lực",
        "dẩn dắt": "dẫn dắt",
        "rỏ ràng": "rõ ràng",
        "rỏ rệt": "rõ rệt",
        "sẳn sàng": "sẵn sàng",
        "đãm bảo": "đảm bảo",
        "mẩu mã": "mẫu mã",
        "mẫu mả": "mẫu mã",
        "cải cãch": "cải cách",
        "tìm hiễu": "tìm hiểu",
        "hiễu rõ": "hiểu rõ",
        "cảm nghiể": "cảm nghĩ",
        "suy nghiể": "suy nghĩ",
        "cơ sỡ": "cơ sở",
        "vững chải": "vững chãi",
        "rãnh rỗi": "rảnh rỗi",
        "lảng phí": "lãng phí",
        "khão sát": "khảo sát",
        "kỷ lưỡng": "kỹ lưỡng",
        "kỷ thuật": "kỹ thuật",
        "kỷ năng": "kỹ năng",
        "kỹ niệm": "kỷ niệm",
        "kỹ luật": "kỷ luật",
        "mỷ phẩm": "mỹ phẩm",
        "mỷ thuật": "mỹ thuật",
        "mổi ngày": "mỗi ngày",
        "tỉ mĩ": "tỉ mỉ",
        "tỷ mĩ": "tỉ mỉ",
        "bồi dưởng": "bồi dưỡng",
        "dinh dưởng": "dinh dưỡng",
        "ảnh hưỡng": "ảnh hưởng",
        "kiễm tra": "kiểm tra",
        "kiểm soat": "kiểm soát",
        "tiểu chuẩn": "tiêu chuẩn",
        "nhắc nhỡ": "nhắc nhở",
        "chỉ dẩn": "chỉ dẫn",
        "cũng cố": "củng cố",
        "bài bãn": "bài bản",
        "quãn lý": "quản lý",
        "lể phép": "lễ phép",
        "lịch lảm": "lịch lãm",
        "chuẩn đoán": "chẩn đoán",
        "lãng mạng": "lãng mạn",
        "khắc khe": "khắt khe",
        "đọc giả": "độc giả",
        "nghiêm ngặc": "nghiêm ngặt",
        "thăm quan": "tham quan",
        "bàn hoàng": "bàng hoàng",
        "bắc buộc": "bắt buộc",
        "bắt buột": "bắt buộc",
        "ràng buột": "ràng buộc",
        "cần thiếc": "cần thiết",
        "kiểm sót": "kiểm soát",
        "suy sét": "suy xét",
        "lựa chon": "lựa chọn",
        "hoàn tấc": "hoàn tất",
        "nhận sét": "nhận xét",
        "lăng lực": "năng lực",
        "nỗn lộn": "lộn xộn",
        "lội dung": "nội dung",
        "nưu ý": "lưu ý",
        "niên hệ": "liên hệ",
        "lâng cấp": "nâng cấp",
        "đặt biệt": "đặc biệt",
        "đặc biệc": "đặc biệt",
        "khác biệc": "khác biệt",
        "phân biệc": "phân biệt",
        "tuyệc vời": "tuyệt vời",
        "kết thút": "kết thúc",
        "tiếp tụt": "tiếp tục",
        "mụt tiêu": "mục tiêu",
        "mụt lục": "mục lục",
        "công việt": "công việc",
        "chất lượn": "chất lượng",
        "số lượn": "số lượng",
        "bạn đoc": "bạn đọc",
        "mạnh mẻ": "mạnh mẽ",
        "rộng rải": "rộng rãi",
        "gần gủi": "gần gũi",
        "củ kỹ": "cũ kỹ",
        "cũ kỷ": "cũ kỹ",
        "dể hiểu": "dễ hiểu",
        "dể dàng": "dễ dàng",
        "ngắn gộn": "ngắn gọn",
        "đầy đũ": "đầy đủ",
        "khác hẵn": "khác hẳn",
        "hẵn hoi": "hẳn hoi",
        "rất sẳn": "rất sẵn",
        "giường như": "dường như",
        "bởi zậy": "bởi vậy",
        "sử phạt": "xử phạt",
        "chở lại": "trở lại",
        "chải qua": "trải qua",
        "kiến chúc": "kiến trúc",
        "khẩn chương": "khẩn trương",
        "khẳn định": "khẳng định",
        "khẳng đinh": "khẳng định",
        "khắt phục": "khắc phục",
        "vững trắc": "vững chắc",
        "bằng trứng": "bằng chứng",
        "giấu hiệu": "dấu hiệu",
        "gộn gàng": "gọn gàng",
        "chừ phi": "trừ phi",
    ]

    /// Returns a replacement candidate when the trailing 3-word or 2-word phrase in `text`
    /// (with or without a single trailing space) matches a common Vietnamese homophone/spelling error.
    public static func match(in text: String) -> (correction: String, utf16Length: Int, trailingSpace: Bool, matchedSuffix: String)? {
        guard !text.isEmpty else { return nil }
        let trailingSpace = text.hasSuffix(" ")
        let core = trailingSpace ? text.dropLast() : text[...]
        guard let lastChar = core.last, lastChar.isLetter else { return nil }

        // Collect up to 3 trailing letter-only words separated by single spaces.
        var wordStarts: [Substring.Index] = []
        var cursor = core.endIndex
        for k in 0..<3 {
            var wStart = cursor
            while wStart > core.startIndex {
                let prev = core.index(before: wStart)
                if core[prev].isLetter { wStart = prev } else { break }
            }
            guard wStart < cursor else { break }
            wordStarts.append(wStart)
            if k < 2 {
                guard wStart > core.startIndex else { break }
                let spaceIdx = core.index(before: wStart)
                guard core[spaceIdx] == " " else { break }
                cursor = spaceIdx
            }
        }
        guard wordStarts.count >= 2 else { return nil }

        // Try 3-word match first (fixes `vô hình chung`, `lổi chính tả`, `dút kinh nghiệm`, etc.),
        // then fall back to 2-word match.
        for take in stride(from: wordStarts.count, through: 2, by: -1) {
            let start = wordStarts[take - 1]
            // Require a true word boundary before the first word of the matched phrase.
            if start > core.startIndex {
                let before = core[core.index(before: start)]
                if before.isLetter || before.isNumber { continue }
            }
            let sliceStr = String(core[start..<core.endIndex])
            let lower = TextConverter.lowercaseVietnamese(sliceStr)
            guard let fixed = pairs[lower], fixed != lower else { continue }
            let formatted: String
            let isAllUpper = sliceStr.count > 1
                && sliceStr == TextConverter.uppercaseVietnamese(sliceStr)
                && sliceStr != lower
            if isAllUpper {
                formatted = TextConverter.uppercaseVietnamese(fixed)
            } else if let first = sliceStr.first, first.isUppercase {
                formatted = TextConverter.uppercaseVietnamese(String(fixed.prefix(1))) + fixed.dropFirst()
            } else {
                formatted = fixed
            }
            let matchedSuffix = trailingSpace ? sliceStr + " " : sliceStr
            return (formatted, matchedSuffix.utf16.count, trailingSpace, matchedSuffix)
        }
        return nil
    }

    private static let leadingPunctuation: Set<Character> = Set("([{\"'“‘«—-")
    private static let trailingPunctuation: Set<Character> = Set(",.!?;:)]}\"'”’»…")

    private struct TokenSlice {
        let raw: String
        let leading: String
        let core: String
        let trailing: String
        let eligible: Bool
    }

    private static func splitToken(_ token: String) -> TokenSlice {
        if token.contains("://") || token.contains("@") || token.contains("/") ||
           token.contains("\\") || token.contains("_") || token.contains("$") ||
           token.contains(where: { $0.isASCII && $0.isNumber }) {
            return TokenSlice(raw: token, leading: "", core: "", trailing: "", eligible: false)
        }
        var start = token.startIndex
        var end = token.endIndex
        while start < end, leadingPunctuation.contains(token[start]) {
            start = token.index(after: start)
        }
        while end > start {
            let prev = token.index(before: end)
            if trailingPunctuation.contains(token[prev]) {
                end = prev
            } else {
                break
            }
        }
        let core = token[start..<end]
        let eligible = !core.isEmpty && core.allSatisfy(\.isLetter)
        return TokenSlice(
            raw: token,
            leading: String(token[..<start]),
            core: eligible ? String(core) : "",
            trailing: String(token[end...]),
            eligible: eligible
        )
    }

    private static func preserveCase(original: String, fixed: String, lower: String) -> String {
        let isAllUpper = original.count > 1
            && original == TextConverter.uppercaseVietnamese(original)
            && original != lower
        if isAllUpper {
            return TextConverter.uppercaseVietnamese(fixed)
        }
        let origWords = original.split(separator: " ")
        let isTitleCase = origWords.count >= 2 && origWords.allSatisfy { $0.first?.isUppercase == true }
        if isTitleCase {
            return TextConverter.titleCaseVietnamese(fixed)
        }
        if let first = original.first, first.isUppercase {
            return TextConverter.uppercaseVietnamese(String(fixed.prefix(1))) + fixed.dropFirst()
        }
        return fixed
    }

    /// Scans an entire Vietnamese passage in O(N) time and corrects unambiguous 3-word and 2-word
    /// homophone/spelling errors from `HomophoneHints.allPairs`, preserving original whitespace,
    /// punctuation, URLs, emails, code identifiers, numbers, and capitalization (lower, Sentence,
    /// Title Case, ALL CAPS).
    public static func proofread(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var tokens: [TokenSlice] = []
        var spaces: [String] = []
        var i = text.startIndex
        while i < text.endIndex {
            var wsStart = i
            while wsStart < text.endIndex, !text[wsStart].isWhitespace {
                wsStart = text.index(after: wsStart)
            }
            if wsStart > i {
                tokens.append(splitToken(String(text[i..<wsStart])))
                var wsEnd = wsStart
                while wsEnd < text.endIndex, text[wsEnd].isWhitespace {
                    wsEnd = text.index(after: wsEnd)
                }
                spaces.append(String(text[wsStart..<wsEnd]))
                i = wsEnd
            } else {
                var wsEnd = i
                while wsEnd < text.endIndex, text[wsEnd].isWhitespace {
                    wsEnd = text.index(after: wsEnd)
                }
                // Leading whitespace before the first token.
                if tokens.isEmpty {
                    spaces.append(String(text[i..<wsEnd]))
                }
                i = wsEnd
            }
        }
        if tokens.isEmpty { return text }

        let hasLeadingWS = spaces.count > tokens.count
        var out = ""
        out.reserveCapacity(text.utf8.count)
        if hasLeadingWS { out.append(spaces[0]) }
        let wsOffset = hasLeadingWS ? 1 : 0

        var idx = 0
        while idx < tokens.count {
            let t0 = tokens[idx]
            // Try 3-word window first.
            if idx + 2 < tokens.count,
               t0.eligible,
               tokens[idx + 1].eligible,
               tokens[idx + 2].eligible,
               spaces[wsOffset + idx] == " ",
               spaces[wsOffset + idx + 1] == " ",
               t0.trailing.isEmpty,
               tokens[idx + 1].leading.isEmpty,
               tokens[idx + 1].trailing.isEmpty,
               tokens[idx + 2].leading.isEmpty {
                let orig = t0.core + " " + tokens[idx + 1].core + " " + tokens[idx + 2].core
                let lower = TextConverter.lowercaseVietnamese(orig)
                if let fixed = pairs[lower], fixed != lower {
                    out.append(t0.leading)
                    out.append(preserveCase(original: orig, fixed: fixed, lower: lower))
                    out.append(tokens[idx + 2].trailing)
                    out.append(spaces[wsOffset + idx + 2])
                    idx += 3
                    continue
                }
            }
            // Fall back to 2-word window.
            if idx + 1 < tokens.count,
               t0.eligible,
               tokens[idx + 1].eligible,
               spaces[wsOffset + idx] == " ",
               t0.trailing.isEmpty,
               tokens[idx + 1].leading.isEmpty {
                let orig = t0.core + " " + tokens[idx + 1].core
                let lower = TextConverter.lowercaseVietnamese(orig)
                if let fixed = pairs[lower], fixed != lower {
                    out.append(t0.leading)
                    out.append(preserveCase(original: orig, fixed: fixed, lower: lower))
                    out.append(tokens[idx + 1].trailing)
                    out.append(spaces[wsOffset + idx + 1])
                    idx += 2
                    continue
                }
            }
            out.append(t0.raw)
            out.append(spaces[wsOffset + idx])
            idx += 1
        }
        return out
    }
}

/// Local, deterministic completion. The host retains ownership of focus/caret validation.
public enum WordPrediction {
    public enum Mode: Sendable { case automatic, prose, code }
    public enum Policy: Sendable { case prose, code, suppressed }
    public static let contextLimit = 512

    public static func policy(context: String, prefix: String, mode: Mode = .automatic) -> Policy {
        guard prefix.count <= 80, Terminology.prefixLength(context: context, prefix: prefix) != nil else { return .suppressed }
        let bounded = String(context.suffix(contextLimit))
        let before = String(bounded.dropLast(prefix.count))
        return resolvePolicy(bounded: bounded[...], before: before, prefix: prefix, mode: mode)
    }

    private static func resolvePolicy(bounded: Substring, before: String, prefix: String, mode: Mode) -> Policy {
        // Do not offer a replacement for the tail of a different token or identifier.
        if let last = before.last, last.isLetter || last.isNumber || last == "_" || last == "$" { return .suppressed }
        let token = trailingNonWhitespaceToken(in: bounded) ?? ""
        if token.contains("://") || token.contains("@") || (token.hasPrefix("/") && !token.hasPrefix("//")) ||
            token.hasPrefix("./") || token.hasPrefix("../") || token.hasPrefix("~/") || token.contains("\\") {
            return .suppressed
        }
        let code = CodeCompletion.inspect(before)
        if mode == .code { return code.insideText ? .suppressed : .code }
        if mode == .automatic, code.hasCode, !code.insideText { return .code }
        // Member access is not a Vietnamese word boundary, even for an unknown receiver.
        guard before.isEmpty || before.last?.isWhitespace == true || "([{\"'“‘".contains(before.last!) else { return .suppressed }
        return .prose
    }

    public static func suggest(context: String, prefix: String, mode: Mode = .automatic,
                               domain: VocabularyDomain? = nil, lexicon: PredictionLexicon = .standard,
                               personal: PersonalFrequency? = nil,
                               systemCandidates: [String] = [],
                               shortcuts: Shortcuts? = nil,
                               rawPrefix: String? = nil,
                               limit: Int = 5,
                               completePhrases: Bool = false) -> [WordCandidate] {
        guard limit > 0 else { return [] }
        guard prefix.count <= 80, Terminology.prefixLength(context: context, prefix: prefix) != nil else { return [] }
        let bounded = context.suffix(contextLimit)

        // 1. Utility tokens (inline calculator `=45k*12`, colon emoji shortcodes `:cuoi`).
        // Never activate in explicit `.code` mode or when `prefix` doesn't match the trailing token.
        if mode != .code,
           let trailingToken = trailingNonWhitespaceToken(in: bounded),
           prefix.isEmpty || trailingToken.hasSuffix(prefix) {
            let tokenStr = String(trailingToken)
            if tokenStr.hasPrefix("="),
               let result = InlineCalculator.evaluate(tokenStr) {
                var calcCandidates = [WordCandidate(
                    text: result,
                    source: .calculation,
                    score: 2_500,
                    appendsSpace: false,
                    replacementUTF16Length: tokenStr.utf16.count,
                    expectedReplacedSuffix: tokenStr
                )]
                if limit >= 2, let spelled = VietnameseNumbers.spellOut(result), spelled.count <= 80 {
                    calcCandidates.append(WordCandidate(
                        text: spelled,
                        source: .calculation,
                        score: 2_450,
                        appendsSpace: false,
                        replacementUTF16Length: tokenStr.utf16.count,
                        expectedReplacedSuffix: tokenStr
                    ))
                }
                return calcCandidates
            }
            if tokenStr.hasPrefix(":"), !tokenStr.contains("://") {
                let emojis = EmojiSuggestions.shortcodeMatches(for: tokenStr, limit: limit)
                if !emojis.isEmpty {
                    let replaceLen = tokenStr.utf16.count
                    return emojis.enumerated().map { idx, emoji in
                        WordCandidate(
                            text: emoji,
                            source: .emoji,
                            score: 2_300 - idx,
                            appendsSpace: true,
                            replacementUTF16Length: replaceLen,
                            expectedReplacedSuffix: tokenStr
                        )
                    }
                }
            }
        }

        let beforeSub = bounded.dropLast(prefix.count)
        let before = beforeSub.isEmpty ? "" : String(beforeSub)
        let activePolicy = resolvePolicy(bounded: bounded, before: before, prefix: prefix, mode: mode)
        let candidates: [WordCandidate]
        var foldedSentenceTokens: [String] = []
        switch activePolicy {
        case .suppressed: return []
        case .code: candidates = CodeCompletion.candidates(before: before, prefix: prefix)
        case .prose:
            let previous = beforeSub.isEmpty ? [] : proseWords(beforeSub)
            foldedSentenceTokens = beforeSub.isEmpty ? [] : SemanticRanker.extractFoldedSentenceTokens(from: beforeSub, limit: 20)
            let effectiveDomain = domain ?? SemanticRanker.inferDomain(fromFoldedTokens: foldedSentenceTokens)
            let lowerPrefix = prefix.lowercased()
            let capitalise = prefix.first?.isUppercase == true
            let uppercase = prefix.count > 1 && prefix != lowerPrefix && prefix == prefix.uppercased()
            let personalMatches = personal?.matches(before: previous, prefix: prefix, limit: limit) ?? []
            let local = lexicon.matches(
                before: previous,
                prefix: prefix,
                domain: effectiveDomain,
                completePhrases: completePhrases
            ).compactMap { match -> WordCandidate? in
                guard let text = Suggestions.formatVerifiedMatch(
                    match.text,
                    lowerWord: match.lowercased,
                    lowerPrefix: lowerPrefix,
                    capitalise: capitalise,
                    uppercase: uppercase
                ) else { return nil }
                return WordCandidate(text: text, source: match.source, score: match.score, appendsSpace: true)
            }
            let emoji: [WordCandidate]
            if let matched = EmojiSuggestions.match(before: previous, prefix: prefix) {
                emoji = [WordCandidate(text: matched, source: .emoji, score: -100, appendsSpace: true)]
            } else {
                emoji = []
            }
            // Only emit homophone phrase replacements at word boundaries (`prefix.isEmpty`) so
            // mid-word composition (`lý` inside `cần sử lý`) still gets normal completions.
            let homophoneHint: [WordCandidate]
            if prefix.isEmpty,
               let tail = bounded.last,
               tail == " " || tail.isLetter,
               let fix = HomophoneHints.match(in: String(bounded)) {
                homophoneHint = [WordCandidate(
                    text: fix.correction,
                    source: .correction,
                    score: 2_100,
                    appendsSpace: fix.trailingSpace,
                    replacementUTF16Length: fix.utf16Length,
                    expectedReplacedSuffix: fix.matchedSuffix
                )]
            } else {
                homophoneHint = []
            }
            let shortcutMatches: [WordCandidate] = prefix.isEmpty ? [] :
                (shortcuts?.candidateExpansions(forPrefix: prefix, rawPrefix: rawPrefix, limit: 2) ?? []).enumerated().map {
                    WordCandidate(text: $0.element, source: .phrase, score: 2_400 - $0.offset, appendsSpace: true)
                }
            // Teencode options surface as ordinary non-suppressing suggestions; they never
            // auto-replace at Space and never displace higher-scored dictionary/personal matches.
            let teencodeMatches: [WordCandidate] = prefix.isEmpty ? [] :
                TeencodeNormalizer.suggestions(forPrefix: prefix, limit: 2).enumerated().map {
                    WordCandidate(text: $0.element, source: .correction, score: 850 - $0.offset, appendsSpace: true)
                }
            // Once a phrase or shortcut completes the typed prefix, unrelated dictionary entries
            // and system spellings should not fill the remaining slots in the bar.
            let phrases = shortcutMatches + homophoneHint + (personalMatches + local).filter { $0.source == .phrase }
            if !phrases.isEmpty {
                candidates = phrases + (prefix.isEmpty ? emoji : [])
            } else {
                if completePhrases && !prefix.isEmpty {
                    let hasDiacritic = Spelling.lookupKey(prefix) != lowerPrefix
                    let hasPersonalContext = personalMatches.contains { $0.source == .phrase }
                    if !hasPersonalContext && teencodeMatches.isEmpty {
                        // Suppress noisy 2-letter ASCII prefixes and already-complete dictionary words.
                        if (prefix.count < 3 && !hasDiacritic) || lexicon.containsExactLowercasedWord(lowerPrefix) {
                            return []
                        }
                    }
                }
                let system = (prefix.count < 2 ? [] : Suggestions.prepare(systemCandidates, prefix: prefix, limit: 32)).enumerated().map {
                    WordCandidate(text: $0.element, source: .system, score: -$0.offset - 1, appendsSpace: true)
                }
                candidates = personalMatches + local + teencodeMatches + system + emoji
            }
        }
        if candidates.count <= 1 {
            return candidates
        }
        var seen = Set<String>()
        let deduplicated = candidates.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.text < $1.text
        }.filter {
            // Prose is case-insensitive; identifiers differing only in case are distinct.
            seen.insert($0.appendsSpace ? $0.text.lowercased() : $0.text).inserted
        }
        let reranked = (activePolicy == .prose)
            ? SemanticRanker.rerank(deduplicated, foldedBeforeTokens: foldedSentenceTokens)
            : deduplicated
        return Array(reranked.prefix(min(limit, 32)))
    }

    public static func words(context: String, prefix: String, limit: Int = 5) -> [String] {
        suggest(context: context, prefix: prefix, limit: limit).map(\.text)
    }

    /// Only contiguous words in the current sentence. Punctuation is a hard phrase boundary.
    static func proseWords(_ before: Substring) -> [String] {
        var start = before.endIndex
        while start > before.startIndex {
            let prev = before.index(before: start)
            let ch = before[prev]
            guard !ch.isNewline && (ch.isLetter || ch.isWhitespace) else { break }
            start = prev
        }
        let slice = before[start...]
        guard !slice.isEmpty else { return [] }
        return slice.split(whereSeparator: \.isWhitespace).suffix(5).map { $0.lowercased() }
    }

    private static func trailingNonWhitespaceToken(in text: Substring) -> Substring? {
        guard let last = text.last, !last.isWhitespace, !last.isNewline else { return nil }
        var start = text.endIndex
        while start > text.startIndex {
            let prev = text.index(before: start)
            if text[prev].isWhitespace || text[prev].isNewline { break }
            start = prev
        }
        let token = text[start...]
        return token.isEmpty ? nil : token
    }
}
