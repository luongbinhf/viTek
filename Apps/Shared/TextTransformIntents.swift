import AppIntents
import VitekSession

@available(macOS 14.0, iOS 17.0, *)
enum VietnameseTransformKind: String, AppEnum {
    case autoToUnicode
    case normalizeNFC
    case normalizeTeencode
    case autoPunctuate
    case restoreDiacriticsOffline
    case retroConvertTelexVNI
    case cleanFormatting
    case modernToneStyle
    case traditionalToneStyle
    case numberToVietnameseWords
    case urlSlug
    case stripAccents
    case vniWindowsToUnicode
    case tcvn3ToUnicode
    case titleCase
    case proofreadSpelling
    case polishVietnameseSentence

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Kiểu chuyển đổi tiếng Việt")
    static let caseDisplayRepresentations: [VietnameseTransformKind: DisplayRepresentation] = [
        .autoToUnicode: "Tự động sửa lỗi font → Unicode",
        .normalizeNFC: "Chuẩn hoá Unicode dựng sẵn (NFC)",
        .normalizeTeencode: "Dịch ngược teencode → tiếng Việt chuẩn",
        .autoPunctuate: "Tự động thêm dấu câu & viết hoa",
        .restoreDiacriticsOffline: "Khôi phục dấu tiếng Việt (Nhanh, ngoại tuyến)",
        .retroConvertTelexVNI: "Chuyển Telex/VNI gõ nhầm → tiếng Việt",
        .cleanFormatting: "Dọn định dạng PDF / Web",
        .modernToneStyle: "Thống nhất dấu kiểu mới (hoà, thuý)",
        .traditionalToneStyle: "Thống nhất dấu kiểu cũ (hòa, thúy)",
        .numberToVietnameseWords: "Đọc số thành chữ tiếng Việt",
        .urlSlug: "Tạo URL slug không dấu",
        .stripAccents: "Bỏ dấu tiếng Việt",
        .vniWindowsToUnicode: "VNI Windows → Unicode",
        .tcvn3ToUnicode: "TCVN3 (ABC) → Unicode",
        .titleCase: "Viết Hoa Đầu Từ",
        .proofreadSpelling: "Sửa lỗi chính tả đồng âm (Ngoại tuyến)",
        .polishVietnameseSentence: "Hoàn thiện câu tiếng Việt (Ngoại tuyến)",
    ]

    var engineMode: TextConverter.LegacyEncoding {
        switch self {
        case .autoToUnicode: .autoToUnicode
        case .normalizeNFC: .nfdToNFC
        case .normalizeTeencode: .normalizeTeencode
        case .autoPunctuate: .autoPunctuate
        case .restoreDiacriticsOffline: .restoreDiacriticsOffline
        case .retroConvertTelexVNI: .retroConvertTelexVNI
        case .cleanFormatting: .cleanFormatting
        case .modernToneStyle: .modernToneStyle
        case .traditionalToneStyle: .traditionalToneStyle
        case .numberToVietnameseWords: .numberToVietnameseWords
        case .urlSlug: .urlSlug
        case .stripAccents: .stripAccents
        case .vniWindowsToUnicode: .vniWindows
        case .tcvn3ToUnicode: .tcvn3
        case .titleCase: .titleCase
        case .proofreadSpelling: .proofreadSpelling
        case .polishVietnameseSentence: .polishVietnameseSentence
        }
    }
}

@available(macOS 14.0, iOS 17.0, *)
struct ConvertVietnameseTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Chuyển mã & Chuẩn hoá tiếng Việt"
    static let description = IntentDescription("Dịch ngược teencode, tự thêm dấu câu, khôi phục dấu, chuyển Telex/VNI gõ nhầm, dọn định dạng, đọc số thành chữ hoặc chuyển mã Unicode.")

    @Parameter(title: "Văn bản")
    var text: String

    @Parameter(title: "Thao tác", default: .normalizeNFC)
    var kind: VietnameseTransformKind

    static var parameterSummary: some ParameterSummary {
        Summary("Chuyển \(\.$text) sang \(\.$kind)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: TextConverter.convert(text, mode: kind.engineMode))
    }
}

@available(macOS 14.0, iOS 17.0, *)
struct StripVietnameseAccentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Bỏ dấu tiếng Việt"
    static let description = IntentDescription("Loại bỏ dấu thanh, dấu mũ và chữ đ/Đ trong văn bản tiếng Việt, giữ nguyên chữ hoa/thường.")

    @Parameter(title: "Văn bản")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Bỏ dấu \(\.$text)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: TextConverter.stripVietnameseAccents(text))
    }
}

@available(macOS 26.0, iOS 26.0, *)
struct RestoreVietnameseDiacriticsIntent: AppIntent {
    static let title: LocalizedStringResource = "Khôi phục dấu tiếng Việt bằng AI"
    static let description = IntentDescription("Thêm lại đầy đủ dấu tiếng Việt theo ngữ cảnh toàn câu bằng mô hình Apple Intelligence cục bộ trên thiết bị.")

    @Parameter(title: "Văn bản không dấu")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Khôi phục dấu tiếng Việt cho \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await WritingSuggestion.runTask(mode: .restoreDiacritics, input: text)
        return .result(value: output.text)
    }
}

@available(macOS 26.0, iOS 26.0, *)
struct ProofreadVietnameseIntent: AppIntent {
    static let title: LocalizedStringResource = "Sửa chính tả tiếng Việt bằng AI"
    static let description = IntentDescription("Rà soát và sửa lỗi chính tả đồng âm tiếng Việt trên thiết bị mà vẫn giữ nguyên ý nghĩa, code và số liệu.")

    @Parameter(title: "Văn bản cần kiểm tra")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Sửa chính tả tiếng Việt cho \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await WritingSuggestion.runTask(mode: .proofreadHomophones, input: text)
        return .result(value: output.text)
    }
}

@available(macOS 26.0, iOS 26.0, *)
struct AutoPunctuateVietnameseIntent: AppIntent {
    static let title: LocalizedStringResource = "Tự động thêm dấu câu tiếng Việt (AI)"
    static let description = IntentDescription("Thêm dấu chấm, dấu phẩy, dấu hỏi và viết hoa đầu câu hợp lý cho đoạn văn tiếng Việt bằng Apple Intelligence trên thiết bị.")

    @Parameter(title: "Văn bản cần thêm dấu câu")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Thêm dấu câu cho \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await WritingSuggestion.runTask(mode: .autoPunctuate, input: text)
        return .result(value: output.text)
    }
}

@available(macOS 26.0, iOS 26.0, *)
struct NormalizeTeencodeAIIntent: AppIntent {
    static let title: LocalizedStringResource = "Dịch ngược teencode tiếng Việt (AI)"
    static let description = IntentDescription("Chuyển teencode và viết tắt chat tiếng Việt về chính tả chuẩn bằng Apple Intelligence trên thiết bị, giữ nguyên URL, mã code và số liệu.")

    @Parameter(title: "Văn bản teencode")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Chuẩn hoá teencode cho \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await WritingSuggestion.runTask(mode: .normalizeTeencode, input: text)
        return .result(value: output.text)
    }
}
