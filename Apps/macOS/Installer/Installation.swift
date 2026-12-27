import AppKit
import Carbon
import Security

/// Install per user, then let Text Input Sources handle registration and system consent.
@MainActor
enum Installation {
    static let bundleID = "io.github.luongbinhf.inputmethod.viTek"

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func install() async throws -> URL {
        let files = FileManager.default
        let payload = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/viTek.app")
        let library = try files.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let destination = library.appendingPathComponent("Input Methods/viTek.app")
        try await update(from: payload, to: destination)
        return destination
    }

    /// Shared by the GUI and dev installer. Validate first, leave the selected input session,
    /// stop the old server gracefully, then atomically replace the bundle. Never kill the menu agent.
    static func update(from payload: URL, to destination: URL) async throws {
        try validate(payload)
        let files = FileManager.default
        if files.contentsEqual(atPath: payload.path, andPath: destination.path) { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter {
            $0.bundleURL?.standardizedFileURL == destination.standardizedFileURL
        }
        if !running.isEmpty, isSelected { try await selectFallback() }
        for app in running where !app.isTerminated {
            guard app.terminate() || app.isTerminated else {
                throw Failure(message: "Không thể dừng phiên viTek cũ an toàn. Hãy chuyển nguồn nhập rồi thử lại.")
            }
        }
        for _ in 0..<40 {
            if running.allSatisfy(\.isTerminated) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard running.allSatisfy(\.isTerminated) else {
            throw Failure(message: "Phiên viTek cũ chưa kết thúc; bản cài được giữ nguyên. Hãy chuyển nguồn nhập rồi thử lại.")
        }
        try copyInputMethod(from: payload, to: destination)
        // Only prune global LaunchServices registrations when installing to the canonical
        // `~/Library/Input Methods` destination; temp smoke tests and custom `INSTALL_DIR`
        // runs must never kill or unregister the user's active IME.
        if isCanonicalDestination(destination) {
            await pruneStaleRegistrations(keeping: destination)
        }
    }

    static func isCanonicalDestination(_ url: URL) -> Bool {
        let canonical = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Input Methods/viTek.app")
            .standardizedFileURL
        return url.standardizedFileURL == canonical
    }

    /// Unregisters stale `viTek.app` copies (DerivedData, DMG stages, `/Applications/Cài viTek.app/...`)
    /// so macOS `HIToolbox` and `IMKLaunchAgent` always bind exclusively to `destination`.
    static func pruneStaleRegistrations(keeping destination: URL) async {
        let keep = destination.standardizedFileURL
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        var staleURLs: [URL] = []
        var staleApps: [NSRunningApplication] = []
        for url in NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID) {
            let candidate = url.standardizedFileURL
            guard candidate != keep, !candidate.path.hasPrefix("/Library/Input Methods/") else { continue }
            staleURLs.append(candidate)
            for staleApp in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                where staleApp.bundleURL?.standardizedFileURL == candidate {
                _ = staleApp.terminate()
                staleApps.append(staleApp)
            }
        }
        // Wait briefly for terminated stale processes to exit before unregistering/relaunching.
        if !staleApps.isEmpty {
            for _ in 0..<25 {
                if staleApps.allSatisfy(\.isTerminated) { break }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        let stalePaths = staleURLs.map(\.path)
        let keepPath = keep.path
        await Task.detached(priority: .utility) {
            for path in stalePaths {
                _ = Self.runLSRegister(lsregister, arguments: ["-u", path])
            }
            _ = Self.runLSRegister(lsregister, arguments: ["-f", "-R", "-trusted", keepPath])
        }.value
    }

    nonisolated private static func runLSRegister(_ path: String, arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    private static func validate(_ payload: URL) throws {
        let files = FileManager.default
        guard let app = Bundle(url: payload), app.bundleIdentifier == bundleID,
              let executable = app.executableURL, files.isExecutableFile(atPath: executable.path),
              app.url(forResource: "AppIcon", withExtension: "icns") != nil else {
            throw Failure(message: "Bộ cài thiếu ứng dụng viTek hoặc logo. Hãy mở lại từ bản DMG đầy đủ.")
        }
        try verifyPayloadSignature(payload)
    }

    private static func verifyPayloadSignature(_ payload: URL) throws {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(payload as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else {
            throw Failure(message: "Không đọc được chữ ký của bản viTek đi kèm.")
        }
        let installerTeam = teamIdentifier(of: Bundle.main.bundleURL)
        var requirement: SecRequirement?
        if let installerTeam, !installerTeam.isEmpty {
            let reqStr = "anchor apple generic and certificate leaf[subject.OU] = \"\(installerTeam)\""
            guard SecRequirementCreateWithString(reqStr as CFString, [], &requirement) == errSecSuccess else {
                throw Failure(message: "Không khởi tạo được điều kiện xác minh chữ ký.")
            }
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        let status = SecStaticCodeCheckValidity(code, flags, requirement)
        if status == errSecSuccess { return }
        // Unsigned or linker-only ad-hoc bundles without CodeResources (-67062 / -67056) are permitted
        // only when the running installer itself is an unsigned/ad-hoc local or CI build.
        if installerTeam == nil && (status == errSecCSUnsigned || status == OSStatus(errSecCSResourcesNotFound)) {
            return
        }
        throw Failure(message: "Chữ ký bundle viTek không hợp lệ hoặc đã bị thay đổi (mã \(status)).")
    }

    private static func teamIdentifier(of bundleURL: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return nil }
        var infoCF: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF) == errSecSuccess,
              let info = infoCF as? [String: Any],
              let teamID = info[kSecCodeInfoTeamIdentifier as String] as? String,
              !teamID.isEmpty else { return nil }
        return teamID
    }

    static func copyInputMethod(from payload: URL, to destination: URL) throws {
        let files = FileManager.default
        try validate(payload)
        let directory = destination.deletingLastPathComponent()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                    appropriateFor: directory, create: true)
        defer { try? files.removeItem(at: staging) }
        let copy = staging.appendingPathComponent("viTek.app")
        try files.copyItem(at: payload, to: copy)
        if files.fileExists(atPath: destination.path) {
            guard Bundle(url: destination)?.bundleIdentifier == bundleID else {
                throw Failure(message: "Thư mục nguồn nhập đã có một ứng dụng khác cùng tên viTek.app.")
            }
            _ = try files.replaceItemAt(destination, withItemAt: copy, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: copy, to: destination)
        }
    }

    private static var isSelected: Bool {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let id = TISGetInputSourceProperty(current, kTISPropertyBundleID) else { return false }
        return Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String == bundleID
    }

    private static func selectFallback() async throws {
        guard let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              TISSelectInputSource(layout) == noErr else {
            throw Failure(message: "Chưa kết thúc được phiên nhập cũ. Chọn ABC trong menu nguồn nhập rồi thử lại.")
        }
        guard try await waitForSelection(vitek: false) else {
            throw Failure(message: "Phiên nhập cũ chưa chuyển sang ABC; bản cài được giữ nguyên để thử lại.")
        }
    }

    private static func waitForSelection(vitek: Bool) async throws -> Bool {
        for _ in 0..<50 {
            if isSelected == vitek { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return isSelected == vitek
    }

    static func reconnect(at url: URL) async throws {
        if isSelected { try await selectFallback() }
        try await activate(at: url)
    }

    static func activate(at url: URL) async throws {
        if isCanonicalDestination(url) {
            await pruneStaleRegistrations(keeping: url)
        }
        let status = TISRegisterInputSource(url as CFURL)
        guard status == noErr else {
            throw Failure(message: "macOS chưa đăng ký được viTek (\(status)). Bản cài vẫn được giữ nguyên để thử lại.")
        }
        let filter = [kTISPropertyBundleID as String: bundleID] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = sources.first(where: { source in
                  guard let value = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsSelectCapable) else { return false }
                  return Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue() == kCFBooleanTrue
              }) else {
            throw Failure(message: "macOS chưa nhận nguồn nhập viTek. Trong Bàn phím → Nhập văn bản, thêm viTek trong nhóm Tiếng Việt rồi thử lại.")
        }
        let enabledProperty = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled)
        let alreadyEnabled = enabledProperty.map {
            Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue() == kCFBooleanTrue
        } ?? false
        let enabled = alreadyEnabled ? noErr : TISEnableInputSource(source)
        guard enabled == noErr else {
            throw Failure(message: "Chưa bật được viTek (\(enabled)). Hãy cho phép bật nguồn nhập khi macOS hỏi rồi thử lại.")
        }
        guard TISSelectInputSource(source) == noErr, try await waitForSelection(vitek: true) else {
            throw Failure(message: "Ô nhập hiện tại chưa cho chọn viTek. Chọn một ô văn bản thường rồi thử lại.")
        }
        // Give IMKLaunchAgent a brief window to spawn the newly selected server before launching manually.
        try await Task.sleep(for: .milliseconds(150))
        let targetURL = url.standardizedFileURL
        let hasTargetRunning = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.bundleURL?.standardizedFileURL == targetURL && !$0.isTerminated }
        if !hasTargetRunning {
            let launch = NSWorkspace.OpenConfiguration()
            launch.activates = false
            launch.addsToRecentItems = false
            let running = try await NSWorkspace.shared.openApplication(at: targetURL, configuration: launch)
            guard running.bundleURL?.standardizedFileURL == targetURL else {
                throw Failure(message: "macOS đã mở một bản viTek khác. Bản cài được giữ nguyên để thử lại.")
            }
        }
        let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        guard !version.isEmpty, try await InputMethodConnection.check(version: version, bundleURL: url) else {
            throw Failure(message: "Đã chọn nguồn nhập nhưng viTek chưa trả lời. Bấm Thử lại để kết nối lại; nếu chỉ một ứng dụng không nhận phím, mở lại ứng dụng đó.")
        }
    }
}
