import AppKit
import Combine
import SwiftUI

/// Result of probing Chrome's "Allow JavaScript from Apple Events" toggle.
enum YouTubeChromeJSState: Equatable {
    case unknown
    case noWindows
    case enabled
    case disabled
    case error
}

/// Raw snapshot collected by `PlayerProbe.inspectChromeForYouTube()`.
/// Kept pure so `YouTubeSetupVerifier.evaluate` can be unit-tested without Chrome open.
struct YouTubeProbeSnapshot: Equatable {
    var installed: Bool
    var running: Bool
    var automation: PlayerAccess
    var windowCount: Int = 0
    var chromeJS: YouTubeChromeJSState = .unknown
    var tabURL: String? = nil
    var hasYouTubeTab: Bool = false
    var isShorts: Bool = false
    var isAdPlaying: Bool = false
    var trackTitle: String? = nil
    var trackArtist: String? = nil
    var duration: Double = 0
    var position: Double = 0
    var isPlaying: Bool = false
    var rawError: String? = nil
    var checkedAt: Date? = nil
}

/// One row of the in-app YouTube / Chrome verification checklist.
struct YouTubeCheckItem: Identifiable, Equatable {
    enum State: Equatable {
        case pass, warn, fail, pending
    }

    enum Action: Equatable {
        case openChrome, askAutomation, openAutomationSettings, openYouTubeMusic, recheck
    }

    let id: String
    let number: Int
    let title: String
    let state: State
    let summary: String
    var hint: String? = nil
    var action: Action? = nil
}

/// Evaluated verification report shown inside the YouTube Setup & Verify section.
struct YouTubeSetupReport: Equatable {
    enum Overall: Equatable {
        case idle, working, ready, actionNeeded, blocked

        var badge: String {
            switch self {
            case .idle: return "Not verified yet"
            case .working: return "Working live"
            case .ready: return "Connected — ready"
            case .actionNeeded: return "Action needed"
            case .blocked: return "Blocked"
            }
        }

        var headline: String {
            switch self {
            case .idle: return "Run a quick check to verify YouTube & Chrome"
            case .working: return "YouTube is connected and syncing live"
            case .ready: return "Chrome is configured — press play on a song"
            case .actionNeeded: return "One or more setup steps need attention"
            case .blocked: return "macOS or Chrome is blocking Sonic"
            }
        }
    }

    let overall: Overall
    let checks: [YouTubeCheckItem]
    let snapshot: YouTubeProbeSnapshot?

    var passedCount: Int { checks.filter { $0.state == .pass }.count }
    var totalCount: Int { checks.count }
}

/// Pure rules that turn a `YouTubeProbeSnapshot` into an actionable report.
enum YouTubeSetupVerifier {
    static let idleReport = YouTubeSetupReport(
        overall: .idle,
        checks: [
            YouTubeCheckItem(id: "installed", number: 1, title: "Google Chrome installed", state: .pending,
                             summary: "Waiting to check Applications for Google Chrome."),
            YouTubeCheckItem(id: "running", number: 2, title: "Google Chrome running", state: .pending,
                             summary: "Chrome must be open so Sonic can query its tabs."),
            YouTubeCheckItem(id: "automation", number: 3, title: "macOS Automation permission", state: .pending,
                             summary: "Allows Sonic to communicate with Google Chrome via Apple Events."),
            YouTubeCheckItem(id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .pending,
                             summary: "One-time Chrome menu toggle required to read live timestamps."),
            YouTubeCheckItem(id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .pending,
                             summary: "Detects music.youtube.com or youtube.com/watch video state."),
        ],
        snapshot: nil
    )

    static func evaluate(_ s: YouTubeProbeSnapshot) -> YouTubeSetupReport {
        // 1. Chrome installed
        let installedItem: YouTubeCheckItem
        if s.installed {
            installedItem = YouTubeCheckItem(
                id: "installed", number: 1, title: "Google Chrome installed", state: .pass,
                summary: "Found com.google.Chrome on this Mac."
            )
        } else {
            installedItem = YouTubeCheckItem(
                id: "installed", number: 1, title: "Google Chrome installed", state: .fail,
                summary: "Google Chrome was not found on this Mac.",
                hint: "Install Google Chrome to use YouTube or YouTube Music without a browser extension."
            )
        }

        // 2. Chrome running
        let runningItem: YouTubeCheckItem
        if !s.installed {
            runningItem = YouTubeCheckItem(
                id: "running", number: 2, title: "Google Chrome running", state: .pending,
                summary: "Skipped until Google Chrome is installed."
            )
        } else if s.running {
            runningItem = YouTubeCheckItem(
                id: "running", number: 2, title: "Google Chrome running", state: .pass,
                summary: "Google Chrome is open and responding."
            )
        } else {
            runningItem = YouTubeCheckItem(
                id: "running", number: 2, title: "Google Chrome running", state: .warn,
                summary: "Google Chrome is currently closed.",
                hint: "Open Google Chrome, then run Verify again.",
                action: .openChrome
            )
        }

        // 3. Automation permission
        let automationItem: YouTubeCheckItem
        if !s.installed || !s.running {
            automationItem = YouTubeCheckItem(
                id: "automation", number: 3, title: "macOS Automation permission", state: .pending,
                summary: "Waiting for Google Chrome to be open."
            )
        } else {
            switch s.automation {
            case .allowed:
                automationItem = YouTubeCheckItem(
                    id: "automation", number: 3, title: "macOS Automation permission", state: .pass,
                    summary: "Sonic is allowed to send Apple Events to Google Chrome."
                )
            case .denied:
                automationItem = YouTubeCheckItem(
                    id: "automation", number: 3, title: "macOS Automation permission", state: .fail,
                    summary: "macOS denied Automation access (error -1743).",
                    hint: "Open System Settings › Privacy & Security › Automation and turn on Google Chrome under Sonic.",
                    action: .openAutomationSettings
                )
            case .notAsked:
                automationItem = YouTubeCheckItem(
                    id: "automation", number: 3, title: "macOS Automation permission", state: .warn,
                    summary: "macOS has not asked for permission yet (error -1744).",
                    hint: "Click Allow Permission below, then pick Allow in the macOS prompt.",
                    action: .askAutomation
                )
            case .unknown:
                automationItem = YouTubeCheckItem(
                    id: "automation", number: 3, title: "macOS Automation permission", state: .warn,
                    summary: "Permission status could not be confirmed yet.",
                    hint: "Try clicking Allow Permission or Verify Now.",
                    action: .askAutomation
                )
            }
        }

        // 4. Chrome "Allow JavaScript from Apple Events"
        let jsItem: YouTubeCheckItem
        if !s.installed || !s.running || s.automation != .allowed {
            jsItem = YouTubeCheckItem(
                id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .pending,
                summary: "Waiting for Chrome to be open and Automation allowed."
            )
        } else if s.windowCount == 0 {
            jsItem = YouTubeCheckItem(
                id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .warn,
                summary: "Chrome has no open windows to test JavaScript.",
                hint: "Open a YouTube Music or YouTube tab in Chrome, then click Verify Now.",
                action: .openYouTubeMusic
            )
        } else {
            switch s.chromeJS {
            case .enabled:
                jsItem = YouTubeCheckItem(
                    id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .pass,
                    summary: "JavaScript from Apple Events is enabled and responding."
                )
            case .disabled:
                jsItem = YouTubeCheckItem(
                    id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .fail,
                    summary: "Chrome rejected AppleScript JavaScript (error 12).",
                    hint: "In Chrome's menu bar, click View › Developer › Allow JavaScript from Apple Events, then click Verify Now.",
                    action: .recheck
                )
            case .noWindows:
                jsItem = YouTubeCheckItem(
                    id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .warn,
                    summary: "No open Chrome window to verify JavaScript.",
                    hint: "Open YouTube Music in Chrome and run Verify Now.",
                    action: .openYouTubeMusic
                )
            case .error:
                jsItem = YouTubeCheckItem(
                    id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .warn,
                    summary: s.rawError.map { "Chrome returned an error: \($0)" } ?? "Could not execute test script on the active tab.",
                    hint: "Make sure you are not on a chrome:// internal page, and confirm View › Developer › Allow JavaScript from Apple Events is checked.",
                    action: .recheck
                )
            case .unknown:
                jsItem = YouTubeCheckItem(
                    id: "chrome-js", number: 4, title: "Allow JavaScript from Apple Events", state: .pending,
                    summary: "Not tested yet.",
                    action: .recheck
                )
            }
        }

        // 5. YouTube tab & playback
        let tabItem: YouTubeCheckItem
        if !s.installed || !s.running || s.automation != .allowed || s.chromeJS != .enabled {
            tabItem = YouTubeCheckItem(
                id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .pending,
                summary: "Waiting for Chrome permissions and JavaScript check to pass."
            )
        } else if !s.hasYouTubeTab {
            tabItem = YouTubeCheckItem(
                id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .warn,
                summary: "No YouTube or YouTube Music tab found in Chrome.",
                hint: "Open music.youtube.com or a youtube.com/watch?v=… video, then click Verify Now.",
                action: .openYouTubeMusic
            )
        } else if s.isShorts {
            tabItem = YouTubeCheckItem(
                id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .warn,
                summary: "Current tab is a YouTube Shorts page (/shorts/).",
                hint: "Sonic intentionally skips Shorts. Open a regular video or YouTube Music track.",
                action: .openYouTubeMusic
            )
        } else if s.isAdPlaying {
            tabItem = YouTubeCheckItem(
                id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .warn,
                summary: "An ad is currently playing on the YouTube tab.",
                hint: "Wait for the ad to finish or skip it, then click Verify Now.",
                action: .recheck
            )
        } else if let title = s.trackTitle, s.duration > 0 {
            let artistSuffix = s.trackArtist.flatMap { $0.isEmpty ? nil : " — \($0)" } ?? ""
            let stateWord = s.isPlaying ? "Playing" : "Paused"
            tabItem = YouTubeCheckItem(
                id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .pass,
                summary: "\(stateWord): “\(title)”\(artistSuffix) (\(formatTime(s.position)) / \(formatTime(s.duration)))",
                hint: s.isPlaying ? "Sonic is reading live title, artist, and timestamps." : "Press play in Chrome to see live word-by-word lyrics."
            )
        } else {
            tabItem = YouTubeCheckItem(
                id: "tab", number: 5, title: "YouTube / YouTube Music playback", state: .warn,
                summary: "YouTube tab found, but no active <video> duration was reported yet.",
                hint: "Start playing a song or wait for the video to finish loading, then click Verify Now.",
                action: .recheck
            )
        }

        let checks = [installedItem, runningItem, automationItem, jsItem, tabItem]
        let overall: YouTubeSetupReport.Overall
        if checks.contains(where: { $0.state == .fail }) {
            overall = .blocked
        } else if checks.allSatisfy({ $0.state == .pass }) {
            overall = s.isPlaying ? .working : .ready
        } else {
            overall = .actionNeeded
        }

        return YouTubeSetupReport(overall: overall, checks: checks, snapshot: s)
    }

    static func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

/// Runs live YouTube / Chrome verification off the main thread.
final class YouTubeSetupChecker: ObservableObject {
    @Published private(set) var report: YouTubeSetupReport = YouTubeSetupVerifier.idleReport
    @Published private(set) var isChecking = false
    private let queue = DispatchQueue(label: "sonic.youtube.verify", qos: .userInitiated)

    func verifyNow() {
        guard !isChecking else { return }
        isChecking = true
        queue.async { [weak self] in
            let snapshot = PlayerProbe.inspectChromeForYouTube()
            let report = YouTubeSetupVerifier.evaluate(snapshot)
            DispatchQueue.main.async {
                guard let self else { return }
                self.report = report
                self.isChecking = false
            }
        }
    }

    /// Privacy-safe sample report used during offscreen gallery renders (`watchPlayers == false`)
    /// so headless screenshots never probe or capture live browser tabs.
    func showPreviewReport() {
        let sample = YouTubeProbeSnapshot(
            installed: true,
            running: true,
            automation: .allowed,
            windowCount: 1,
            chromeJS: .disabled,
            tabURL: "https://music.youtube.com/",
            hasYouTubeTab: true,
            rawError: "12: Google Chrome got an error: Executing JavaScript through AppleScript is turned off. To turn it on, from the menu bar, go to View > Developer > Allow JavaScript from Apple Events.",
            checkedAt: Date()
        )
        report = YouTubeSetupVerifier.evaluate(sample)
        isChecking = false
    }
}

/// Full-page YouTube & Chrome Setup Guide and live verification section inside Sonic Studio.
struct YouTubeGuideView: View {
    @ObservedObject var model: GalleryModel
    @StateObject private var checker = YouTubeSetupChecker()

    private static let youtubeMusicURL = URL(string: "https://music.youtube.com")!
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .medium
        f.dateStyle = .none
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            statusBanner
            verificationCard
            stepByStepGuideCard
            rulesAndTroubleshootingCard
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if !model.watchesPlayers {
                if checker.report.overall == .idle {
                    checker.showPreviewReport()
                }
            } else if checker.report.overall == .idle && !checker.isChecking {
                checker.verifyNow()
            }
        }
    }

    // MARK: Status Banner

    private var statusBanner: some View {
        let overall = checker.report.overall
        let statusTint = statusColor(overall)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(statusTint.opacity(0.16))
                        .frame(width: 46, height: 46)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(statusTint.opacity(0.35), lineWidth: 1)
                        )
                    Image(systemName: statusSymbol(overall))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(statusTint)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        StudioBadge(
                            text: overall.badge,
                            tint: statusTint.opacity(0.16),
                            foreground: statusTint,
                            border: statusTint.opacity(0.35)
                        )

                        if checker.report.snapshot != nil {
                            Text("\(checker.report.passedCount)/\(checker.report.totalCount) checks passed")
                                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(StudioPalette.textSecondary)
                        }
                    }

                    Text(overall.headline)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)

                    if let checkedAt = checker.report.snapshot?.checkedAt {
                        Text("Last checked at \(Self.timeFormatter.string(from: checkedAt)) · No browser extension required")
                            .font(.system(size: 12))
                            .foregroundStyle(StudioPalette.textTertiary)
                    } else {
                        Text("Works natively with Google Chrome via AppleScript — no extension to install.")
                            .font(.system(size: 12))
                            .foregroundStyle(StudioPalette.textTertiary)
                    }
                }

                Spacer(minLength: 10)

                Button { checker.verifyNow() } label: {
                    HStack(spacing: 6) {
                        if checker.isChecking {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(checker.isChecking ? "Checking…" : "Verify Now")
                    }
                }
                .buttonStyle(StudioPrimaryButtonStyle(compact: true))
                .disabled(checker.isChecking)
            }

            StudioGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button { model.playerLink.open(.youtube) } label: {
                        Label("Chrome", systemImage: "globe")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .fixedSize()

                    Button { NSWorkspace.shared.open(Self.youtubeMusicURL) } label: {
                        Label("YouTube Music", systemImage: "play.rectangle")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .fixedSize()

                    Button { model.playerLink.openAutomationSettings() } label: {
                        Label("Automation", systemImage: "lock.shield")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .fixedSize()

                    Button {
                        model.playerLink.resetAndAsk(.youtube)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { checker.verifyNow() }
                    } label: {
                        Label("Reset Permission", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .disabled(model.playerLink.asking != nil)
                    .fixedSize()

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(18)
        .studioGlassCard(cornerRadius: StudioLayout.largeCardCorner, tone: .elevated)
    }

    // MARK: Live Verification Checklist

    private var verificationCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader(
                "Live Verification",
                subtitle: "Tests Chrome, macOS Automation, JavaScript from Apple Events, and active playback",
                count: checker.report.totalCount
            )

            StudioGlassContainer(spacing: 10) {
                VStack(spacing: 10) {
                    ForEach(checker.report.checks) { item in
                        checkRow(item)
                    }
                }
            }

            if let snapshot = checker.report.snapshot {
                PanelRule()
                diagnosticReadout(snapshot)
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private func checkRow(_ item: YouTubeCheckItem) -> some View {
        let tint = checkColor(item.state)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.18))
                    .frame(width: 24, height: 24)
                    .overlay(Circle().strokeBorder(tint.opacity(0.45), lineWidth: 1))
                checkIcon(item)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(item.number). \(item.title)")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Text(item.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let hint = item.hint {
                    Text(hint)
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioPalette.amber.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            if let action = item.action {
                Button(actionLabel(action)) { run(action) }
                    .buttonStyle(StudioGlassButtonStyle(compact: true, tint: StudioPalette.amber.opacity(0.20)))
                    .fixedSize()
            }
        }
        .padding(12)
        .studioGlassSurface(
            in: shape,
            tone: .tinted(item.state == .fail ? StudioPalette.coral.opacity(0.12) : StudioPalette.glassTintControl),
            fallbackFill: Color(red: 0.095, green: 0.102, blue: 0.148),
            stroke: item.state == .fail ? StudioPalette.coral.opacity(0.40) : StudioPalette.hairline
        )
    }

    private func diagnosticReadout(_ s: YouTubeProbeSnapshot) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Text("DIAGNOSTIC DETAILS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(StudioPalette.textTertiary)
            Text(diagnosticText(s))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(StudioPalette.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.black.opacity(0.32), in: shape)
                .overlay(shape.strokeBorder(StudioPalette.hairline, lineWidth: 1))
        }
    }

    private func diagnosticText(_ s: YouTubeProbeSnapshot) -> String {
        var lines: [String] = []
        lines.append("bundleID:   \(Player.youtube.bundleID) (installed=\(s.installed), running=\(s.running))")
        lines.append("automation: \(s.automation) | windows: \(s.windowCount) | chromeJS: \(s.chromeJS)")
        if let url = s.tabURL { lines.append("tabURL:     \(url)") }
        if s.isShorts { lines.append("filter:     skipped (/shorts/ is unsupported)") }
        if s.isAdPlaying { lines.append("filter:     skipped (ad is currently playing)") }
        if let title = s.trackTitle {
            lines.append("track:      \(title) — \(s.trackArtist ?? "") [\(YouTubeSetupVerifier.formatTime(s.position))/\(YouTubeSetupVerifier.formatTime(s.duration))] playing=\(s.isPlaying)")
        }
        if let err = s.rawError { lines.append("lastError:  \(err)") }
        return lines.joined(separator: "\n")
    }

    // MARK: Step-by-step Guide

    private var stepByStepGuideCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader(
                "Step-by-Step Setup Guide",
                subtitle: "One-time configuration — takes about 30 seconds"
            )

            VStack(alignment: .leading, spacing: 12) {
                guideStep(
                    number: 1,
                    title: "Open Google Chrome",
                    body: "Sonic reads YouTube and YouTube Music directly from Google Chrome using macOS AppleScript. No Chrome extension is needed."
                )
                guideStep(
                    number: 2,
                    title: "Turn on Allow JavaScript from Apple Events (one-time)",
                    body: "In Chrome's top macOS menu bar, open View › Developer › Allow JavaScript from Apple Events and make sure it has a checkmark. Chrome remembers this setting."
                )
                guideStep(
                    number: 3,
                    title: "Allow macOS Automation permission",
                    body: "When macOS asks whether Sonic can control Google Chrome, click Allow. If you previously clicked Don't Allow, open System Settings › Privacy & Security › Automation and toggle Google Chrome ON under Sonic."
                )
                guideStep(
                    number: 4,
                    title: "Open a song on YouTube or YouTube Music",
                    body: "Navigate to https://music.youtube.com or any regular https://www.youtube.com/watch?v=… music video. Leave Chrome running in the background."
                )
                guideStep(
                    number: 5,
                    title: "Click Verify Now above",
                    body: "All 5 checks turn green when Sonic can read live track title, artist, duration, and playback position. Start playback to see word-by-word synced lyrics."
                )
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private func guideStep(number: Int, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                .foregroundStyle(StudioPalette.amber)
                .frame(width: 24, height: 24)
                .background(StudioPalette.amber.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(StudioPalette.amber.opacity(0.38), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Text(body)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Rules & Troubleshooting

    private var rulesAndTroubleshootingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader(
                "Rules & Troubleshooting",
                subtitle: "How Sonic chooses players, filters tabs, and reports error codes"
            )

            VStack(alignment: .leading, spacing: 10) {
                ruleRow("Supported URLs", "music.youtube.com and youtube.com/watch?v=… tabs in Google Chrome.")
                ruleRow("Ignored automatically", "YouTube Shorts (/shorts/), home/search browse pages, and active video ads (.ad-showing / .ad-interrupting).")
                ruleRow("Player priority", "Sonic follows whichever player is currently playing. If multiple are playing at once, priority is Spotify → Apple Music → YouTube.")
                ruleRow("Error -1743", "macOS Automation permission is denied. Enable Google Chrome under Sonic in Privacy & Security › Automation.")
                ruleRow("Error -1744", "macOS has not asked for Automation consent yet. Click Reset Permission above (or Allow Permission on step 3).")
                ruleRow("Error 12", "Chrome's View › Developer › Allow JavaScript from Apple Events toggle is off. Enable it once and click Verify Now.")
                ruleRow("Privacy", "All tab inspection stays local via AppleScript. Sonic never reads cookies, history, passwords, or non-YouTube pages.")
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private func ruleRow(_ label: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(StudioPalette.textPrimary)
                .frame(width: 150, alignment: .leading)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(StudioPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: Helpers

    private func statusColor(_ overall: YouTubeSetupReport.Overall) -> Color {
        switch overall {
        case .working, .ready: return StudioPalette.liveGreen
        case .actionNeeded: return StudioPalette.amber
        case .blocked: return StudioPalette.coral
        case .idle: return StudioPalette.textTertiary
        }
    }

    private func statusSymbol(_ overall: YouTubeSetupReport.Overall) -> String {
        switch overall {
        case .working, .ready: return "checkmark.shield.fill"
        case .actionNeeded: return "exclamationmark.triangle.fill"
        case .blocked: return "xmark.shield.fill"
        case .idle: return "shield"
        }
    }

    private func checkColor(_ state: YouTubeCheckItem.State) -> Color {
        switch state {
        case .pass: return StudioPalette.liveGreen
        case .warn: return StudioPalette.amber
        case .fail: return StudioPalette.coral
        case .pending: return StudioPalette.textTertiary
        }
    }

    @ViewBuilder
    private func checkIcon(_ item: YouTubeCheckItem) -> some View {
        switch item.state {
        case .pass:
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(checkColor(item.state))
        case .warn:
            Image(systemName: "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(checkColor(item.state))
        case .fail:
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(checkColor(item.state))
        case .pending:
            Text("\(item.number)").font(.system(size: 10.5, weight: .semibold).monospacedDigit()).foregroundStyle(checkColor(item.state))
        }
    }

    private func actionLabel(_ action: YouTubeCheckItem.Action) -> String {
        switch action {
        case .openChrome: return "Open Chrome"
        case .askAutomation: return "Allow Permission"
        case .openAutomationSettings: return "Open Settings"
        case .openYouTubeMusic: return "Open YouTube Music"
        case .recheck: return "Verify Now"
        }
    }

    private func run(_ action: YouTubeCheckItem.Action) {
        switch action {
        case .openChrome:
            model.playerLink.open(.youtube)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { checker.verifyNow() }
        case .askAutomation:
            model.playerLink.ask(.youtube)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { checker.verifyNow() }
        case .openAutomationSettings:
            model.playerLink.openAutomationSettings()
        case .openYouTubeMusic:
            NSWorkspace.shared.open(Self.youtubeMusicURL)
        case .recheck:
            checker.verifyNow()
        }
    }
}
