import SwiftUI

/// Minimal (`280px` wide) Liquid Glass menu bar popover with only fast-access controls.
/// Uses `@Environment(\.flatGlass)` parity so `--render-gallery menubar` renders cleanly offscreen.
struct MenuBarPopoverView: View {
    static let width: CGFloat = 280

    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: LyricEngine
    @ObservedObject var monitor: NowPlayingMonitor
    @ObservedObject var artwork: ArtworkColorSync
    @ObservedObject var sleepTimer: SleepTimer
    let updater: AppUpdater?
    let isPlacementActive: Bool
    let onOpenRoute: (StudioRoute) -> Void
    let onTogglePlacement: () -> Void
    let onResetPlacement: () -> Void
    let onExportLRC: () -> Void
    let onCheckUpdates: () -> Void
    let onQuit: () -> Void

    @Environment(\.flatGlass) private var flat
    @State private var copiedFeedback = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            nowPlayingRow
            quickActionBar
            quickTogglesRow
            sizeAndSyncRow
            PanelRule()
            footerRow
        }
        .padding(12)
        .frame(width: Self.width, alignment: .leading)
        .studioGlassSurface(
            in: shape,
            tone: .elevated,
            fallbackFill: StudioPalette.rail,
            stroke: flat ? StudioPalette.hairlineStrong : nil
        )
        .environment(\.colorScheme, .dark)
    }

    // MARK: Header + Primary Toggle

    private var nowPlayingRow: some View {
        let thumb = artwork.rawBackdrop ?? artwork.blurredBackdrop
        return HStack(spacing: 10) {
            Group {
                if let thumb {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(StudioPalette.subtleBrandTint)
                        Image(systemName: monitor.track != nil ? "music.note" : "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(StudioPalette.amber)
                    }
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(StudioPalette.hairlineStrong, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 1) {
                if let track = monitor.track {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if monitor.isPlaying {
                            Circle()
                                .fill(StudioPalette.liveGreen)
                                .frame(width: 5, height: 5)
                        }
                        Text(track.artist)
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.textSecondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("Sonic")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(settings.showWhenUnlocked ? "Ready to play" : "Lock screen only")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle("", isOn: $settings.showWhenUnlocked)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(StudioPalette.coral)
                .labelsHidden()
                .help(settings.showWhenUnlocked ? "Showing on desktop & lock screen" : "Lock screen only")
                .accessibilityLabel("Show lyrics when unlocked")
        }
    }

    // MARK: Compact Quick Action Bar

    private var quickActionBar: some View {
        let favourites = LyricStyle.allCases.filter(settings.favouriteStyles.contains)
        return StudioGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                // Single-click effect switcher menu
                Menu {
                    if !favourites.isEmpty {
                        Section("Favourites") {
                            ForEach(favourites, id: \.self) { style in
                                Button { settings.style = style } label: {
                                    if settings.style == style {
                                        Label(style.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(style.rawValue)
                                    }
                                }
                            }
                        }
                    }
                    Section("All Effects") {
                        ForEach(LyricStyle.allCases, id: \.self) { style in
                            Button { settings.style = style } label: {
                                if settings.style == style {
                                    Label(style.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(style.rawValue)
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Browse Effects…") { onOpenRoute(.effects) }
                } label: {
                    HStack(spacing: 4) {
                        Text(settings.style.rawValue)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .studioGlassSurface(
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous),
                    tone: .tinted(StudioPalette.glassTintControl),
                    interactive: true,
                    fallbackFill: StudioPalette.card,
                    stroke: StudioPalette.hairline
                )
                .help("Switch effect")

                // Drag / Done moving
                Button(action: onTogglePlacement) {
                    Image(systemName: isPlacementActive ? "checkmark" : "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .buttonStyle(
                    StudioGlassProminentButtonStyle(
                        compact: true,
                        tint: isPlacementActive ? StudioPalette.liveGreen : StudioPalette.coral
                    )
                )
                .help(isPlacementActive ? "Done moving" : "Drag lyrics position")
                .accessibilityLabel(isPlacementActive ? "Done moving" : "Drag lyrics position")

                if settings.lyricOffset != .zero {
                    Button(action: onResetPlacement) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .help("Reset position")
                    .accessibilityLabel("Reset position")
                }

                // Compact Copy / Export menu (only when enabled & lyrics loaded)
                if settings.extraQuickCopyExport, let lyrics = engine.lyrics {
                    Menu {
                        Button("Copy Current Line") {
                            let pos = engine.position(at: Date())
                            if let line = lyrics.activeLine(at: pos) {
                                LyricExporter.copyToClipboard(line.words.map(\.text).joined(separator: " "))
                                flashCopied()
                            }
                        }
                        Button("Copy All Lyrics") {
                            LyricExporter.copyToClipboard(LyricExporter.plainText(lyrics: lyrics))
                            flashCopied()
                        }
                        Divider()
                        Button("Export .lrc…", action: onExportLRC)
                    } label: {
                        Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(copiedFeedback ? StudioPalette.liveGreen : StudioPalette.textPrimary)
                            .frame(width: 28, height: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 30, height: 28)
                    .studioGlassSurface(
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous),
                        tone: .tinted(StudioPalette.glassTintControl),
                        interactive: true,
                        fallbackFill: StudioPalette.card,
                        stroke: StudioPalette.hairline
                    )
                    .help("Copy or export lyrics")
                    .accessibilityLabel("Copy or export lyrics")
                }

                // Compact Sleep Timer menu (only when enabled)
                if settings.extraSleepTimer {
                    Menu {
                        ForEach([15, 30, 45, 60], id: \.self) { mins in
                            Button("\(mins) minutes") {
                                sleepTimer.start(.minutes(mins), currentTrack: monitor.track)
                            }
                        }
                        Button("End of track") {
                            sleepTimer.start(.endOfTrack, currentTrack: monitor.track)
                        }
                        if sleepTimer.isActive {
                            Divider()
                            Button("Cancel Timer") { sleepTimer.cancel() }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "moon.zzz")
                                .font(.system(size: 11, weight: .semibold))
                            if let remaining = sleepTimer.remainingText {
                                Text(remaining)
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            }
                        }
                        .foregroundStyle(sleepTimer.isActive ? StudioPalette.amber : StudioPalette.textPrimary)
                        .padding(.horizontal, sleepTimer.isActive ? 8 : 6)
                        .frame(minWidth: 30, minHeight: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .frame(minWidth: 32, minHeight: 28)
                    .studioGlassSurface(
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous),
                        tone: sleepTimer.isActive ? .accent : .tinted(StudioPalette.glassTintControl),
                        interactive: true,
                        fallbackFill: StudioPalette.card,
                        stroke: sleepTimer.isActive ? StudioPalette.hairlineAccent : StudioPalette.hairline
                    )
                    .help(sleepTimer.remainingText.map { "Sleep timer: \($0)" } ?? "Sleep timer")
                    .accessibilityLabel("Sleep timer")
                }
            }
        }
    }

    // MARK: Quick Toggles Strip

    private var quickTogglesRow: some View {
        StudioGlassContainer(spacing: 6) {
            HStack(spacing: 6) {
                quickTogglePill(
                    title: "Backdrop",
                    icon: "photo.fill",
                    isOn: settings.albumBackdrop
                ) {
                    settings.albumBackdrop.toggle()
                }

                quickTogglePill(
                    title: "Ambient",
                    icon: "macwindow.on.rectangle",
                    isOn: settings.showWhenUnlocked && settings.ambientFullscreen,
                    disabled: !settings.showWhenUnlocked,
                    help: settings.showWhenUnlocked ? "Fullscreen backdrop while unlocked" : "Turn on Show Lyrics first"
                ) {
                    settings.ambientFullscreen.toggle()
                }

                quickTogglePill(
                    title: "Particles",
                    icon: "sparkles",
                    isOn: settings.supersonicEffect
                ) {
                    settings.supersonicEffect.toggle()
                }
            }
        }
    }

    private func quickTogglePill(
        title: String,
        icon: String,
        isOn: Bool,
        disabled: Bool = false,
        help: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: isOn ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? StudioPalette.amber : StudioPalette.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .studioGlassSurface(
                in: RoundedRectangle(cornerRadius: 8, style: .continuous),
                tone: isOn ? .accent : .tinted(StudioPalette.glassTintControl),
                interactive: !disabled,
                fallbackFill: isOn ? Color(red: 0.21, green: 0.14, blue: 0.10) : StudioPalette.card,
                stroke: isOn ? StudioPalette.hairlineAccent : StudioPalette.hairline
            )
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help ?? title)
    }

    // MARK: Compact Size & Sync Controls

    private var sizeAndSyncRow: some View {
        HStack(spacing: 8) {
            // Text scale stepper
            HStack(spacing: 4) {
                Image(systemName: "textformat.size")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textTertiary)
                Button {
                    settings.textScale = max(0.6, (settings.textScale - 0.05).roundedTo2())
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(StudioPalette.textSecondary)

                Button {
                    settings.textScale = 1.0
                } label: {
                    Text("\(Int((settings.textScale * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(abs(settings.textScale - 1.0) < 0.01 ? StudioPalette.textPrimary : StudioPalette.amber)
                        .frame(minWidth: 34)
                }
                .buttonStyle(.plain)
                .help("Reset size to 100%")

                Button {
                    settings.textScale = min(1.6, (settings.textScale + 0.05).roundedTo2())
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(StudioPalette.textSecondary)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(StudioPalette.hairline)
                .frame(width: 1, height: 14)

            // Sync offset nudge
            HStack(spacing: 4) {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textTertiary)
                Button {
                    settings.syncOffset = max(-3.0, (settings.syncOffset - 0.1).roundedTo1())
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(StudioPalette.textSecondary)

                Button {
                    settings.syncOffset = 0.0
                } label: {
                    Text(String(format: "%+.1fs", settings.syncOffset))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(abs(settings.syncOffset) < 0.05 ? StudioPalette.textPrimary : StudioPalette.amber)
                        .frame(minWidth: 36)
                }
                .buttonStyle(.plain)
                .help("Reset lyric timing to 0.0s")

                Button {
                    settings.syncOffset = min(3.0, (settings.syncOffset + 0.1).roundedTo1())
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(StudioPalette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .studioGlassSurface(
            in: RoundedRectangle(cornerRadius: 8, style: .continuous),
            tone: .tinted(StudioPalette.glassTintControl),
            fallbackFill: StudioPalette.card,
            stroke: StudioPalette.hairline
        )
    }

    private func flashCopied() {
        copiedFeedback = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            copiedFeedback = false
        }
    }

    // MARK: Footer

    private var footerRow: some View {
        HStack(spacing: 8) {
            Button { onOpenRoute(.effects) } label: {
                Text("Open Sonic")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            if let updater {
                PopoverUpdaterButton(updater: updater, onCheckUpdates: onCheckUpdates)
            }

            Button(action: onQuit) {
                Text("Quit")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
    }
}

private struct PopoverUpdaterButton: View {
    @ObservedObject var updater: AppUpdater
    let onCheckUpdates: () -> Void

    var body: some View {
        if let pending = updater.pending {
            Button(pendingLabel(pending), action: onCheckUpdates)
                .buttonStyle(StudioGlassProminentButtonStyle(compact: true, tint: StudioPalette.amber))
                .fixedSize()
                .help(updater.actionTitle)
        } else {
            Button(action: onCheckUpdates) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textTertiary)
            }
            .buttonStyle(.plain)
            .disabled(!updater.canAct)
            .help(updater.actionTitle)
            .accessibilityLabel(updater.actionTitle)
        }
    }

    private func pendingLabel(_ pending: AppUpdater.Pending) -> String {
        switch pending {
        case .ready: return "Restart"
        case .available(let version): return "Update \(version)"
        }
    }
}

private extension Double {
    func roundedTo1() -> Double { (self * 10).rounded() / 10 }
    func roundedTo2() -> Double { (self * 100).rounded() / 100 }
}
