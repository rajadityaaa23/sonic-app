import AppKit
import Combine
import Foundation
import IOKit.ps

// MARK: - Feature Metadata

enum ExtraFeatureGroup: String, CaseIterable, Identifiable {
    case display = "Display & Visuals"
    case lyrics = "Lyrics & Sync"
    case smart = "Smart Behavior & Listening"

    var id: String { rawValue }
}

enum ExtraFeatureID: String, CaseIterable, Identifiable {
    // Display & Visuals
    case menuBarLyrics = "extraMenuBarLyrics"
    case trackBadge = "extraTrackBadge"
    case progressBar = "extraProgressBar"
    case trackToast = "extraTrackToast"
    case adaptiveContrast = "extraAdaptiveContrast"
    // Lyrics & Sync
    case nextLinePreview = "extraNextLinePreview"
    case interludeDots = "extraInterludeDots"
    case quickCopyExport = "extraQuickCopyExport"
    case perTrackSync = "extraPerTrackSync"
    // Smart Behavior & Listening
    case sleepTimer = "extraSleepTimer"
    case hideInFullscreen = "extraHideInFullscreen"
    case batterySaver = "extraBatterySaver"

    var id: String { rawValue }
}

struct ExtraFeatureDescriptor: Identifiable {
    let id: ExtraFeatureID
    let title: String
    let detail: String
    let group: ExtraFeatureGroup
    let symbol: String
    let defaultValue: Bool

    static let all: [ExtraFeatureDescriptor] = [
        // Display & Visuals
        ExtraFeatureDescriptor(
            id: .menuBarLyrics,
            title: "Menu Bar Lyric Ticker",
            detail: "Show the current synced lyric line right inside the macOS menu bar.",
            group: .display,
            symbol: "menubar.rectangle",
            defaultValue: false
        ),
        ExtraFeatureDescriptor(
            id: .trackBadge,
            title: "Track Badge & Art Pill",
            detail: "Display a compact glass pill with mini album art, song title, and artist.",
            group: .display,
            symbol: "music.note",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .progressBar,
            title: "Progress Bar & Timecode",
            detail: "Show a slim playback progress bar with elapsed and remaining time.",
            group: .display,
            symbol: "chart.bar.fill",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .trackToast,
            title: "Track-Change Toast",
            detail: "Flash a brief glassy banner for 3.5s whenever a new song starts.",
            group: .display,
            symbol: "bell.badge",
            defaultValue: false
        ),
        ExtraFeatureDescriptor(
            id: .adaptiveContrast,
            title: "Adaptive Contrast Scrim",
            detail: "Deepen lyric shadow and backing scrim automatically on bright covers.",
            group: .display,
            symbol: "circle.lefthalf.filled",
            defaultValue: true
        ),
        // Lyrics & Sync
        ExtraFeatureDescriptor(
            id: .nextLinePreview,
            title: "Next-Line Preview",
            detail: "Softly show the upcoming lyric line below the active line.",
            group: .lyrics,
            symbol: "text.line.last.and.arrowtriangle.forward",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .interludeDots,
            title: "Instrumental Interlude Dots",
            detail: "Subtle breathing dots during long vocal gaps, intros, or outros.",
            group: .lyrics,
            symbol: "ellipsis",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .quickCopyExport,
            title: "Quick Copy & .lrc Export",
            detail: "Enable one-click Copy Current Line, Copy All Lyrics, and Export .lrc.",
            group: .lyrics,
            symbol: "doc.on.doc",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .perTrackSync,
            title: "Per-Track Sync Memory",
            detail: "Remember your fine-tuned lyric timing offset separately for each song.",
            group: .lyrics,
            symbol: "timer",
            defaultValue: true
        ),
        // Smart Behavior & Listening
        ExtraFeatureDescriptor(
            id: .sleepTimer,
            title: "Sleep Timer",
            detail: "Pause Spotify or Apple Music after 15–60 min or at end of track.",
            group: .smart,
            symbol: "moon.zzz",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .hideInFullscreen,
            title: "Auto-Hide in Fullscreen",
            detail: "Hide the unlocked overlay while watching movies or presenting fullscreen.",
            group: .smart,
            symbol: "arrow.down.right.and.arrow.up.left",
            defaultValue: true
        ),
        ExtraFeatureDescriptor(
            id: .batterySaver,
            title: "Battery-Saver Mode",
            detail: "Reduce animation cadence on Low Power Mode or under 20% battery.",
            group: .smart,
            symbol: "battery.25",
            defaultValue: true
        ),
    ]

    static func descriptor(for id: ExtraFeatureID) -> ExtraFeatureDescriptor {
        all.first { $0.id == id }!
    }
}

// MARK: - LRC Formatting & Clipboard Export

enum LyricExporter {
    static func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let totalHundredths = Int((clamped * 100).rounded())
        let hundredths = totalHundredths % 100
        let totalSeconds = totalHundredths / 100
        let secs = totalSeconds % 60
        let mins = totalSeconds / 60
        return String(format: "%02d:%02d.%02d", mins, secs, hundredths)
    }

    static func formatClock(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }

    static func formatLRC(lyrics: TimedLyrics, track: Track?) -> String {
        var out: [String] = []
        if let track {
            if !track.title.isEmpty { out.append("[ti:\(track.title)]") }
            if !track.artist.isEmpty { out.append("[ar:\(track.artist)]") }
            out.append("[by:Sonic]")
        }
        for line in lyrics.lines where !line.isEmpty {
            let text = line.map(\.text).joined(separator: " ")
            out.append("[\(formatTime(line[0].start))]\(text)")
        }
        return out.joined(separator: "\n")
    }

    static func plainText(lyrics: TimedLyrics) -> String {
        lyrics.lines.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }

    @discardableResult
    static func copyToClipboard(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    static func exportLRCWithPanel(lyrics: TimedLyrics, track: Track?) {
        let content = formatLRC(lyrics: lyrics, track: track)
        guard !content.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "Export Synced Lyrics (.lrc)"
        panel.canCreateDirectories = true
        let rawName = [track?.artist, track?.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " - ")
        let safeName = (rawName.isEmpty ? "lyrics" : rawName)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "\(safeName).lrc"
        if panel.runModal() == .OK, let url = panel.url {
            try? content.write(to: url, atomically: true, encoding: .utf8)
            log("exported lyrics to \(url.lastPathComponent)")
        }
    }
}

// MARK: - Sleep Timer

enum SleepTimerOption: Equatable {
    case minutes(Int)
    case endOfTrack

    var label: String {
        switch self {
        case .minutes(let mins): return "\(mins) min"
        case .endOfTrack: return "End of track"
        }
    }
}

final class SleepTimer: ObservableObject {
    @Published private(set) var endDate: Date?
    @Published private(set) var waitingForEndOfTrack = false
    @Published private(set) var remainingText: String?

    private var timer: Timer?
    private var trackObserver: AnyCancellable?
    private var armedTrack: Track?
    private let pauseAction: () -> Void

    init(monitor: NowPlayingMonitor, pauseAction: @escaping () -> Void) {
        self.pauseAction = pauseAction
        trackObserver = monitor.$track.removeDuplicates().sink { [weak self] newTrack in
            guard let self, self.waitingForEndOfTrack else { return }
            if let armed = self.armedTrack, armed != newTrack {
                self.fire()
            }
        }
        self.armedTrack = monitor.track
    }

    var isActive: Bool { endDate != nil || waitingForEndOfTrack }

    func start(_ option: SleepTimerOption, currentTrack: Track?) {
        cancel()
        switch option {
        case .minutes(let mins):
            let target = Date().addingTimeInterval(TimeInterval(mins * 60))
            endDate = target
            updateRemaining()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.tick()
            }
            log("sleep timer → \(mins)m")
        case .endOfTrack:
            armedTrack = currentTrack
            waitingForEndOfTrack = true
            remainingText = "End of track"
            log("sleep timer → end of track")
        }
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        waitingForEndOfTrack = false
        armedTrack = nil
        remainingText = nil
    }

    private func tick() {
        guard let endDate else { return cancel() }
        if Date() >= endDate {
            fire()
        } else {
            updateRemaining()
        }
    }

    private func updateRemaining() {
        guard let endDate else { return }
        let secs = max(0, endDate.timeIntervalSinceNow)
        remainingText = LyricExporter.formatClock(secs)
    }

    private func fire() {
        cancel()
        log("sleep timer fired → pausing player")
        pauseAction()
    }

    static func pauseActivePlayer(named player: String?) {
        let chromePause = """
            if application "Google Chrome" is running then
                tell application "Google Chrome"
                    repeat with w in windows
                        repeat with t in tabs of w
                            set u to URL of t
                            if u contains "music.youtube.com" or u contains "youtube.com/watch" then
                                try
                                    execute t javascript "document.querySelectorAll('video').forEach(v => v.pause())"
                                end try
                            end if
                        end repeat
                    end repeat
                end tell
            end if
            """
        let script: String
        if player == Player.youtube.displayName || player == Player.youtube.rawValue {
            script = chromePause
        } else if player == Player.spotify.displayName {
            script = "if application \"Spotify\" is running then tell application \"Spotify\" to pause"
        } else if player == Player.music.displayName {
            script = "if application \"Music\" is running then tell application \"Music\" to pause"
        } else {
            script = """
            if application "Spotify" is running then tell application "Spotify" to pause
            if application "Music" is running then tell application "Music" to pause
            \(chromePause)
            """
        }
        DispatchQueue.global(qos: .utility).async {
            let appleScript = NSAppleScript(source: script)
            appleScript?.executeAndReturnError(nil)
        }
    }
}

// MARK: - Power & Fullscreen Monitor

final class PowerAndScreenMonitor: ObservableObject {
    @Published private(set) var lowPowerActive = false
    @Published private(set) var isOnLowBattery = false
    @Published private(set) var fullscreenAppActive = false

    private var timer: Timer?
    private var powerObserver: NSObjectProtocol?

    var shouldSaveBattery: Bool { lowPowerActive || isOnLowBattery }

    init() {
        refreshPower()
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshPower()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshPower()
            self?.refreshFullscreen()
        }
    }

    deinit {
        timer?.invalidate()
        if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
    }

    private func refreshPower() {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        if lowPowerActive != lowPower { lowPowerActive = lowPower }

        let lowBat = Self.checkLowBattery()
        if isOnLowBattery != lowBat { isOnLowBattery = lowBat }
    }

    private func refreshFullscreen() {
        let active = Self.isFrontmostWindowFullscreen()
        if fullscreenAppActive != active { fullscreenAppActive = active }
    }

    private static func checkLowBattery() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return false
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  let state = desc[kIOPSPowerSourceStateKey as String] as? String,
                  state == kIOPSBatteryPowerValue as String,
                  let capacity = desc[kIOPSCurrentCapacityKey as String] as? Int,
                  let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                  maxCap > 0 else { continue }
            let pct = Double(capacity) / Double(maxCap)
            if pct <= 0.20 { return true }
        }
        return false
    }

    /// Lightweight check: true when a non-Sonic, non-Finder window covers the main display bounds.
    private static func isFrontmostWindowFullscreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier,
              front.bundleIdentifier != "com.apple.finder" else { return false }
        let frontPID = front.processIdentifier
        guard let mainScreen = NSScreen.main else { return false }
        let screenFrame = mainScreen.frame
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in infoList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == frontPID,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = boundsDict["Width"], let h = boundsDict["Height"] else { continue }
            if w >= screenFrame.width - 2 && h >= screenFrame.height - 2 {
                return true
            }
        }
        return false
    }
}
