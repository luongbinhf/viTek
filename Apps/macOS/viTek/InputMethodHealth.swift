import AppKit
import Carbon

/// Keeps LaunchServices and macOS Text Input Sources (`HIToolbox`) bound cleanly to the active
/// `~/Library/Input Methods/viTek.app` bundle, automatically pruning stale dev/DMG copies and
/// re-enabling the input source after macOS wake or system input-source resets.
@MainActor
final class InputMethodHealth {
    static let shared = InputMethodHealth()

    nonisolated private static let bundleID = "io.github.luongbinhf.inputmethod.viTek"
    private var wakeObserver: NSObjectProtocol?
    private var screenWakeObserver: NSObjectProtocol?
    private var inFlightTask: Task<Void, Never>?

    func start() {
        guard Bundle.main.bundleURL.path.contains("/Input Methods/") else { return }
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    Self.shared.ensureHealthy(reselect: false)
                }
            }
        }
        if screenWakeObserver == nil {
            screenWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.screensDidWakeNotification,
                object: nil,
                queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    Self.shared.ensureHealthy(reselect: false)
                }
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            Self.shared.ensureHealthy(reselect: false)
        }
    }

    func ensureHealthy(reselect: Bool = false) {
        let activeURL = Bundle.main.bundleURL.standardizedFileURL
        guard activeURL.path.contains("/Input Methods/") else { return }
        // Coalesce concurrent wake / screensDidWake / manual refresh calls into one serialized run.
        guard inFlightTask == nil else { return }

        let activePath = activeURL.path
        inFlightTask = Task { @MainActor [weak self] in
            defer { self?.inFlightTask = nil }

            // 1. Prune only user-scoped stale dev/DMG copies (never system /Library copies) off MainActor
            let stalePaths: [String] = await Task.detached(priority: .utility) {
                let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: Self.bundleID)
                let stale = registered
                    .map(\.standardizedFileURL)
                    .filter { $0 != activeURL && !$0.path.hasPrefix("/Library/Input Methods/") }
                    .map(\.path)
                guard !stale.isEmpty else { return [] }
                let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
                for path in stale {
                    let status = Self.runLSRegister(lsregister, arguments: ["-u", path])
                    if status != 0 {
                        Diagnostics.log("health: lsregister -u failed status=\(status)")
                    }
                }
                let refreshStatus = Self.runLSRegister(lsregister, arguments: ["-f", "-R", "-trusted", activePath])
                if refreshStatus != 0 {
                    Diagnostics.log("health: lsregister refresh failed status=\(refreshStatus)")
                }
                return stale
            }.value
            if !stalePaths.isEmpty {
                Diagnostics.log("health: pruned \(stalePaths.count) stale registrations")
            }

            // 2. Register active bundle and check OSStatus explicitly
            let regStatus = TISRegisterInputSource(activeURL as CFURL)
            if regStatus != noErr {
                Diagnostics.log("health: TISRegisterInputSource status=\(regStatus)")
            }
            let filter = [kTISPropertyBundleID as String: Self.bundleID] as CFDictionary
            guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] else {
                return
            }
            // Prefer the source whose bundle path matches our active bundle URL when available.
            let selectCapable = sources.filter { src in
                guard let val = TISGetInputSourceProperty(src, kTISPropertyInputSourceIsSelectCapable) else { return false }
                return Unmanaged<CFBoolean>.fromOpaque(val).takeUnretainedValue() == kCFBooleanTrue
            }
            guard let source = selectCapable.first else { return }

            let enabledProp = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled)
            let isEnabled = enabledProp.map { Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue() == kCFBooleanTrue } ?? false
            // Only re-enable when explicitly requested (`reselect: true`); passive wake checks must
            // not override a user who deliberately disabled viTek in System Settings.
            if reselect {
                if !isEnabled {
                    let enableStatus = TISEnableInputSource(source)
                    if enableStatus != noErr {
                        Diagnostics.log("health: TISEnableInputSource status=\(enableStatus)")
                    }
                }
                let selectStatus = TISSelectInputSource(source)
                if selectStatus != noErr {
                    Diagnostics.log("health: TISSelectInputSource status=\(selectStatus)")
                }
            }
        }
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
}
