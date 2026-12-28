/// Comparing words the way a Vietnamese typist builds them: letters first, marks and tones later.
public enum Spelling {
    /// Coarse dictionary index only. Always verify a match with `word(_:continues:)`:
    /// folding must never erase the accents the user explicitly typed.
    public static func lookupKey(_ text: String) -> String {
        let utf8 = text.utf8
        if utf8.allSatisfy({ $0 < 128 }) {
            if !utf8.contains(where: { $0 >= 0x41 && $0 <= 0x5A }) {
                return text
            }
            let count = utf8.count
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: count) { buffer in
                var i = 0
                for byte in utf8 {
                    buffer[i] = ASCII.lowercased(byte)
                    i += 1
                }
                return String(decoding: UnsafeBufferPointer(start: buffer.baseAddress, count: count), as: UTF8.self)
            }
        }
        var out = ""
        out.reserveCapacity(utf8.count)
        for character in text {
            if let parsed = parse(character) {
                out.unicodeScalars.append(Unicode.Scalar(parsed.form.base))
            } else if let ascii = character.asciiValue {
                out.unicodeScalars.append(Unicode.Scalar(ASCII.lowercased(ascii)))
            } else {
                out.append(character.lowercased())
            }
        }
        return out
    }

    /// True when `word` can be what the user is typing as `prefix`. A letter typed without a mark
    /// or tone matches any marked form of it (`ngu` → người, `d` → đ); a mark or tone that was typed
    /// must be in `word` (`ngư` continues to người but not to ngủ). Case is ignored.
    public static func word(_ word: String, continues prefix: String) -> Bool {
        if prefix.isEmpty { return true }
        if word == prefix { return true }
        var pIdx = prefix.startIndex
        var wIdx = word.startIndex
        while pIdx < prefix.endIndex {
            guard wIdx < word.endIndex else { return false }
            let t = prefix[pIdx]
            let c = word[wIdx]
            if let tb = t.asciiValue, let cb = c.asciiValue {
                if ASCII.lowercased(tb) != ASCII.lowercased(cb) { return false }
            } else if let tl = parse(t), let cl = parse(c) {
                guard tl.form.base == cl.form.base else { return false }
                if tl.form.mark != .none, tl.form.mark != cl.form.mark { return false }
                if tl.tone != .level, tl.tone != cl.tone { return false }
            } else if t.lowercased() != c.lowercased() {
                return false
            }
            pIdx = prefix.index(after: pIdx)
            wIdx = word.index(after: wIdx)
        }
        return true
    }

    /// True when `ascii` is already a complete unaccented Vietnamese syllable (e.g. `"co"`, `"an"`, `"em"`)
    /// or composes into a marked Vietnamese syllable under default Telex (e.g. `"cas"` → `"cá"`, `"too"` → `"tô"`).
    public static func isCollisionProneAbbreviation(_ ascii: String) -> Bool {
        guard !ascii.isEmpty else { return true }
        var forms: [Form] = []
        forms.reserveCapacity(ascii.utf8.count)
        for ch in ascii {
            guard let byte = ch.asciiValue, ASCII.isLetter(byte) else { return true }
            forms.append(Form(ASCII.lowercased(byte)))
        }
        if Orthography.isComplete(forms, tone: .level) {
            return true
        }
        var engine = VitekEngine()
        for ch in ascii.lowercased() {
            _ = engine.type(ch)
        }
        let committed = engine.finish()?.text ?? ascii.lowercased()
        return committed != ascii.lowercased()
    }

    /// True when `word` is a single complete Vietnamese syllable according to `Orthography`.
    public static func isValidVietnameseSyllable(_ word: String) -> Bool {
        guard !word.isEmpty, word.utf8.count <= 28 else { return false }
        var forms: [Form] = []
        forms.reserveCapacity(7)
        var tone: Tone = .level
        for ch in word {
            guard forms.count < 7, let parsed = parse(ch) else { return false }
            if parsed.tone != .level {
                guard tone == .level else { return false }
                tone = parsed.tone
            }
            forms.append(parsed.form)
        }
        return Orthography.isComplete(forms, tone: tone)
    }

    /// Re-places the tone mark of a single Vietnamese syllable to match `style`
    /// (`modern`: `hoà, khoẻ, thuý` vs `traditional`: `hòa, khỏe, thúy`), preserving letter case.
    /// Non-Vietnamese tokens or syllables without tones are returned unchanged.
    public static func normalizeToneStyle(_ word: String, style: ToneStyle) -> String {
        guard !word.isEmpty else { return word }
        var letters: [Letter] = []
        letters.reserveCapacity(word.count)
        var tone: Tone = .level
        for ch in word {
            if let byte = ch.asciiValue, ASCII.isLetter(byte) {
                let isUpper = byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")
                letters.append(Letter(form: Form(ASCII.lowercased(byte)), isUppercase: isUpper))
            } else if let parsed = Glyphs.parse(ch) {
                if parsed.tone != .level {
                    guard tone == .level else { return word }
                    tone = parsed.tone
                }
                letters.append(parsed.letter)
            } else {
                return word
            }
        }
        guard tone != .level,
              Orthography.isComplete(letters, tone: tone),
              let toneIndex = Orthography.toneIndex(letters, style: style) else {
            return word
        }
        var result = ""
        result.reserveCapacity(word.utf8.count)
        for (idx, letter) in letters.enumerated() {
            result.append(Glyphs.character(letter, tone: idx == toneIndex ? tone : .level))
        }
        return result
    }

    private static func parse(_ character: Character) -> (form: Form, tone: Tone)? {
        if let byte = character.asciiValue, ASCII.isLetter(byte) { return (Form(ASCII.lowercased(byte)), .level) }
        return Glyphs.parse(character).map { ($0.letter.form, $0.tone) }
    }
}
