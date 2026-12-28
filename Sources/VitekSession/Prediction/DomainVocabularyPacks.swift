import VitekEngine

/// Opt-in specialist Vietnamese & English-protection vocabulary packs (Phase C).
///
/// All phrases and terms are project-authored under the MIT license (see SOURCES.md).
/// When disabled (`mask == 0`), `PredictionLexicon.standard` and default typing behavior
/// remain completely unchanged.
public enum DomainVocabularyPack: String, CaseIterable, Sendable, Hashable {
    case technology = "tech"
    case finance = "finance"
    case legal = "legal"
    case medical = "medical"

    public var bit: UInt8 {
        switch self {
        case .technology: 1 << 0
        case .finance: 1 << 1
        case .legal: 1 << 2
        case .medical: 1 << 3
        }
    }

    public var title: String {
        switch self {
        case .technology: "Công nghệ & DevOps"
        case .finance: "Tài chính & Kế toán"
        case .legal: "Pháp lý & Hành chính"
        case .medical: "Y tế & Sức khoẻ"
        }
    }

    public var summary: String {
        switch self {
        case .technology: "Hạ tầng đám mây, kiểm thử, bảo mật và thuật ngữ DevOps"
        case .finance: "Kế toán, thuế, dòng tiền, tín dụng và thuật ngữ tài chính"
        case .legal: "Hợp đồng, sở hữu trí tuệ, công chứng và văn bản pháp quy"
        case .medical: "Chẩn đoán, xét nghiệm, điều trị và thuật ngữ y khoa"
        }
    }

    public var domain: VocabularyDomain {
        switch self {
        case .technology: .technology
        case .finance: .business
        case .legal: .business
        case .medical: .health
        }
    }

    public var entries: [VocabularyEntry] {
        let phrases: [String]
        switch self {
        case .technology: phrases = Self.techPhrases
        case .finance: phrases = Self.financePhrases
        case .legal: phrases = Self.legalPhrases
        case .medical: phrases = Self.medicalPhrases
        }
        return phrases.map { VocabularyEntry($0, domain: domain, priority: 760) }
    }

    public var protectedEnglishTerms: [String] {
        switch self {
        case .technology: Self.techEnglishTerms
        case .finance: Self.financeEnglishTerms
        case .legal: Self.legalEnglishTerms
        case .medical: Self.medicalEnglishTerms
        }
    }

    public static func parseCSV(_ raw: String) -> Set<DomainVocabularyPack> {
        var result: Set<DomainVocabularyPack> = []
        for token in raw.split(whereSeparator: { $0 == "," || $0.isWhitespace }) {
            if let pack = DomainVocabularyPack(rawValue: token.lowercased()) {
                result.insert(pack)
            }
        }
        return result
    }

    public static func formatCSV(_ packs: Set<DomainVocabularyPack>) -> String {
        allCases.filter { packs.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    public static func bitmask(for packs: Set<DomainVocabularyPack>) -> UInt8 {
        var mask: UInt8 = 0
        for pack in allCases where packs.contains(pack) {
            mask |= pack.bit
        }
        return mask
    }

    public static func fromBitmask(_ mask: UInt8) -> Set<DomainVocabularyPack> {
        var result: Set<DomainVocabularyPack> = []
        for pack in allCases where (mask & pack.bit) != 0 {
            result.insert(pack)
        }
        return result
    }

    public static func entries(for packs: Set<DomainVocabularyPack>) -> [VocabularyEntry] {
        guard !packs.isEmpty else { return [] }
        var out: [VocabularyEntry] = []
        for pack in allCases where packs.contains(pack) {
            out.append(contentsOf: pack.entries)
        }
        return out
    }

    public static func protectedEnglishTerms(for packs: Set<DomainVocabularyPack>) -> Set<String> {
        guard !packs.isEmpty else { return [] }
        var out: Set<String> = []
        for pack in allCases where packs.contains(pack) {
            out.formUnion(pack.protectedEnglishTerms)
        }
        return out
    }

    // MARK: - Pack Phrase Lists (parsed by scripts/generate_rust_data.py)

    static let techPhrases: [String] = [
        "triển khai lên production",
        "cân bằng tải",
        "kiến trúc vi dịch vụ",
        "mã hoá đầu cuối",
        "bộ nhớ đệm phân tán",
        "khôi phục sau thảm hoạ",
        "kiểm thử tích hợp",
        "kiểm thử đơn vị",
        "kiểm thử tự động",
        "giám sát hiệu năng",
        "tối ưu truy vấn",
        "phân quyền truy cập",
        "chứng chỉ bảo mật",
        "hạ tầng đám mây",
        "tự động mở rộng",
        "triển khai không gián đoạn",
        "phân tích nguyên nhân gốc",
        "hàng đợi tin nhắn",
        "sao lưu định kỳ",
        "đồng bộ dữ liệu phân tán",
        "tường lửa ứng dụng web",
        "xác thực hai yếu tố",
        "quản lý phiên đăng nhập",
        "giới hạn tốc độ truy cập",
        "chịu lỗi phân tán",
        "bộ điều phối vùng chứa",
        "đường ống tích hợp liên tục",
        "chuyển đổi dự phòng tự động",
        "nhật ký truy vết phân tán",
        "chỉ số độ trễ phản hồi",
        "tối ưu băng thông mạng",
        "cổng giao tiếp lập trình",
        "kiểm soát phiên bản mã nguồn",
        "đóng gói container nhẹ",
        "dịch vụ khám phá tự động",
        "môi trường kiểm thử riêng",
    ]

    static let techEnglishTerms: [String] = [
        "kubectl",
        "terraform",
        "graphql",
        "oauth",
        "webhook",
        "cronjob",
        "daemon",
        "mutex",
        "semver",
        "linter",
        "stdout",
        "stderr",
        "cidr",
        "dnssec",
        "grpc",
        "protobuf",
        "wasm",
        "envoy",
        "istio",
    ]

    static let financePhrases: [String] = [
        "bảng cân đối kế toán",
        "báo cáo lưu chuyển tiền tệ",
        "khấu hao tài sản cố định",
        "quyết toán thuế cuối năm",
        "cổ tức bằng tiền mặt",
        "biên lợi nhuận ròng",
        "biên lợi nhuận gộp",
        "dòng tiền tự do",
        "thuế thu nhập doanh nghiệp",
        "thuế giá trị gia tăng",
        "kiểm toán độc lập",
        "chuyển khoản liên ngân hàng",
        "hạn mức tín dụng",
        "giải ngân khoản vay",
        "tài sản đảm bảo",
        "công nợ phải thu",
        "công nợ phải trả",
        "đối chiếu công nợ",
        "định giá doanh nghiệp",
        "lợi nhuận trước thuế",
        "lợi nhuận sau thuế",
        "chi phí hoạt động",
        "chi phí vốn bình quân",
        "vốn chủ sở hữu",
        "vốn lưu động ròng",
        "phát hành trái phiếu",
        "chứng khoán phái sinh",
        "tỷ giá hối đoái",
        "lãi suất tái cấp vốn",
        "hoá đơn điện tử",
        "sổ cái kế toán",
        "kỳ kế toán quý",
        "tất toán khoản vay",
        "dự phòng rủi ro tín dụng",
        "tỷ suất sinh lời",
        "lợi nhuận giữ lại",
    ]

    static let financeEnglishTerms: [String] = [
        "ebitda",
        "capex",
        "opex",
        "fintech",
        "iban",
        "kyc",
        "aml",
        "forex",
        "wacc",
        "dcf",
        "hedging",
        "ledger",
        "accrual",
        "amortization",
        "issuance",
        "offshore",
    ]

    static let legalPhrases: [String] = [
        "biên bản thanh lý hợp đồng",
        "quyền sở hữu trí tuệ",
        "nghị định chính phủ",
        "thông tư hướng dẫn",
        "chấm dứt hợp đồng trước hạn",
        "vi phạm nghĩa vụ hợp đồng",
        "công chứng hợp đồng",
        "chứng thực bản sao",
        "uỷ quyền đại diện",
        "bồi thường thiệt hại",
        "tranh chấp thương mại",
        "trọng tài thương mại",
        "đại diện theo pháp luật",
        "tư cách pháp nhân",
        "thời hiệu khởi kiện",
        "bảo hộ nhãn hiệu",
        "đăng ký bản quyền",
        "lý lịch tư pháp",
        "biên bản nghiệm thu",
        "biên bản làm việc",
        "điều khoản bảo mật thông tin",
        "nghĩa vụ thuế nhà thầu",
        "phụ lục hợp đồng lao động",
        "thủ tục hành chính công",
        "giấy phép kinh doanh",
        "chứng nhận đầu tư",
        "văn bản quy phạm pháp luật",
        "biên bản giao nhận hồ sơ",
        "cam kết bảo mật dữ liệu",
        "thoả thuận không cạnh tranh",
        "trách nhiệm dân sự",
        "trách nhiệm hữu hạn",
        "cổ phần phổ thông",
        "điều lệ công ty",
        "nghị quyết đại hội đồng",
        "giải quyết khiếu nại",
    ]

    static let legalEnglishTerms: [String] = [
        "nda",
        "sla",
        "gdpr",
        "ipr",
        "escrow",
        "affidavit",
        "subpoena",
        "indemnity",
        "arbitration",
        "notary",
        "waiver",
        "fiduciary",
        "jurisdiction",
        "statute",
    ]

    static let medicalPhrases: [String] = [
        "khám sức khoẻ định kỳ",
        "xét nghiệm máu tổng quát",
        "chụp cộng hưởng từ",
        "chụp cắt lớp vi tính",
        "siêu âm ổ bụng",
        "huyết áp tâm thu",
        "huyết áp tâm trương",
        "chỉ số đường huyết",
        "rối loạn chuyển hoá",
        "viêm phế quản cấp",
        "viêm xoang mạn tính",
        "trào ngược dạ dày",
        "suy giảm miễn dịch",
        "phản ứng phản vệ",
        "liều dùng khuyến cáo",
        "kháng sinh phổ rộng",
        "tiêm chủng mở rộng",
        "chăm sóc hậu phẫu",
        "vật lý trị liệu",
        "kiểm soát nhiễm khuẩn",
        "chỉ định cận lâm sàng",
        "phác đồ điều trị",
        "tác dụng không mong muốn",
        "chống chỉ định tuyệt đối",
        "hội chẩn liên chuyên khoa",
        "bệnh án điện tử",
        "tái khám đúng hẹn",
        "khám sàng lọc sớm",
        "chức năng gan thận",
        "điện tâm đồ gắng sức",
        "nội soi tiêu hoá",
        "thiếu máu cơ tim",
        "rối loạn nhịp tim",
        "tăng huyết áp vô căn",
        "suy hô hấp cấp",
        "bù nước điện giải",
    ]

    static let medicalEnglishTerms: [String] = [
        "mri",
        "ecg",
        "ekg",
        "cbc",
        "hba1c",
        "bmi",
        "spo2",
        "nsaid",
        "sepsis",
        "biopsy",
        "triage",
        "dosage",
        "placebo",
        "edema",
        "anemia",
        "arrhythmia",
    ]
}
