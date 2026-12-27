#if os(macOS)
import AppKit
import Darwin

/// A nonce/version handshake verifies that selection reached a live input-method process.
/// No typed text, application context, or preferences are sent through distributed notifications.
@MainActor final class InputMethodConnection: NSObject {
    private static let ping = Notification.Name("io.github.luongbinhf.viTek.connection.ping")
    private static let pong = Notification.Name("io.github.luongbinhf.viTek.connection.pong")
    private let center = DistributedNotificationCenter.default()
    private var expectedNonce: String?
    private var expectedVersion: String?
    private var expectedPath: String?
    private var answeredPID: Int32?
    private var answered = false

    static func responder() -> InputMethodConnection {
        let connection = InputMethodConnection()
        connection.center.addObserver(connection, selector: #selector(reply(_:)), name: ping, object: nil)
        return connection
    }

    static func check(version: String, bundleURL: URL, timeout: Duration = .seconds(8)) async throws -> Bool {
        try Task.checkCancellation()
        let connection = InputMethodConnection()
        let nonce = UUID().uuidString
        connection.expectedNonce = nonce
        connection.expectedVersion = version
        connection.expectedPath = bundleURL.standardizedFileURL.path
        connection.center.addObserver(connection, selector: #selector(receive(_:)), name: pong, object: nonce)
        defer { connection.center.removeObserver(connection) }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            try Task.checkCancellation()
            connection.center.postNotificationName(ping, object: nonce, userInfo: nil, deliverImmediately: true)
            // Only pump RunLoop synchronously in CLI harnesses without an active NSApplication event loop;
            // inside the running IME / GUI app, awaiting Task.sleep lets the main run loop deliver notifications
            // without stalling active typing.
            if NSApp == nil || !NSApp.isRunning {
                connection.receiveReplies()
            }
            try Task.checkCancellation()
            if connection.answered {
                // Corroborate the notification reply against a live kernel process whose executable
                // path actually resides inside `bundleURL`.
                if Self.hasLiveProcess(at: bundleURL, pid: connection.answeredPID) {
                    return true
                }
                connection.answered = false
                connection.answeredPID = nil
            }
            try await Task.sleep(for: min(.milliseconds(100), clock.now.duration(to: deadline)))
        }
        try Task.checkCancellation()
        return false
    }

    private static func hasLiveProcess(at bundleURL: URL, pid: Int32?) -> Bool {
        let target = bundleURL.standardizedFileURL.resolvingSymlinksInPath()
        let prefix = target.path + "/"
        if let pid, pid > 0 {
            var buf = [CChar](repeating: 0, count: 4096)
            let len = proc_pidpath(pid, &buf, UInt32(buf.count))
            if len > 0 {
                let execPath = URL(fileURLWithPath: String(decoding: buf.prefix(Int(len)).map { UInt8(bitPattern: $0) }, as: UTF8.self))
                    .standardizedFileURL.resolvingSymlinksInPath().path
                if execPath.hasPrefix(prefix) {
                    return true
                }
            }
        }
        if let id = Bundle(url: target)?.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains(where: { $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == target && !$0.isTerminated }) {
            return true
        }
        return false
    }

    private func receiveReplies() {
        RunLoop.current.run(until: Date().addingTimeInterval(0.025))
    }

    @objc private func reply(_ notification: Notification) {
        guard let nonce = notification.object as? String else { return }
        #if DEBUG
        // Local installer QA only. Release cannot suppress connection replies via defaults.
        if UserDefaults.standard.bool(forKey: "qaConnectionDropReplies") { return }
        #endif
        center.postNotificationName(Self.pong, object: nonce,
                                    userInfo: ["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                                               "path": Bundle.main.bundleURL.standardizedFileURL.path,
                                               "pid": Int(ProcessInfo.processInfo.processIdentifier)],
                                    deliverImmediately: true)
    }

    @objc private func receive(_ notification: Notification) {
        if notification.object as? String == expectedNonce,
           notification.userInfo?["version"] as? String == expectedVersion,
           notification.userInfo?["path"] as? String == expectedPath {
            if let pid = notification.userInfo?["pid"] as? Int {
                answeredPID = Int32(pid)
            }
            answered = true
        }
    }
}
#endif
