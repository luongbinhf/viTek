import VitekEngine

/// Pure-Swift, zero-Foundation offline Vietnamese diacritic restorer using Viterbi decoding
/// over a compact unigram + bigram model built from `BuiltinVocabulary`, everyday Vietnamese
/// phrases, and optional `PersonalFrequency`.
///
/// Runs in sub-millisecond time on macOS 14+ and iOS 17+ without requiring Apple Intelligence,
/// while preserving URLs, emails, `camelCase`/`snake_case` code identifiers, English words,
/// and already-accented text.
public enum DiacriticRestorer {
    private struct Candidate: Sendable {
        let surface: String
        let unigramScore: Int
    }

    private struct Model: Sendable {
        let candidatesByFolded: [String: [Candidate]]
        let bigramScores: [String: [String: Int]]
        let trigramScores: [String: [String: [String: Int]]]
    }

    private static let model: Model = {
        var unigramMax: [String: Int] = [:]
        var bigrams: [String: [String: Int]] = [:]
        var trigrams: [String: [String: [String: Int]]] = [:]

        func addUnigram(_ word: String, score: Int) {
            let lower = TextConverter.lowercaseVietnamese(word)
            guard !lower.isEmpty, lower.allSatisfy(\.isLetter) else { return }
            if let existing = unigramMax[lower] {
                if score > existing { unigramMax[lower] = score }
            } else {
                unigramMax[lower] = score
            }
        }

        func addBigram(_ a: String, _ b: String, score: Int) {
            let la = TextConverter.lowercaseVietnamese(a)
            let lb = TextConverter.lowercaseVietnamese(b)
            guard !la.isEmpty, !lb.isEmpty else { return }
            if let existing = bigrams[la]?[lb] {
                if score > existing { bigrams[la, default: [:]][lb] = score }
            } else {
                bigrams[la, default: [:]][lb] = score
            }
        }

        func addTrigram(_ a: String, _ b: String, _ c: String, score: Int) {
            let la = TextConverter.lowercaseVietnamese(a)
            let lb = TextConverter.lowercaseVietnamese(b)
            let lc = TextConverter.lowercaseVietnamese(c)
            guard !la.isEmpty, !lb.isEmpty, !lc.isEmpty else { return }
            if let existing = trigrams[la]?[lb]?[lc] {
                if score > existing { trigrams[la, default: [:]][lb, default: [:]][lc] = score }
            } else {
                trigrams[la, default: [:]][lb, default: [:]][lc] = score
            }
        }

        // 1. Ingest BuiltinVocabulary entries (words & multi-word phrases)
        for entry in BuiltinVocabulary.entries {
            let tokens = entry.text.split(separator: " ").map(String.init)
            if tokens.count == 1 {
                addUnigram(tokens[0], score: max(120, entry.priority / 2))
            } else if tokens.count >= 2 {
                for tok in tokens {
                    addUnigram(tok, score: max(110, entry.priority / 3))
                }
                for i in 0..<(tokens.count - 1) {
                    addBigram(tokens[i], tokens[i + 1], score: max(450, entry.priority))
                }
                if tokens.count >= 3 {
                    for i in 0..<(tokens.count - 2) {
                        addTrigram(tokens[i], tokens[i + 1], tokens[i + 2], score: max(320, entry.priority + 120))
                    }
                }
            }
        }

        // 2. High-frequency everyday Vietnamese unigrams (with strong priors for unambiguous daily words)
        let everydayUnigrams: [(String, Int)] = [
            // Pronouns & people
            ("tôi", 520), ("bạn", 520), ("mình", 520), ("anh", 500), ("chị", 520), ("em", 500),
            ("chúng", 480), ("ta", 440), ("mọi", 500), ("người", 560), ("ông", 440), ("bà", 440),
            ("cô", 430), ("chú", 430), ("con", 460), ("bố", 440), ("mẹ", 480), ("gia", 430), ("đình", 460),
            // Core function words & tense markers
            ("không", 580), ("được", 580), ("đang", 560), ("đã", 560), ("sẽ", 540), ("chưa", 540),
            ("rồi", 560), ("rất", 560), ("quá", 490), ("lắm", 480), ("cũng", 540), ("vẫn", 520),
            ("nhưng", 540), ("và", 560), ("hoặc", 520), ("với", 560), ("của", 560), ("cho", 540),
            ("từ", 500), ("đến", 520), ("tới", 480), ("trong", 540), ("ngoài", 480), ("trên", 520),
            ("dưới", 480), ("trước", 520), ("sau", 500), ("giữa", 480), ("về", 520), ("tại", 500),
            ("này", 540), ("kia", 440), ("đó", 520), ("đây", 520), ("nào", 500), ("đâu", 500),
            ("gì", 520), ("sao", 480), ("như", 520), ("thế", 480), ("vậy", 520), ("nhé", 520),
            ("nha", 460), ("ạ", 500), ("ơi", 500), ("nhỉ", 480), ("mà", 480), ("thì", 520),
            ("là", 560), ("có", 560), ("ở", 520), ("bị", 500), ("nên", 500), ("phải", 540),
            ("cần", 540), ("muốn", 540), ("biết", 540), ("thấy", 520), ("nghĩ", 500), ("hiểu", 500),
            ("làm", 540), ("đi", 540), ("ăn", 520), ("uống", 520), ("ngủ", 500), ("nghỉ", 480),
            ("nói", 520), ("viết", 540), ("đọc", 500), ("nghe", 500), ("xem", 520), ("nhìn", 480),
            ("gửi", 540), ("nhận", 520), ("giúp", 540), ("hỗ", 460), ("trợ", 460), ("hỏi", 480),
            ("trả", 480), ("lời", 480), ("gọi", 480), ("nhắn", 480), ("hẹn", 480), ("gặp", 500),
            ("lại", 520), ("lên", 500), ("xuống", 480), ("vào", 520), ("ra", 480), ("về", 520),
            ("một", 520), ("hai", 480), ("ba", 460), ("bốn", 460), ("năm", 500), ("sáu", 460),
            ("bảy", 460), ("tám", 460), ("chín", 460), ("mười", 480), ("trăm", 460), ("nghìn", 460),
            ("triệu", 480), ("nhiều", 540), ("ít", 480), ("hơn", 500), ("nhất", 500), ("rất", 560),
            // Time, weather, greetings, work & tech
            ("xin", 500), ("chào", 520), ("cảm", 520), ("ơn", 520), ("lỗi", 500), ("chúc", 480),
            ("mừng", 480), ("hôm", 540), ("nay", 540), ("ngày", 540), ("mai", 480), ("qua", 480),
            ("sáng", 500), ("trưa", 480), ("chiều", 500), ("tối", 500), ("đêm", 480), ("tuần", 500),
            ("tháng", 500), ("giờ", 520), ("phút", 480), ("trời", 520), ("đẹp", 520), ("nắng", 480),
            ("mưa", 480), ("lạnh", 480), ("nóng", 480), ("vui", 500), ("buồn", 500), ("khỏe", 500),
            ("mệt", 480), ("tốt", 520), ("xấu", 460), ("mới", 520), ("cũ", 460), ("nhanh", 500),
            ("chậm", 480), ("đúng", 520), ("sai", 480), ("sớm", 480), ("muộn", 480),
            ("tiếng", 540), ("việt", 560), ("nam", 500), ("yêu", 520), ("thích", 520), ("nhớ", 500),
            ("công", 500), ("việc", 540), ("ty", 460), ("phòng", 500), ("họp", 520), ("nhà", 520),
            ("đường", 500), ("phố", 480), ("thành", 500), ("trường", 520), ("học", 520), ("sinh", 500),
            ("viên", 500), ("báo", 500), ("cáo", 500), ("tài", 500), ("chính", 500), ("liệu", 500),
            ("hợp", 500), ("đồng", 500), ("thanh", 500), ("toán", 500), ("chuyển", 520), ("khoản", 520),
            ("ngân", 500), ("hàng", 500), ("tiền", 520), ("đơn", 480), ("giá", 480), ("khách", 500),
            ("dự", 500), ("án", 500), ("kế", 480), ("hoạch", 480), ("kiểm", 520), ("tra", 500),
            ("sửa", 500), ("cập", 500), ("nhật", 500), ("phiên", 500), ("bản", 500), ("hệ", 500),
            ("thống", 500), ("phần", 500), ("mềm", 500), ("ứng", 500), ("dụng", 500), ("dữ", 500),
            ("bộ", 500), ("gõ", 500), ("bàn", 500), ("phím", 500), ("máy", 500), ("tính", 500),
            ("điện", 500), ("thoại", 500), ("mạng", 500), ("bảo", 500), ("mật", 500), ("thông", 500),
            ("tin", 500), ("vấn", 480), ("đề", 480), ("câu", 480), ("chuyện", 500), ("tất", 480),
            ("cả", 480), ("đều", 500), ("xong", 500), ("rõ", 480), ("ràng", 480), ("đầy", 480),
            ("đủ", 500), ("dấu", 500), ("chính", 500), ("xác", 500), ("cà", 460), ("phê", 460),
            ("trà", 480), ("sữa", 480), ("cơm", 500), ("phở", 480), ("bánh", 480), ("mì", 480),
            ("nước", 500), ("cuối", 500), ("đầu", 500), ("nữa", 500), ("luôn", 520), ("ngay", 500),
            // Frequent disambiguation pairs
            ("ban", 280), ("bán", 360), ("bàn", 360), ("bản", 420),
            ("toi", 240), ("tối", 460), ("tới", 440), ("tội", 340),
            ("troi", 200), ("trời", 520), ("trôi", 360),
            ("dep", 200), ("đẹp", 520), ("dép", 340),
            ("di", 240), ("đi", 540), ("dì", 320),
            ("la", 260), ("là", 560), ("lá", 380), ("lạ", 360),
            ("co", 280), ("có", 560), ("cô", 420), ("cổ", 360), ("cỡ", 340), ("cơ", 400),
            ("da", 260), ("đã", 560), ("đá", 380), ("đa", 360),
            ("duoc", 200), ("được", 580), ("dược", 340),
            ("khong", 200), ("không", 580),
            ("nguoi", 200), ("người", 560),
            ("tieng", 200), ("tiếng", 540),
            ("viet", 240), ("việt", 540), ("viết", 520),
            ("an", 280), ("ăn", 520), ("án", 420), ("ẩn", 340), ("ấn", 380),
            ("com", 200), ("cơm", 520),
            ("hop", 240), ("họp", 500), ("hợp", 500), ("hộp", 400),
            ("nha", 340), ("nhà", 520), ("nhã", 320),
            ("bo", 240), ("bộ", 480), ("bố", 440), ("bỏ", 460), ("bò", 360),
            ("go", 240), ("gõ", 500), ("gỗ", 380), ("gỡ", 380),
            ("so", 260), ("số", 500), ("sở", 460), ("sợ", 440), ("so", 320),
            ("du", 260), ("dữ", 460), ("dự", 480), ("đủ", 500), ("dù", 440),
            ("tra", 300), ("trà", 460), ("trả", 480), ("tra", 420),
            ("nam", 360), ("năm", 500), ("nằm", 440), ("nắm", 420),
            ("qua", 510), ("quá", 490), ("quà", 420), ("quả", 440),
            ("cho", 520), ("chờ", 460), ("chợ", 420), ("chở", 400),
            ("ve", 240), ("về", 520), ("vé", 400), ("vẽ", 400), ("vẻ", 400),
            ("moi", 280), ("mới", 520), ("mọi", 500), ("mời", 460), ("môi", 420),
            ("lam", 260), ("làm", 540), ("lắm", 480), ("lâm", 360),
            ("viec", 200), ("việc", 540),
            ("gui", 200), ("gửi", 540),
            ("xem", 520), ("giup", 200), ("giúp", 540),
            ("rat", 200), ("rất", 560),
            ("nhieu", 200), ("nhiều", 540),
            ("chua", 240), ("chưa", 540), ("chùa", 380), ("chua", 360), ("chữa", 420),
            ("roi", 200), ("rồi", 560), ("rơi", 380), ("rời", 380),
            ("dang", 240), ("đang", 560), ("đăng", 440), ("dạng", 420), ("đáng", 440), ("đảng", 380),
            ("se", 220), ("sẽ", 540), ("sẻ", 380),
            ("cung", 240), ("cũng", 540), ("cùng", 500), ("cung", 380),
            ("voi", 240), ("với", 560), ("vội", 420), ("vòi", 340),
            ("cua", 240), ("của", 560), ("cửa", 460), ("cua", 340),
            ("ngay", 280), ("ngày", 540), ("ngay", 460),
            ("hom", 200), ("hôm", 540),
            ("nay", 320), ("nay", 480), ("này", 540), ("nảy", 340),
            ("chao", 220), ("chào", 520), ("cháo", 380),
            ("cam", 260), ("cảm", 520), ("cầm", 440), ("cắm", 380), ("cấm", 400), ("cam", 400),
            ("on", 260), ("ơn", 500), ("ổn", 480), ("ôn", 420), ("ồn", 400),
            ("dau", 240), ("dấu", 500), ("đâu", 500), ("đầu", 480), ("đau", 440), ("dầu", 400),
            ("cau", 240), ("câu", 480), ("cầu", 460), ("cậu", 420),
            ("tinh", 280), ("tính", 500), ("tình", 500), ("tỉnh", 460),
            ("thanh", 280), ("thành", 500), ("thanh", 440), ("thánh", 380),
            ("duong", 240), ("đường", 500), ("dương", 440), ("dưỡng", 400),
            ("truong", 240), ("trường", 520), ("trưởng", 460),
            ("phong", 260), ("phòng", 500), ("phong", 420), ("phóng", 400),
            ("khoa", 280), ("khoa", 440), ("khóa", 460), ("khoá", 460),
            ("khoe", 200), ("khỏe", 500), ("khoẻ", 500),
            ("may", 280), ("máy", 500), ("mấy", 480), ("may", 440), ("mây", 380),
        ]
        for (word, score) in everydayUnigrams {
            addUnigram(word, score: score)
        }

        // 3. Curated everyday Vietnamese bigrams (strong contextual transition weights)
        let everydayBigrams: [String] = [
            "hôm nay", "ngày mai", "hôm qua", "trời rất", "rất đẹp", "trời đẹp", "trời mưa", "trời nắng",
            "xin chào", "cảm ơn", "ơn bạn", "ơn anh", "ơn chị", "rất nhiều", "bạn rất", "anh rất",
            "tôi yêu", "mình yêu", "yêu tiếng", "tiếng việt", "việt nam", "người việt", "bộ gõ", "gõ tiếng",
            "mọi người", "chúng ta", "chúng tôi", "tôi đang", "mình đang", "anh đang", "em đang", "chị đang",
            "đang làm", "làm việc", "công việc", "công ty", "văn phòng", "phòng họp", "họp nhóm", "buổi họp",
            "ăn cơm", "cơm chưa", "đi làm", "đi học", "đi chơi", "đi ăn", "uống cà", "cà phê", "trà sữa",
            "bạn khỏe", "khỏe không", "được không", "phải không", "đúng không", "có không", "làm gì",
            "ở đâu", "đi đâu", "khi nào", "bao giờ", "bao nhiêu", "mấy giờ", "tại sao", "vì sao", "như thế", "thế nào",
            "viết báo", "gửi báo", "báo cáo", "tài chính", "cơ sở", "sở dữ", "dữ liệu", "hợp đồng",
            "đồng lao", "lao động", "thanh toán", "chuyển khoản", "ngân hàng", "số tài", "tài khoản",
            "khách hàng", "đơn hàng", "giao hàng", "địa chỉ", "số điện", "điện thoại", "máy tính", "bàn phím",
            "kiểm tra", "tra lại", "xem giúp", "giúp mình", "giúp em", "gửi anh", "gửi bạn", "gửi chị", "gửi em",
            "hệ thống", "phần mềm", "ứng dụng", "cập nhật", "phiên bản", "bản mới", "sửa lỗi", "bảo mật",
            "thông tin", "vấn đề", "dự án", "kế hoạch", "cuối tuần", "vui vẻ", "chúc mừng", "sinh nhật",
            "gia đình", "sức khỏe", "bác sĩ", "bệnh viện", "đại học", "sinh viên", "học sinh", "nghiên cứu",
            "thời gian", "bảo vệ", "môi trường", "phát triển", "hỗ trợ", "xử lý", "chính xác", "đầy đủ",
            "khôi phục", "phục dấu", "dấu tiếng", "thêm dấu", "dấu câu", "tất cả", "như vậy", "vì vậy",
            "tuy nhiên", "ngoài ra", "do đó", "bởi vì", "mặc dù", "không biết", "chưa biết", "không được",
            "rất tốt", "rất vui", "quá đẹp", "đẹp quá", "vui quá", "tốt quá", "nhiều quá", "quá nhiều", "quá trình",
            "thông qua", "đi qua", "gửi qua", "hôm nay", "tuần này", "tuần sau", "tháng này", "năm nay",
            "tối nay", "sáng nay", "chiều nay", "sáng mai", "chiều mai", "tối mai", "rất hay", "xin lỗi",
            "cần kiểm", "nhớ kiểm", "vui lòng", "trân trọng", "hẹn gặp", "gặp lại", "tạm biệt",
            "xem tại", "tại đây", "tải về", "đăng nhập", "đăng ký",
            "tài khoản", "số lượng", "xác nhận", "phản hồi", "tiến độ", "đúng hạn", "giao diện",
            "hiệu năng", "phát hành", "đa nền", "nền tảng", "đám mây", "ngân sách", "khiếu nại",
            "bảo hành", "đổi trả", "vận chuyển", "ưu đãi", "du lịch", "máy bay", "khách sạn",
        ]
        for pair in everydayBigrams {
            let parts = pair.split(separator: " ").map(String.init)
            if parts.count == 2 {
                addUnigram(parts[0], score: 420)
                addUnigram(parts[1], score: 420)
                addBigram(parts[0], parts[1], score: 650)
            }
        }

        // 4. High-signal everyday Vietnamese trigrams for stronger 3-word disambiguation
        let everydayTrigrams: [String] = [
            "số tài khoản", "báo cáo tài", "cáo tài chính", "cơ sở dữ", "sở dữ liệu",
            "chúc mừng sinh", "mừng sinh nhật", "chúc mừng năm", "mừng năm mới",
            "gõ tiếng việt", "bộ gõ tiếng", "hôm nay trời", "nay trời rất", "trời rất đẹp",
            "cảm ơn bạn", "cảm ơn anh", "cảm ơn chị", "xin chào bạn", "hẹn gặp lại",
            "tôi yêu tiếng", "yêu tiếng việt", "tiếng việt nam", "hợp đồng lao", "đồng lao động",
            "trân trọng cảm", "trọng cảm ơn", "vui lòng kiểm", "lòng kiểm tra",
            "mã số thuế", "xuất hóa đơn", "thanh toán trực", "toán trực tuyến",
            "kiểm tra lại", "để mình kiểm", "chuyển khoản ngân", "khoản ngân hàng",
            "số điện thoại", "bảo vệ môi", "vệ môi trường", "trí tuệ nhân", "tuệ nhân tạo",
            "vui lòng gửi", "gửi lại giúp", "cho mình hỏi", "bạn ăn cơm", "ăn cơm chưa",
            "hôm nay bận", "bận không bạn", "rảnh không bạn", "báo cáo tổng", "cáo tổng kết",
            "kế hoạch triển", "hoạch triển khai", "triển khai dự", "khai dự án",
            "tối ưu hiệu", "ưu hiệu năng", "xử lý lỗi", "lý lỗi chính", "lỗi chính tả",
            "tài liệu kỹ", "liệu kỹ thuật", "giao diện người", "diện người dùng",
            "chính sách bảo", "sách bảo mật", "xác nhận chuyển", "nhận chuyển khoản",
            "hợp đồng hợp", "đồng hợp tác", "kỹ năng giao", "năng giao tiếp",
            "chăm sóc sức", "sóc sức khỏe", "bạn đi đâu", "đang làm gì",
            "có thể giúp", "thể giúp gì", "rất mong nhận", "mong nhận được",
            "nhận được phản", "được phản hồi", "đồng bộ dữ", "bộ dữ liệu",
            "sao lưu dữ", "lưu dữ liệu", "bản phát hành", "phát hành mới",
            "hoàn thành đúng", "thành đúng hạn", "kiểm soát chất", "soát chất lượng",
            "tư vấn miễn", "vấn miễn phí", "miễn phí vận", "phí vận chuyển",
        ]
        for triple in everydayTrigrams {
            let parts = triple.split(separator: " ").map(String.init)
            if parts.count == 3 {
                addUnigram(parts[0], score: 430)
                addUnigram(parts[1], score: 430)
                addUnigram(parts[2], score: 430)
                addBigram(parts[0], parts[1], score: 660)
                addBigram(parts[1], parts[2], score: 660)
                addTrigram(parts[0], parts[1], parts[2], score: 420)
            }
        }

        // Group candidates by folded ASCII lookup key
        var byFolded: [String: [Candidate]] = [:]
        for (surface, score) in unigramMax {
            let folded = Spelling.lookupKey(surface)
            guard !folded.isEmpty else { continue }
            byFolded[folded, default: []].append(Candidate(surface: surface, unigramScore: score))
        }
        // Keep top 8 candidates per folded key for bounded O(N * K^2) Viterbi speed
        for (key, list) in byFolded {
            let sorted = list.sorted {
                if $0.unigramScore != $1.unigramScore { return $0.unigramScore > $1.unigramScore }
                return $0.surface < $1.surface
            }
            byFolded[key] = Array(sorted.prefix(8))
        }
        return Model(candidatesByFolded: byFolded, bigramScores: bigrams, trigramScores: trigrams)
    }()

    /// Restores Vietnamese diacritics offline across `text` using Viterbi bigram decoding.
    /// Words that already have Vietnamese diacritics, English words, URLs, emails, and technical
    /// identifiers remain untouched.
    public static func restore(_ text: String, personal: PersonalFrequency? = nil) -> String {
        guard !text.isEmpty else { return "" }
        let normalized = TextConverter.normalizeNFC(text)
        let pieces = tokenize(normalized)
        guard !pieces.isEmpty else { return normalized }

        var output = pieces.map(\.text)

        // Run Viterbi independently on each contiguous clause of words (resetting at punctuation/newlines).
        var clauseWordPieceIndices: [Int] = []
        func flushClause() {
            guard !clauseWordPieceIndices.isEmpty else { return }
            decodeClause(indices: clauseWordPieceIndices, pieces: pieces, output: &output, personal: personal)
            clauseWordPieceIndices.removeAll(keepingCapacity: true)
        }

        for (idx, piece) in pieces.enumerated() {
            if piece.isWord {
                let prevSep = idx > 0 ? pieces[idx - 1].text : ""
                let nextSep = idx + 1 < pieces.count ? pieces[idx + 1].text : ""
                if isTechnicalSeparator(prevSep) || isTechnicalSeparator(nextSep) {
                    flushClause()
                    continue
                }
                clauseWordPieceIndices.append(idx)
            } else {
                // Only plain spaces continue a clause; punctuation/newlines break bigram transitions.
                if !piece.text.allSatisfy({ $0 == " " || $0 == "\t" }) {
                    flushClause()
                }
            }
        }
        flushClause()
        return output.joined()
    }

    // MARK: - Viterbi Clause Decoder

    private static func decodeClause(
        indices: [Int],
        pieces: [Piece],
        output: inout [String],
        personal: PersonalFrequency?
    ) {
        // Skip clauses that are overwhelmingly English prose with no already-accented Vietnamese words.
        var hasAccentedWord = false
        var englishWordCount = 0
        var clearVietnameseOnlyCount = 0
        var alphaWordCount = 0
        for pieceIdx in indices {
            let raw = pieces[pieceIdx].text
            if hasDiacritic(raw) {
                hasAccentedWord = true
                continue
            }
            if raw.contains(where: \.isNumber) { continue }
            alphaWordCount += 1
            let lower = TextConverter.lowercaseVietnamese(raw)
            let isEng = CommonEnglishWords.contains(lower)
            if isEng {
                englishWordCount += 1
            } else if model.candidatesByFolded[Spelling.lookupKey(lower)] != nil {
                clearVietnameseOnlyCount += 1
            }
        }
        if !hasAccentedWord, alphaWordCount > 0 {
            if clearVietnameseOnlyCount == 0 && englishWordCount == alphaWordCount {
                return
            }
            if alphaWordCount >= 2 && englishWordCount * 5 >= alphaWordCount * 3 && clearVietnameseOnlyCount == 0 {
                return
            }
        }

        // Build candidate lattice for each word position in the clause
        var lattice: [[Candidate]] = []
        lattice.reserveCapacity(indices.count)

        for pieceIdx in indices {
            let raw = pieces[pieceIdx].text
            let lower = TextConverter.lowercaseVietnamese(raw)

            // Keep words that already have Vietnamese diacritics, contain digits, are camelCase,
            // or are unambiguous English words fixed as single-state anchors in the lattice.
            if hasDiacritic(raw) || isTechnicalOrProtected(raw, lower: lower) {
                lattice.append([Candidate(surface: lower, unigramScore: 600)])
                continue
            }

            let folded = Spelling.lookupKey(lower)
            var options = model.candidatesByFolded[folded] ?? []

            // Merge personal frequency unigrams matching this folded key using O(1) precomputed index
            if let personal {
                for entry in personal.unigramsMatching(foldedKey: folded, minCount: 2) {
                    let pScore = 400 + min(entry.count * 35, 300)
                    if let existingIdx = options.firstIndex(where: { $0.surface == entry.word }) {
                        if pScore > options[existingIdx].unigramScore {
                            options[existingIdx] = Candidate(surface: entry.word, unigramScore: pScore)
                        }
                    } else {
                        options.append(Candidate(surface: entry.word, unigramScore: pScore))
                    }
                }
            }

            if options.isEmpty {
                lattice.append([Candidate(surface: lower, unigramScore: 0)])
            } else {
                // Common English words keep a strong literal anchor so only a genuine Vietnamese
                // bigram transition (e.g. `chào bạn`, `tôi ăn`) overrides them.
                let literalScore = CommonEnglishWords.contains(lower) ? 590 : 40
                if let existingIdx = options.firstIndex(where: { $0.surface == lower }) {
                    if literalScore > options[existingIdx].unigramScore {
                        options[existingIdx] = Candidate(surface: lower, unigramScore: literalScore)
                    }
                } else {
                    options.append(Candidate(surface: lower, unigramScore: literalScore))
                }
                lattice.append(options)
            }
        }

        // Dynamic programming forward pass
        let n = lattice.count
        var dp: [[Int]] = lattice.map { Array(repeating: Int.min / 4, count: $0.count) }
        var backpointer: [[Int]] = lattice.map { Array(repeating: 0, count: $0.count) }

        for s in 0..<lattice[0].count {
            dp[0][s] = lattice[0][s].unigramScore
        }

        if n > 1 {
            for t in 1..<n {
                for cur in 0..<lattice[t].count {
                    let curCand = lattice[t][cur]
                    var bestScore = Int.min / 4
                    var bestPrev = 0
                    for prev in 0..<lattice[t - 1].count {
                        let prevCand = lattice[t - 1][prev]
                        var transition = bigramBonus(prevCand.surface, curCand.surface, personal: personal)
                        if t >= 2 {
                            let prevPrevCand = lattice[t - 2][backpointer[t - 1][prev]]
                            transition += trigramBonus(prevPrevCand.surface, prevCand.surface, curCand.surface, personal: personal)
                        }
                        let score = dp[t - 1][prev] + curCand.unigramScore + transition
                        if score > bestScore {
                            bestScore = score
                            bestPrev = prev
                        }
                    }
                    dp[t][cur] = bestScore
                    backpointer[t][cur] = bestPrev
                }
            }
        }

        // Backtrack best state sequence
        var bestLast = 0
        for s in 1..<lattice[n - 1].count {
            if dp[n - 1][s] > dp[n - 1][bestLast] {
                bestLast = s
            }
        }
        var chosen = Array(repeating: 0, count: n)
        chosen[n - 1] = bestLast
        if n > 1 {
            for t in stride(from: n - 1, through: 1, by: -1) {
                chosen[t - 1] = backpointer[t][chosen[t]]
            }
        }

        for i in 0..<n {
            let pieceIdx = indices[i]
            let original = pieces[pieceIdx].text
            if hasDiacritic(original) || isTechnicalOrProtected(original, lower: TextConverter.lowercaseVietnamese(original)) {
                continue
            }
            let restored = lattice[i][chosen[i]].surface
            output[pieceIdx] = applyCase(restored, matching: original)
        }
    }

    private static func bigramBonus(_ prev: String, _ cur: String, personal: PersonalFrequency?) -> Int {
        var bonus = model.bigramScores[prev]?[cur] ?? 0
        if let personal, !personal.bigrams.isEmpty {
            let key = prev + " " + cur
            if let personalCount = personal.bigrams[key], personalCount > 0 {
                bonus = max(bonus, 550 + min(personalCount * 60, 400))
            }
        }
        return bonus
    }

    private static func trigramBonus(_ prevPrev: String, _ prev: String, _ cur: String, personal: PersonalFrequency?) -> Int {
        var bonus = model.trigramScores[prevPrev]?[prev]?[cur] ?? 0
        if let personal, !personal.trigrams.isEmpty {
            let tripleKey = prevPrev + " " + prev + " " + cur
            if let personalCount = personal.trigrams[tripleKey], personalCount > 0 {
                bonus = max(bonus, 480 + min(personalCount * 75, 450))
            }
        }
        return bonus
    }

    // MARK: - Tokenization & Guards

    private struct Piece {
        let text: String
        let isWord: Bool
    }

    private static func tokenize(_ text: String) -> [Piece] {
        var result: [Piece] = []
        var current = ""
        var isWord: Bool?
        for ch in text {
            let w = ch.isLetter || ch.isNumber
            if let active = isWord, active == w {
                current.append(ch)
            } else {
                if let active = isWord { result.append(Piece(text: current, isWord: active)) }
                current = String(ch)
                isWord = w
            }
        }
        if let active = isWord { result.append(Piece(text: current, isWord: active)) }
        return result
    }

    private static func isTechnicalSeparator(_ sep: String) -> Bool {
        guard !sep.isEmpty else { return false }
        if sep == "." || sep.contains("://") { return true }
        for ch in sep {
            if ch == "/" || ch == "\\" || ch == "@" || ch == "_" || ch == "$" || ch == "#" {
                return true
            }
        }
        return false
    }

    private static func hasDiacritic(_ word: String) -> Bool {
        word.unicodeScalars.contains { $0.value > 127 }
    }

    private static func isTechnicalOrProtected(_ raw: String, lower: String) -> Bool {
        if raw.contains(where: \.isNumber) { return true }
        // camelCase / PascalCase
        var hasLower = false
        var hasInternalUpper = false
        for (i, ch) in raw.enumerated() {
            if ch.isLowercase { hasLower = true }
            else if ch.isUppercase && i > 0 { hasInternalUpper = true }
        }
        if hasLower && hasInternalUpper { return true }
        // Preserve English words that are not in our high-frequency Vietnamese unigram model
        if CommonEnglishWords.contains(lower), model.candidatesByFolded[lower] == nil {
            return true
        }
        return false
    }

    private static func applyCase(_ replacement: String, matching source: String) -> String {
        guard !source.isEmpty else { return replacement }
        let isAllUpper = source.count > 1 && source == TextConverter.uppercaseVietnamese(source)
            && source != TextConverter.lowercaseVietnamese(source)
        if isAllUpper {
            return TextConverter.uppercaseVietnamese(replacement)
        }
        if let first = source.first, first.isUppercase {
            return TextConverter.uppercaseVietnamese(String(replacement.prefix(1))) + replacement.dropFirst()
        }
        return replacement
    }
}
