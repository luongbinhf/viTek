import Testing
import VitekEngine
import VitekSession

@Suite struct DomainVocabularyPacksTests {
    @Test func allPacksPassTokenValidationAndZeroRejections() {
        for pack in DomainVocabularyPack.allCases {
            #expect(!pack.entries.isEmpty)
            #expect(!pack.protectedEnglishTerms.isEmpty)
            let lex = PredictionLexicon.forPacks([pack])
            #expect(lex.rejectedEntryCount == 0, "Pack \(pack.rawValue) has rejected entries")
            #expect(lex.entryCount == PredictionLexicon.standard.entryCount + pack.entries.count)
        }
        let allLex = PredictionLexicon.forPacks(Set(DomainVocabularyPack.allCases))
        #expect(allLex.rejectedEntryCount == 0)
    }

    @Test func csvAndBitmaskRoundtripDeterministically() {
        let parsed = DomainVocabularyPack.parseCSV("Medical, unknown , TECH, finance ")
        #expect(parsed == [.technology, .finance, .medical])
        #expect(DomainVocabularyPack.formatCSV(parsed) == "tech,finance,medical")
        let mask = DomainVocabularyPack.bitmask(for: parsed)
        #expect(mask == 11)
        #expect(DomainVocabularyPack.fromBitmask(mask) == parsed)
        #expect(DomainVocabularyPack.parseCSV("").isEmpty)
        #expect(DomainVocabularyPack.formatCSV([]).isEmpty)
    }

    @Test func packOffVsPackOnIsolation() {
        let checks: [(DomainVocabularyPack, String, String)] = [
            (.technology, "triển khai lên ", "production"),
            (.finance, "bảng cân đối ", "kế toán"),
            (.legal, "biên bản thanh lý ", "hợp đồng"),
            (.medical, "chụp cộng ", "hưởng từ"),
        ]
        for (pack, context, expected) in checks {
            let off = WordPrediction.suggest(
                context: context,
                prefix: "",
                lexicon: .standard,
                completePhrases: true
            ).map(\.text)
            #expect(!off.contains(expected), "Pack '\(pack.rawValue)' leaked '\(expected)' when disabled")

            let on = WordPrediction.suggest(
                context: context,
                prefix: "",
                lexicon: PredictionLexicon.forPacks([pack]),
                completePhrases: true
            ).map(\.text)
            #expect(on.contains(expected), "Pack '\(pack.rawValue)' missing '\(expected)' in \(on)")
        }
    }

    @Test func protectedEnglishTermsPreventTelexMangling() {
        let cases: [(DomainVocabularyPack, String, String)] = [
            (.technology, "terraform ", "teraform "),
            (.finance, "offshore ", "ofshore "),
            (.legal, "affidavit ", "afidavit "),
            (.medical, "arrhythmia ", "arhythmia "),
        ]
        for (pack, typed, expectedOff) in cases {
            let offOut = SimulatedTextField.result(
                of: typed,
                session: InputSession(engine: VitekEngine(options: EngineOptions(automaticallyDetectsMethod: true)))
            )
            #expect(offOut == expectedOff)

            var opts = EngineOptions(automaticallyDetectsMethod: true)
            opts.customEnglishWords = DomainVocabularyPack.protectedEnglishTerms(for: [pack])
            let onOut = SimulatedTextField.result(
                of: typed,
                session: InputSession(engine: VitekEngine(options: opts))
            )
            #expect(onOut == typed)
        }
    }

    @Test func backupBundleRoundtripsVocabularyPacks() throws {
        let raw = #"{"formatVersion":1,"exportedAt":42,"settings":{"vocabularyPacks":"tech,finance"}}"#
        let decoded = try VitekBackupBundle.decode(raw)
        #expect(decoded.settings["vocabularyPacks"] == "tech,finance")
        let encoded = decoded.encode()
        #expect(encoded.contains(#""vocabularyPacks": "tech,finance""#))

        let incoming = try VitekBackupBundle.decode(#"{"formatVersion":1,"exportedAt":99,"settings":{"vocabularyPacks":"legal,medical"}}"#)
        let merged = VitekBackupBundle.merge(local: decoded, incoming: incoming)
        #expect(merged.settings["vocabularyPacks"] == "legal,medical")
    }
}
