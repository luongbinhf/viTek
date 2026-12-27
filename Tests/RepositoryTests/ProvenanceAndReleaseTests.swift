import Foundation
import Testing

@Suite struct ProvenanceAndReleaseTests {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func caskMatchesGeneratorWithPinnedSHA256AndNoQuarantineBypass() throws {
        let caskURL = root.appendingPathComponent("Casks/vitek.rb")
        let cask = try String(contentsOf: caskURL, encoding: .utf8)
        #expect(!cask.contains("sha256 :no_check"), "Homebrew Cask must pin a real SHA-256")
        #expect(!cask.contains("com.apple.quarantine"), "Release Cask must not strip Gatekeeper quarantine")
        #expect(cask.contains("uninstall quit:"), "Homebrew Cask must uninstall the input method bundle")

        let shaStart = cask.range(of: "sha256 \"")!.upperBound
        let shaEnd = cask.range(of: "\"", range: shaStart..<cask.endIndex)!.lowerBound
        let sha = String(cask[shaStart..<shaEnd])
        #expect(sha.count == 64)

        let versionRaw = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8)
        let version = versionRaw.trimmingCharacters(in: .whitespacesAndNewlines)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [root.appendingPathComponent("scripts/generate_cask.sh").path, version, sha]
        let pipe = Pipe()
        proc.standardOutput = pipe
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)
        #expect(String(data: data, encoding: .utf8) == cask, "Casks/vitek.rb must match scripts/generate_cask.sh output")
    }

    @Test func sourcesDocumentsEveryDataBearingSourceFile() throws {
        let sources = try String(contentsOf: root.appendingPathComponent("SOURCES.md"), encoding: .utf8)
        let required = [
            "TeencodeNormalizer.swift",
            "DiacriticRestorer.swift",
            "SmartPunctuation.swift",
            "VietnameseNumbers.swift",
            "CommonEnglishWords.swift",
            "EnglishAutoLearner.swift",
            "EnglishWordList.swift",
            "EnglishWords.swift",
            "EmojiSuggestions.swift",
            "GlideDecoder.swift",
            "Shortcuts.swift",
            "BuiltinVocabulary.swift",
        ]
        for file in required {
            #expect(sources.contains(file), "SOURCES.md must document provenance for \(file)")
        }
    }
}
