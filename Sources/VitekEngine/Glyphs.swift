/// Precomposed (NFC) characters for every Vietnamese letter and tone, and the reverse lookup.
enum Glyphs {
    private struct Row: Sendable {
        let form: Form
        /// Indexed by `Tone.rawValue`: level, grave, acute, hook, tilde, dot.
        let lower: [Character]
        let upper: [Character]
    }

    private static let rowA = Row(form: Form("a"), lower: Array("aàáảãạ"), upper: Array("AÀÁẢÃẠ"))
    private static let rowABreve = Row(form: Form("a", .breve), lower: Array("ăằắẳẵặ"), upper: Array("ĂẰẮẲẴẶ"))
    private static let rowACirc = Row(form: Form("a", .circumflex), lower: Array("âầấẩẫậ"), upper: Array("ÂẦẤẨẪẬ"))
    private static let rowE = Row(form: Form("e"), lower: Array("eèéẻẽẹ"), upper: Array("EÈÉẺẼẸ"))
    private static let rowECirc = Row(form: Form("e", .circumflex), lower: Array("êềếểễệ"), upper: Array("ÊỀẾỂỄỆ"))
    private static let rowI = Row(form: Form("i"), lower: Array("iìíỉĩị"), upper: Array("IÌÍỈĨỊ"))
    private static let rowO = Row(form: Form("o"), lower: Array("oòóỏõọ"), upper: Array("OÒÓỎÕỌ"))
    private static let rowOCirc = Row(form: Form("o", .circumflex), lower: Array("ôồốổỗộ"), upper: Array("ÔỒỐỔỖỘ"))
    private static let rowOHorn = Row(form: Form("o", .horn), lower: Array("ơờớởỡợ"), upper: Array("ƠỜỚỞỠỢ"))
    private static let rowU = Row(form: Form("u"), lower: Array("uùúủũụ"), upper: Array("UÙÚỦŨỤ"))
    private static let rowUHorn = Row(form: Form("u", .horn), lower: Array("ưừứửữự"), upper: Array("ƯỪỨỬỮỰ"))
    private static let rowY = Row(form: Form("y"), lower: Array("yỳýỷỹỵ"), upper: Array("YỲÝỶỸỴ"))

    private static let rows: [Row] = [
        rowA, rowABreve, rowACirc, rowE, rowECirc, rowI,
        rowO, rowOCirc, rowOHorn, rowU, rowUHorn, rowY,
    ]

    private static let stroke = Form("d", .stroke)

    private static let parsed: [Character: (letter: Letter, tone: Tone)] = {
        var table: [Character: (letter: Letter, tone: Tone)] = [:]
        for row in rows {
            for tone in Tone.allCases {
                let index = Int(tone.rawValue)
                table[row.lower[index]] = (Letter(form: row.form, isUppercase: false), tone)
                table[row.upper[index]] = (Letter(form: row.form, isUppercase: true), tone)
            }
        }
        table["đ"] = (Letter(form: stroke, isUppercase: false), .level)
        table["Đ"] = (Letter(form: stroke, isUppercase: true), .level)
        return table
    }()

    /// Every Vietnamese-specific character this table knows, for tests and tools.
    static var allVietnameseCharacters: [Character] { Array(parsed.keys) }

    @inline(__always)
    static func character(_ letter: Letter, tone: Tone) -> Character {
        let index = Int(tone.rawValue)
        let upper = letter.isUppercase
        switch (letter.form.base, letter.form.mark) {
        case (ASCII.a, .none): return (upper ? rowA.upper : rowA.lower)[index]
        case (ASCII.a, .breve): return (upper ? rowABreve.upper : rowABreve.lower)[index]
        case (ASCII.a, .circumflex): return (upper ? rowACirc.upper : rowACirc.lower)[index]
        case (ASCII.e, .none): return (upper ? rowE.upper : rowE.lower)[index]
        case (ASCII.e, .circumflex): return (upper ? rowECirc.upper : rowECirc.lower)[index]
        case (ASCII.i, .none): return (upper ? rowI.upper : rowI.lower)[index]
        case (ASCII.o, .none): return (upper ? rowO.upper : rowO.lower)[index]
        case (ASCII.o, .circumflex): return (upper ? rowOCirc.upper : rowOCirc.lower)[index]
        case (ASCII.o, .horn): return (upper ? rowOHorn.upper : rowOHorn.lower)[index]
        case (ASCII.u, .none): return (upper ? rowU.upper : rowU.lower)[index]
        case (ASCII.u, .horn): return (upper ? rowUHorn.upper : rowUHorn.lower)[index]
        case (ASCII.y, .none): return (upper ? rowY.upper : rowY.lower)[index]
        case (ASCII.d, .stroke): return upper ? "Đ" : "đ"
        default:
            let base = upper ? ASCII.uppercased(letter.form.base) : letter.form.base
            return Character(Unicode.Scalar(base))
        }
    }

    /// The letter and tone a precomposed Vietnamese character stands for (`ệ` → ê + dot).
    /// ASCII letters are not in the table; callers handle them directly.
    static func parse(_ character: Character) -> (letter: Letter, tone: Tone)? {
        parsed[character]
    }
}
