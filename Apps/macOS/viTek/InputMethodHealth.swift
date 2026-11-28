import AppKit
import Carbon

/// Keeps LaunchServices and macOS Text Input Sources (`HIToolbox`) bound cleanly to the active
/// `~/Library/Input Methods/viTek.app` bundle, automatically pruning stale dev/DMG copies and
/// re-enabling the input source after macOS wake or system input-source resets.
@MainActor
final class InputMethodHealth {
    static let shared = InputMethodHealth()

    private static let bundleID = "io.github.luongbinhf.inputmethod.viTek"
    private var wakeObserver: NSObjectProtocol?
    private var screenWakeObserver: NSObjectProtocol?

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

        // 1. Prune stale LaunchServices registrations off the main thread
        let registered = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: Self.bundleID)
        let stalePaths = registered
            .map(\.standardizedFileURL)
            .filter { $0 != activeURL }
            .map(\.path)
        let activePath = activeURL.path

        if !stalePaths.isEmpty {
            Task.detached(priority: .utility) {
                let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
                for path in stalePaths {
                    let proc = Process()
                    proc.executableURL = URL(fileURLWithPath: lsregister)
                    proc.arguments = ["-u", path]
                    try? proc.run()
                    proc.waitUntilExit()
                }
                let refresh = Process()
                refresh.executableURL = URL(fileURLWithPath: lsregister)
                refresh.arguments = ["-f", "-R", "-trusted", activePath]
                try? refresh.run()
                refresh.waitUntilExit()
            }
        }

        // 2. Ensure macOS HIToolbox still registers & enables this bundle
        _ = TISRegisterInputSource(activeURL as CFURL)
        let filter = [kTISPropertyBundleID as String: Self.bundleID] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = sources.first(where: { src in
                  guard let val = TISGetInputSourceProperty(src, kTISPropertyInputSourceIsSelectCapable) else { return false }
                  return Unmanaged<CFBoolean>.fromOpaque(val).takeUnretainedValue() == kCFBooleanTrue
              }) else { return }

        let enabledProp = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled)
        let isEnabled = enabledProp.map { Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue() == kCFBooleanTrue } ?? false
        if !isEnabled {
            _ = TISEnableInputSource(source)
        }
        if reselect {
            _ = TISSelectInputSource(source)
        }
    }
}
