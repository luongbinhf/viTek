import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Dispatch)
import Dispatch
#endif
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
      vitek --backup-encrypt <in.vitekbackup> <out.viteksync> [--passphrase-env VAR | --passphrase-file PATH] [--iterations N]
      vitek --backup-decrypt <in.viteksync> [out.vitekbackup] [--passphrase-env VAR | --passphrase-file PATH]
      vitek --sync-folder <local.vitekbackup> <sync-dir> [--passphrase-env VAR | --passphrase-file PATH] [--iterations N]
      vitek --sync-webdav <local.vitekbackup> <https://.../viTek-sync.viteksync> [--passphrase-env VAR | --passphrase-file PATH] [--webdav-user USER] [--webdav-pass-env VAR] [--iterations N]
    """

enum CLIMode {
    case typing
    case proofread
    case polish
    case backupValidate
    case backupMerge
    case backupEncrypt
    case backupDecrypt
    case syncFolder
    case syncWebDAV
}

func writeStderr(_ message: String) {
    FileHandle.standardError.write(Data(message.utf8))
}

final class HTTPResponseBox: @unchecked Sendable {
    var data: Data?
    var response: URLResponse?
    var error: Error?
}

func resolvePassphrase(envVar: String, filePath: String?) -> String {
    if let filePath {
        guard let raw = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            writeStderr("ERROR: failed to read passphrase file '\(filePath)'\n")
            exit(1)
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            writeStderr("ERROR: passphrase file '\(filePath)' is empty\n")
            exit(1)
        }
        return trimmed
    }
    guard let value = ProcessInfo.processInfo.environment[envVar], !value.isEmpty else {
        writeStderr("ERROR: missing sync passphrase; set $\(envVar) or pass --passphrase-file <path>\n")
        exit(1)
    }
    return value
}

func isAllowedWebDAVURL(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else { return false }
    if scheme == "https" { return true }
    if scheme == "http" {
        let host = url.host?.lowercased() ?? ""
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }
    return false
}

func performHTTP(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
    let box = HTTPResponseBox()
    let sem = DispatchSemaphore(value: 0)
    let task = URLSession.shared.dataTask(with: request) { data, response, error in
        box.data = data
        box.response = response
        box.error = error
        sem.signal()
    }
    task.resume()
    sem.wait()
    if let error = box.error { throw error }
    guard let http = box.response as? HTTPURLResponse else {
        throw NSError(domain: "vitek-cli", code: 1, userInfo: [NSLocalizedDescriptionKey: "Non-HTTP response"])
    }
    return (box.data ?? Data(), http)
}

func readLocalBundleOrEmpty(_ path: String) throws -> VitekBackupBundle {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: url.path) else {
        return VitekBackupBundle(exportedAt: Int(Date().timeIntervalSince1970))
    }
    let raw = try String(contentsOf: url, encoding: .utf8)
    return try VitekBackupBundle.decode(raw)
}

var cliMode: CLIMode = .typing
var options = EngineOptions(automaticallyDetectsMethod: true)
var enabledPacks: Set<DomainVocabularyPack> = []
var passphraseEnv = "VITEK_SYNC_PASSPHRASE"
var passphraseFile: String?
var iterations = VitekEncryptedBackup.defaultIterations
var webdavUser: String?
var webdavPassEnv = "VITEK_WEBDAV_PASSWORD"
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
    case "--passphrase-env":
        guard argIndex < args.count else { writeStderr("\(usage)\n"); exit(64) }
        passphraseEnv = args[argIndex]
        argIndex += 1
    case "--passphrase-file":
        guard argIndex < args.count else { writeStderr("\(usage)\n"); exit(64) }
        passphraseFile = args[argIndex]
        argIndex += 1
    case "--iterations":
        guard argIndex < args.count, let parsed = Int(args[argIndex]) else {
            writeStderr("\(usage)\n"); exit(64)
        }
        iterations = parsed
        argIndex += 1
    case "--webdav-user":
        guard argIndex < args.count else { writeStderr("\(usage)\n"); exit(64) }
        webdavUser = args[argIndex]
        argIndex += 1
    case "--webdav-pass-env":
        guard argIndex < args.count else { writeStderr("\(usage)\n"); exit(64) }
        webdavPassEnv = args[argIndex]
        argIndex += 1
    case "--proofread": cliMode = .proofread
    case "--polish": cliMode = .polish
    case "--backup-validate": cliMode = .backupValidate
    case "--backup-merge": cliMode = .backupMerge
    case "--backup-encrypt": cliMode = .backupEncrypt
    case "--backup-decrypt": cliMode = .backupDecrypt
    case "--sync-folder": cliMode = .syncFolder
    case "--sync-webdav": cliMode = .syncWebDAV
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
case .backupEncrypt:
    guard positional.count == 2 else {
        writeStderr("\(usage)\n")
        exit(64)
    }
    let passphrase = resolvePassphrase(envVar: passphraseEnv, filePath: passphraseFile)
    do {
        let raw = try String(contentsOfFile: positional[0], encoding: .utf8)
        let bundle = try VitekBackupBundle.decode(raw)
        let envelope = try VitekEncryptedBackup.seal(bundle, passphrase: passphrase, iterations: iterations)
        let outURL = URL(fileURLWithPath: positional[1])
        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(envelope.utf8).write(to: outURL, options: .atomic)
        print("Encrypted -> \(positional[1]) (PBKDF2-HMAC-SHA256 \(iterations) + ChaCha20-Poly1305)")
    } catch {
        writeStderr("ERROR: failed to encrypt .vitekbackup (\(error))\n")
        exit(1)
    }
case .backupDecrypt:
    guard positional.count == 1 || positional.count == 2 else {
        writeStderr("\(usage)\n")
        exit(64)
    }
    let passphrase = resolvePassphrase(envVar: passphraseEnv, filePath: passphraseFile)
    do {
        let envRaw = try String(contentsOfFile: positional[0], encoding: .utf8)
        let bundle = try VitekEncryptedBackup.open(envRaw, passphrase: passphrase)
        let encoded = bundle.encode()
        if positional.count == 2 {
            let outURL = URL(fileURLWithPath: positional[1])
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(encoded.utf8).write(to: outURL, options: .atomic)
            print("Decrypted -> \(positional[1])")
        } else {
            print(encoded, terminator: "")
        }
    } catch {
        writeStderr("ERROR: failed to decrypt .viteksync (\(error))\n")
        exit(1)
    }
case .syncFolder:
    guard positional.count == 2 else {
        writeStderr("\(usage)\n")
        exit(64)
    }
    let passphrase = resolvePassphrase(envVar: passphraseEnv, filePath: passphraseFile)
    do {
        let localURL = URL(fileURLWithPath: positional[0])
        let syncDir = URL(fileURLWithPath: positional[1], isDirectory: true)
        try FileManager.default.createDirectory(at: syncDir, withIntermediateDirectories: true)
        let remoteURL = syncDir.appendingPathComponent("viTek-sync.viteksync")

        let local = try readLocalBundleOrEmpty(localURL.path)
        let merged: VitekBackupBundle
        if FileManager.default.fileExists(atPath: remoteURL.path) {
            let remoteRaw = try String(contentsOf: remoteURL, encoding: .utf8)
            let remote = try VitekEncryptedBackup.open(remoteRaw, passphrase: passphrase)
            merged = VitekBackupBundle.merge(local: local, incoming: remote)
        } else {
            merged = local
        }
        let envelope = try VitekEncryptedBackup.seal(merged, passphrase: passphrase, iterations: iterations)
        try Data(envelope.utf8).write(to: remoteURL, options: .atomic)
        try FileManager.default.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(merged.encode().utf8).write(to: localURL, options: .atomic)
        print("Synced encrypted folder -> \(remoteURL.path)")
    } catch {
        writeStderr("ERROR: encrypted folder sync failed (\(error))\n")
        exit(1)
    }
case .syncWebDAV:
    guard positional.count == 2,
          let remoteURL = URL(string: positional[1]),
          isAllowedWebDAVURL(remoteURL) else {
        writeStderr("ERROR: WebDAV URL must use https:// (or http://localhost for local testing)\n")
        exit(64)
    }
    let passphrase = resolvePassphrase(envVar: passphraseEnv, filePath: passphraseFile)
    var authHeader: String?
    if let user = webdavUser, !user.isEmpty {
        let webdavPass = ProcessInfo.processInfo.environment[webdavPassEnv] ?? ""
        let creds = Data("\(user):\(webdavPass)".utf8).base64EncodedString()
        authHeader = "Basic \(creds)"
    }
    do {
        let localURL = URL(fileURLWithPath: positional[0])
        let local = try readLocalBundleOrEmpty(localURL.path)

        var getReq = URLRequest(url: remoteURL)
        getReq.httpMethod = "GET"
        getReq.timeoutInterval = 30
        if let authHeader { getReq.setValue(authHeader, forHTTPHeaderField: "Authorization") }
        let (getData, getResp) = try performHTTP(getReq)

        let merged: VitekBackupBundle
        var etag: String?
        if getResp.statusCode == 200 {
            guard let envRaw = String(data: getData, encoding: .utf8) else {
                writeStderr("ERROR: WebDAV payload is not valid UTF-8\n")
                exit(1)
            }
            let remote = try VitekEncryptedBackup.open(envRaw, passphrase: passphrase)
            merged = VitekBackupBundle.merge(local: local, incoming: remote)
            etag = getResp.value(forHTTPHeaderField: "ETag")
        } else if getResp.statusCode == 404 {
            merged = local
        } else {
            writeStderr("ERROR: WebDAV GET failed with HTTP \(getResp.statusCode)\n")
            exit(1)
        }

        let envelope = try VitekEncryptedBackup.seal(merged, passphrase: passphrase, iterations: iterations)
        var putReq = URLRequest(url: remoteURL)
        putReq.httpMethod = "PUT"
        putReq.timeoutInterval = 30
        putReq.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let authHeader { putReq.setValue(authHeader, forHTTPHeaderField: "Authorization") }
        if let etag, !etag.isEmpty { putReq.setValue(etag, forHTTPHeaderField: "If-Match") }
        putReq.httpBody = Data(envelope.utf8)
        let (_, putResp) = try performHTTP(putReq)
        guard (200...299).contains(putResp.statusCode) else {
            writeStderr("ERROR: WebDAV PUT failed with HTTP \(putResp.statusCode)\n")
            exit(1)
        }

        try FileManager.default.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(merged.encode().utf8).write(to: localURL, options: .atomic)
        print("Synced encrypted WebDAV -> \(remoteURL.absoluteString) (HTTP \(putResp.statusCode))")
    } catch {
        writeStderr("ERROR: WebDAV sync failed (\(error))\n")
        exit(1)
    }
}
