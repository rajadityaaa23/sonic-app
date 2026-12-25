import AppKit
import Combine
import ServiceManagement

/// Whether Sonic opens when you log in, kept in the system's own list of login items.
final class LoginItem: ObservableObject {
    /// Only a copy in an Applications folder can be a login item; one opened from the disk image or Downloads would
    /// leave the login item pointing at a copy that later disappears.
    static func isInstalledPath(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let normalizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        let normalizedHome = URL(fileURLWithPath: home).standardizedFileURL.path
        let roots = ["/Applications/", normalizedHome + "/Applications/"]
        return roots.contains { normalizedPath.hasPrefix($0) && normalizedPath.count > $0.count }
    }

    static var isInstalled: Bool { isInstalledPath(Bundle.main.bundlePath) }

    /// Whether `event`, the open-app event of this launch, says macOS opened Sonic as a login item. Pass it while
    /// launching: later the current event is something else. macOS sends the flag as the event's property value;
    /// the SDK header describes it as its own parameter, so either form counts.
    static func launchedAtLogin(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem) != nil
    }

    @Published private(set) var isOn = false
    /// macOS has the item but waits for the user to allow it in System Settings.
    @Published private(set) var needsApproval = false
    @Published private(set) var problem: String?
    private var activation: AnyCancellable?

    init() {
        refresh()
        // Login Items can be changed in System Settings meanwhile; look again whenever Sonic comes to the front.
        activation = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch {
            log("login item: could not turn \(on ? "on" : "off"): \(error.localizedDescription)")
            problem = "macOS did not accept the change: \(error.localizedDescription)"
        }
        refresh()
    }

    /// Copies the running app bundle into `/Applications` (falling back to `~/Applications` if `/Applications`
    /// is not writable), launches the installed copy, and quits this instance.
    func installToApplicationsAndRelaunch() {
        let fm = FileManager.default
        let sourceURL = Bundle.main.bundleURL
        let appName = sourceURL.lastPathComponent
        guard appName.hasSuffix(".app") else {
            problem = "Cannot install from \(sourceURL.path)."
            return
        }

        let targetDir: URL
        if fm.isWritableFile(atPath: "/Applications") {
            targetDir = URL(fileURLWithPath: "/Applications", isDirectory: true)
        } else {
            targetDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
            do {
                try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            } catch {
                problem = "Could not create ~/Applications: \(error.localizedDescription)"
                return
            }
        }

        let destURL = targetDir.appendingPathComponent(appName, isDirectory: true)
        let stagingURL = targetDir.appendingPathComponent(".\(appName).installing-\(UUID().uuidString)", isDirectory: true)

        do {
            try fm.copyItem(at: sourceURL, to: stagingURL)
            if fm.fileExists(atPath: destURL.path) {
                _ = try fm.replaceItemAt(destURL, withItemAt: stagingURL)
            } else {
                try fm.moveItem(at: stagingURL, to: destURL)
            }
            problem = nil
        } catch {
            try? fm.removeItem(at: stagingURL)
            log("login item: could not install to \(destURL.path): \(error.localizedDescription)")
            problem = "Could not move Sonic to Applications: \(error.localizedDescription)"
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "n=0; while kill -0 \"$1\" 2>/dev/null; do n=$((n+1)); [ \"$n\" -ge 100 ] && exit 0; sleep 0.1; done; open \"$2\"",
            "_",
            String(ProcessInfo.processInfo.processIdentifier),
            destURL.path
        ]
        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            log("login item: could not relaunch from \(destURL.path): \(error.localizedDescription)")
            problem = "Moved to \(destURL.path), but could not relaunch: \(error.localizedDescription)"
        }
    }
}
