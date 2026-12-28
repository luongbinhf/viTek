import Foundation
import VitekEngine
import VitekSession

// vitek — type key scripts through the engine and print the text they produce.
//
//   vitek "vieetj nam"                 → việt nam
//   vitek --vni "Vie65t Nam"           → Việt Nam
//   echo "hoaf binhf" | vitek --traditional
//
// `⌫` in a script is Backspace. With no script arguments, each line of standard input is a script.

let usage = """
    usage:
      vitek [--telex] [--vni] [--traditional] [--no-spell-check] [--keep-invalid] [--brackets] [--no-english] [--packs <csv>] [script ...]
      vitek --proofread [text ...]
      vitek --polish [text ...]
      vitek --backup-validate <file.vitekbackup>
      vitek --backup-merge <local.vitekbackup> <incoming.vitekbackup>
    """

enum CLIMode {
    case typing
    case proofread
    case polish
    case backupValidate
    case backupMerge
}

func writeStderr(_ message: String) {
    FileHandle.standardError.write(Data(message.utf8))
}

var cliMode: CLIMode = .typing
var options = EngineOptions(automaticallyDetectsMethod: true)
var enabledPacks: Set<DomainVocabularyPack> = []
var positional: [String] = []
var argIndex = 1
let args = CommandLine.arguments
while argIndex < args.count {
    let argument = args[argIndex]
    argIndex += 1
    switch argument {
    case "--vni":
        options.automaticallyDetectsMethod = false
        options.inputMethod = .vni
    case "--telex":
        options.automaticallyDetectsMethod = false
        options.inputMethod = .telex
    case "--traditional": options.toneStyle = .traditional
    case "--no-spell-check": options.spellCheck = false
    case "--keep-invalid": options.restoreInvalidWords = false
    case "--brackets": options.bracketVowels = true
    case "--no-english": options.keepEnglishWords = false
    case "--packs":
        guard argIndex < args.count else {
            writeStderr("\(usage)\n")
            exit(64)
        }
        enabledPacks.formUnion(DomainVocabularyPack.parseCSV(args[argIndex]))
        argIndex += 1
    case "--proofread": cliMode = .proofread
    case "--polish": cliMode = .polish
    case "--backup-validate": cliMode = .backupValidate
    case "--backup-merge": cliMode = .backupMerge
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        if argument.hasPrefix("--") {
            print(usage)
            exit(64)
        }
        positional.append(argument)
    }
}
if !enabledPacks.isEmpty {
    options.customEnglishWords.formUnion(DomainVocabularyPack.protectedEnglishTerms(for: enabledPacks))
}

@MainActor func run(_ script: String) -> String {
    SimulatedTextField.result(of: script, session: InputSession(engine: VitekEngine(options: options)))
}

switch cliMode {
case .typing:
    if positional.isEmpty {
        while let line = readLine() { print(run(line)) }
    } else {
        print(run(positional.joined(separator: " ")))
    }
case .proofread:
    if positional.isEmpty {
        while let line = readLine() { print(TextConverter.convert(line, mode: .proofreadSpelling)) }
    } else {
        print(TextConverter.convert(positional.joined(separator: " "), mode: .proofreadSpelling))
    }
case .polish:
    if positional.isEmpty {
        while let line = readLine() { print(TextConverter.convert(line, mode: .polishVietnameseSentence)) }
    } else {
        print(TextConverter.convert(positional.joined(separator: " "), mode: .polishVietnameseSentence))
    }
case .backupValidate:
    guard positional.count == 1 else {
        writeStderr("\(usage)\n")
        exit(64)
    }
    do {
        let raw = try String(contentsOfFile: positional[0], encoding: .utf8)
        let bundle = try VitekBackupBundle.decode(raw)
        print(bundle.encode(), terminator: "")
    } catch {
        writeStderr("ERROR: invalid .vitekbackup bundle (\(error))\n")
        exit(1)
    }
case .backupMerge:
    guard positional.count == 2 else {
        writeStderr("\(usage)\n")
        exit(64)
    }
    do {
        let localRaw = try String(contentsOfFile: positional[0], encoding: .utf8)
        let incomingRaw = try String(contentsOfFile: positional[1], encoding: .utf8)
        let local = try VitekBackupBundle.decode(localRaw)
        let incoming = try VitekBackupBundle.decode(incomingRaw)
        print(VitekBackupBundle.merge(local: local, incoming: incoming).encode(), terminator: "")
    } catch {
        writeStderr("ERROR: failed to merge .vitekbackup bundles (\(error))\n")
        exit(1)
    }
}
