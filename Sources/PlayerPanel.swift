import SwiftUI

/// The player's own app icon, or a music note when the player is not installed.
struct PlayerIcon: View {
    // Looked up once: an app icon does not change while Sonic runs.
    private static let icons: [Player: NSImage] = Dictionary(uniqueKeysWithValues: Player.allCases.compactMap { player in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID).map { (player, NSWorkspace.shared.icon(forFile: $0.path)) }
    })

    let player: Player
    let size: CGFloat

    var body: some View {
        if player.isBrowser {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.0, green: 0.27, blue: 0.24), Color(red: 0.85, green: 0.14, blue: 0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "play.fill")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        } else if let icon = Self.icons[player] {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            Image(systemName: "music.note")
                .font(.system(size: size * 0.58, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)
                .frame(width: size, height: size)
        }
    }
}

/// Green when lyrics can follow the player, amber when a step is waiting, coral-red when macOS blocks it.
struct StatusDot: View {
    static let size: CGFloat = 9

    let health: PlayerHealth

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: Self.size, height: Self.size)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
            .shadow(color: color.opacity(0.35), radius: 3)
    }

    private var color: Color {
        switch health {
        case .idle, .paused, .playing: return StudioPalette.liveGreen
        case .notAsked, .unverified: return StudioPalette.amber
        case .denied: return StudioPalette.coral
        case .checking, .notInstalled, .closed: return Color(white: 0.52)
        }
    }
}

private let stepBadgeSize: CGFloat = 21

/// One numbered line of the walkthrough, with its Liquid Glass step badge, fix button, and extra controls.
struct PlayerStepRow<Extra: View>: View {
    let step: PlayerStep
    var fixLabel: String?
    var fixDisabled = false
    var onFix: () -> Void = {}
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            badge
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(step.state == .later ? StudioPalette.textTertiary : StudioPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = step.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let fixLabel {
                    Button(fixLabel, action: onFix)
                        .buttonStyle(StudioGlassButtonStyle(compact: true, tint: StudioPalette.amber.opacity(0.20)))
                        .disabled(fixDisabled)
                        .padding(.top, 3)
                }
                extra()
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var badge: some View {
        let number = Text("\(step.number)").font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        Group {
            switch step.state {
            case .done:
                Circle()
                    .fill(StudioPalette.liveGreen.opacity(0.20))
                    .overlay(Circle().strokeBorder(StudioPalette.liveGreen.opacity(0.55), lineWidth: 1))
                    .overlay(
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(StudioPalette.liveGreen)
                    )
            case .next:
                Circle()
                    .fill(StudioPalette.coral.opacity(0.18))
                    .overlay(Circle().strokeBorder(StudioPalette.hairlineAccent, lineWidth: 1.25))
                    .overlay(number.foregroundStyle(StudioPalette.amber))
            case .later:
                Circle()
                    .fill(Color.white.opacity(0.05))
                    .overlay(Circle().strokeBorder(StudioPalette.hairline, lineWidth: 1))
                    .overlay(number.foregroundStyle(StudioPalette.textTertiary))
            case .blocked:
                Circle()
                    .fill(StudioPalette.amber.opacity(0.22))
                    .overlay(Circle().strokeBorder(StudioPalette.amber.opacity(0.60), lineWidth: 1))
                    .overlay(
                        Image(systemName: "exclamationmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(StudioPalette.amber)
                    )
            }
        }
        .frame(width: stepBadgeSize, height: stepBadgeSize)
        .accessibilityHidden(true)
    }
}

/// Player connection status and step-by-step setup walkthrough.
/// - `compact`: onboarding mode stops after step 3 (`play a song`) and omits recovery/timing controls.
/// - `showsTiming`: when `false` (used by M4 `Players & Sync`), hides inline timing controls while keeping
///   `"Ask for permission again"` (`tccutil` reset) and `PlayerSteps.lyrics` (step 4) visible.
struct PlayerPanel: View {
    let player: Player
    @ObservedObject var link: PlayerLink
    @ObservedObject var monitor: NowPlayingMonitor
    @ObservedObject var engine: LyricEngine
    @ObservedObject var settings: AppSettings
    var compact = false
    /// Off in the player card, whose icon row above already shows it.
    var showsIcon = true
    var showsTiming = true

    var body: some View {
        let health = link.health(of: player, source: monitor.player, isPlaying: monitor.isPlaying)
        VStack(alignment: .leading, spacing: 14) {
            header(health)
            if health == .notInstalled {
                Text("\(player.displayName) isn't installed on this Mac. Once it is installed and open, the remaining steps show up here.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                steps(health)
            }
            if !compact {
                askAgain(health)
                if showsTiming {
                    PanelRule()
                    StandingTimingControl(settings: settings)
                }
            }
        }
    }

    private func header(_ health: PlayerHealth) -> some View {
        HStack(spacing: 10) {
            if showsIcon {
                PlayerIcon(player: player, size: 30)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(player.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                HStack(spacing: 6) {
                    StatusDot(health: health)
                    Text(health.label)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func steps(_ health: PlayerHealth) -> some View {
        let isSource = monitor.player == player.rawValue && monitor.track != nil
        let connection = PlayerSteps.connection(
            player: player,
            health: health,
            trackTitle: isSource ? monitor.track?.title : nil,
            otherIsSource: monitor.track != nil && !isSource
        )
        return VStack(alignment: .leading, spacing: 11) {
            ForEach(connection, id: \.number) { step in
                PlayerStepRow(
                    step: step,
                    fixLabel: step.fix.map(fixLabel),
                    fixDisabled: link.asking != nil && step.fix != .openSettings,
                    onFix: { step.fix.map(run) }
                ) { EmptyView() }
            }
            if !compact {
                PlayerStepRow(
                    step: isSource
                        ? PlayerSteps.lyrics(tier: engine.lyrics?.tier, isFetching: engine.isFetching)
                        : PlayerSteps.lyricsLater
                ) {
                    if showsTiming, isSource, engine.lyrics != nil {
                        LyricTimingControl(engine: engine, settings: settings)
                    }
                }
            }
        }
    }

    private func fixLabel(_ fix: PlayerFix) -> String {
        link.asking == player && (fix == .allow || fix == .checkNow) ? "Waiting for your answer…" : fix.label(for: player)
    }

    private func run(_ fix: PlayerFix) {
        switch fix {
        case .open: link.open(player)
        case .allow, .checkNow: link.ask(player)
        case .openSettings: link.openAutomationSettings()
        }
    }

    private func askAgain(_ health: PlayerHealth) -> some View {
        Button(link.asking == player ? "Waiting for your answer…" : "Ask for permission again") {
            link.resetAndAsk(player)
        }
        .buttonStyle(StudioGlassButtonStyle(compact: true))
        .disabled(link.asking != nil || health == .notInstalled || health == .checking)
        .help("Wipes Sonic's saved answers for both players, then has macOS ask about \(player.displayName) from scratch.")
    }
}

/// Earlier / later nudge for the song that is playing. Helper copy reflects `settings.extraPerTrackSync`.
struct LyricTimingControl: View {
    @ObservedObject var engine: LyricEngine
    @ObservedObject var settings: AppSettings = .shared

    var body: some View {
        let delay = engine.lyricDelay
        let step = LyricEngine.lyricDelayStep
        VStack(alignment: .leading, spacing: 8) {
            StudioGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    nudge("gobackward", "Lyrics \(Int(step)) second sooner", by: -step)
                        .disabled(delay <= -LyricEngine.lyricDelayLimit)

                    Text(PlayerSteps.delayReadout(delay))
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Int(delay) == 0 ? StudioPalette.textPrimary : StudioPalette.amber)
                        .contentTransition(.numericText())
                        .frame(minWidth: 52)
                        .frame(height: 28)
                        .padding(.horizontal, 8)
                        .studioGlassSurface(
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous),
                            tone: .clear,
                            fallbackFill: StudioPalette.elevated
                        )
                        .accessibilityLabel(
                            delay == 0
                                ? "Lyrics at their normal timing"
                                : "Lyrics \(Int(abs(delay))) seconds \(delay > 0 ? "later" : "sooner")"
                        )

                    nudge("goforward", "Lyrics \(Int(step)) second later", by: step)
                        .disabled(delay >= LyricEngine.lyricDelayLimit)

                    if Int(delay) != 0 {
                        Button("Reset") { engine.resetLyricDelay() }
                            .buttonStyle(StudioGlassButtonStyle(compact: true))
                    }
                }
            }
            .animation(StudioMotion.snappy, value: delay)

            Text(
                settings.extraPerTrackSync
                    ? "Saved per song while Per-Track Sync Memory is on."
                    : "Resets when the next song starts."
            )
            .font(.system(size: 12))
            .foregroundStyle(StudioPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private func nudge(_ symbol: String, _ label: String, by seconds: Double) -> some View {
        Button { engine.shiftLyrics(by: seconds) } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 20, height: 18)
        }
        .buttonStyle(StudioGlassButtonStyle(compact: true))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The saved offset that applies to every song, for a player or speakers that always run early or late.
struct StandingTimingControl: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        // The setting counts "earlier" as positive; the slider reads left = earlier, right = later.
        let later = Binding(get: { -settings.syncOffset }, set: { settings.syncOffset = -$0 })
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Timing for all songs")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer()
                Text(PlayerSteps.offsetReadout(later.wrappedValue))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(abs(later.wrappedValue) < 0.005 ? StudioPalette.textSecondary : StudioPalette.amber)
            }
            HStack(spacing: 10) {
                edgeLabel("Earlier")
                Slider(value: later, in: AppSettings.syncOffsetRange) { Text("Timing for all songs") }
                    .labelsHidden()
                    .tint(StudioPalette.coral)
                    .adjustsWithScroll(later, in: AppSettings.syncOffsetRange)
                edgeLabel("Later")
            }
            HStack {
                Text("Saved, and applied to every song.")
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
                Spacer(minLength: 6)
                Button("Reset") { settings.syncOffset = 0 }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .disabled(settings.syncOffset == 0)
            }
        }
    }

    private func edgeLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(StudioPalette.textTertiary)
    }
}
