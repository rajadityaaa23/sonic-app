import AppKit
import SwiftUI

// MARK: - Lock Screen Studio

/// Full-page Lock Screen editor: live clock/backdrop preview, album cover backdrop controls, 10-clock picker grid, and display toggles.
struct LockScreenStudioView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: 20) {
            lockScreenPreview(now: now)
            backdropCard
            clockPickerCard(now: now)
            behaviorAndDisplaysCard
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lockScreenPreview(now: Date) -> some View {
        let shape = RoundedRectangle(cornerRadius: StudioLayout.largeCardCorner, style: .continuous)
        return ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.12, blue: 0.28),
                    Color(red: 0.28, green: 0.12, blue: 0.20),
                    Color(red: 0.08, green: 0.09, blue: 0.16)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .opacity(settings.albumBackdrop ? max(0.25, settings.backdropOpacity) : 0.22)

            RadialGradient(
                colors: [StudioPalette.coral.opacity(settings.albumBackdrop ? 0.28 * settings.backdropOpacity : 0.06), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 340
            )

            if settings.albumBackdrop {
                Rectangle()
                    .fill(.ultraThinMaterial.opacity(min(0.85, settings.backdropBlur / 55.0)))
            }

            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                    Text("LOCK SCREEN PREVIEW")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.65))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(Color.black.opacity(0.28), in: Capsule())

                LockClockView(style: settings.clockStyle, date: now, compact: false)
                    .scaleEffect(0.66)
                    .frame(height: 92)

                Text("“Who taught the rain to keep time?”")
                    .font(Font(settings.font.font(size: 15.5) as CTFont))
                    .foregroundStyle(Color(nsColor: settings.color(.text)))
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
            }
            .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 214)
        .clipShape(shape)
        .overlay(shape.strokeBorder(StudioPalette.hairlineStrong, lineWidth: 1))
    }

    private var backdropCard: some View {
        let backdropControlsActive = settings.albumBackdrop || settings.ambientFullscreen
        return VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Album Cover Backdrop", subtitle: "Full-bleed artwork tinted behind your lock-screen lyrics & clock")
            SettingSwitch(
                title: "Enable Album Cover Backdrop",
                detail: "Shows a water-animated cover behind your lock screen whenever music plays.",
                isOn: $settings.albumBackdrop
            )
            SettingSwitch(
                title: "Ambient Fullscreen mode",
                detail: "Keep the full-bleed water album cover backdrop & particles active when unlocked too.",
                isOn: $settings.ambientFullscreen
            )
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)

            HStack(spacing: 20) {
                studioSlider(
                    title: "Cover visibility",
                    valueLabel: "\(Int((settings.backdropOpacity * 100).rounded()))%",
                    value: $settings.backdropOpacity,
                    range: AppSettings.backdropOpacityRange
                )
                studioSlider(
                    title: "Cover blur",
                    valueLabel: "\(Int(settings.backdropBlur.rounded())) px",
                    value: $settings.backdropBlur,
                    range: AppSettings.backdropBlurRange
                )
            }
            .opacity(backdropControlsActive ? 1 : 0.42)
            .disabled(!backdropControlsActive)
        }
        .padding(18)
        .studioCard()
    }

    private func clockPickerCard(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader(
                "Lock-Screen Clock",
                subtitle: "Choose from \(LockClockStyle.allCases.count) crafted digital clock faces",
                count: LockClockStyle.allCases.count
            )

            let cols = [GridItem(.adaptive(minimum: 168, maximum: 260), spacing: 12)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 12) {
                ForEach(LockClockStyle.allCases, id: \.self) { clock in
                    let selected = settings.clockStyle == clock
                    Button { settings.clockStyle = clock } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color.black.opacity(0.45))
                                LockClockView(style: clock, date: now, compact: true)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(selected ? StudioPalette.hairlineAccent : StudioPalette.hairline, lineWidth: 1)
                            )

                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(clock.rawValue)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(StudioPalette.textPrimary)
                                        .lineLimit(1)
                                    Text(clock.subtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(StudioPalette.textTertiary)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(minHeight: 26, alignment: .topLeading)
                                }
                                Spacer(minLength: 4)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(StudioPalette.amber)
                                }
                            }
                        }
                        .padding(10)
                        .background(selected ? StudioPalette.elevated : Color.white.opacity(0.03),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? StudioPalette.hairlineAccent : StudioPalette.hairline, lineWidth: selected ? 1.5 : 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .padding(18)
        .studioCard()
    }

    private var behaviorAndDisplaysCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Display & Behavior", subtitle: "Where and when Sonic renders lyrics")
            SettingSwitch(
                title: "Show lyrics when unlocked too",
                detail: "Turn off to keep lyrics strictly on the lock screen.",
                isOn: $settings.showWhenUnlocked
            )
            SettingSwitch(
                title: "Stop the screen sleeping",
                detail: "Only active while a song is playing.",
                isOn: $settings.keepScreenAwake
            )
            SettingSwitch(
                title: "Supersonic speed lines",
                detail: "Airflow streaks appear automatically during fast lyrics.",
                isOn: $settings.supersonicEffect
            )

            Rectangle().fill(StudioPalette.hairline).frame(height: 1)

            Text("ACTIVE DISPLAYS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(StudioPalette.textTertiary)

            ForEach(displays, id: \.id) { display in
                SettingSwitch(
                    title: display.name,
                    isOn: Binding(
                        get: { !settings.disabledDisplays.contains(display.id) },
                        set: { shown in
                            if shown == settings.disabledDisplays.contains(display.id) {
                                settings.toggleDisplay(display.id)
                            }
                        }
                    )
                )
            }
        }
        .padding(18)
        .studioCard()
    }

    private var displays: [(id: UInt32, name: String)] {
        NSScreen.screens.compactMap { screen in
            OverlayController.displayID(of: screen).map { ($0, screen.localizedName) }
        }
    }

    private func studioSlider(title: String, valueLabel: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer()
                Text(valueLabel)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(StudioPalette.amber)
            }
            Slider(value: value, in: range) { Text(title) }
                .adjustsWithScroll(value, in: range)
                .labelsHidden()
                .tint(StudioPalette.coral)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Typography Studio

/// Full-page Typography & Colors editor: live type strip, font cards, scale slider, and artwork-synced colour palette.
struct TypographyStudioView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            typePreviewStrip
            fontGridCard
            scaleCard
            colorsCard
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var typePreviewStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StudioBadge(text: settings.font.rawValue, tint: StudioPalette.coral.opacity(0.16),
                            foreground: StudioPalette.amber, border: StudioPalette.hairlineAccent)
                StudioBadge(text: "\(Int((settings.textScale * 100).rounded()))% scale")
                if settings.autoSyncColors {
                    StudioBadge(text: "Album-synced colors", tint: StudioPalette.indigo.opacity(0.2),
                                foreground: .white.opacity(0.85), border: StudioPalette.indigo.opacity(0.4))
                }
                Spacer()
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Who taught")
                    .foregroundStyle(Color(nsColor: settings.color(.secondary)))
                Text("the rain")
                    .foregroundStyle(Color(nsColor: settings.color(.highlight)))
                Text("to keep time?")
                    .foregroundStyle(Color(nsColor: settings.color(.text)))
            }
            .font(Font(settings.font.font(size: min(40, max(20, 28 * settings.textScale))) as CTFont))
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        .padding(20)
        .studioCard(cornerRadius: StudioLayout.largeCardCorner, stroke: StudioPalette.hairlineStrong)
    }

    private var fontGridCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Typeface", subtitle: "Applied to kinetic type & motion scene effects")
            let cols = [GridItem(.adaptive(minimum: 122, maximum: 200), spacing: 10)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                ForEach(LyricFont.allCases, id: \.self) { font in
                    let selected = settings.font == font
                    Button { settings.font = font } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Aa")
                                    .font(Font(font.font(size: 22) as CTFont))
                                    .foregroundStyle(selected ? StudioPalette.amber : StudioPalette.textPrimary)
                                Text(font.rawValue)
                                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(StudioPalette.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(StudioPalette.amber)
                            }
                        }
                        .padding(12)
                        .background(selected ? StudioPalette.elevated : Color.white.opacity(0.03),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(selected ? StudioPalette.hairlineAccent : StudioPalette.hairline, lineWidth: selected ? 1.5 : 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if settings.style.isPhoneScreen {
                PanelNote(text: "Phone-screen effects keep their native system typeface regardless of selection.")
            }
        }
        .padding(18)
        .studioCard()
    }

    private var scaleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader("Size & Scale", subtitle: "Uniformly scales every effect around its calibrated footprint")
            HStack(spacing: 12) {
                Image(systemName: "textformat")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioPalette.textTertiary)
                Slider(value: $settings.textScale, in: AppSettings.textScaleRange) { Text("Size of the style") }
                    .adjustsWithScroll($settings.textScale, in: AppSettings.textScaleRange)
                    .labelsHidden()
                    .tint(StudioPalette.coral)
                Image(systemName: "textformat")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
            }
            HStack {
                Text("\(Int((settings.textScale * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(StudioPalette.amber)
                Spacer()
                Button("Reset to 100%") { settings.textScale = 1.0 }
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                    .disabled(settings.textScale == 1.0)
            }
        }
        .padding(18)
        .studioCard()
    }

    private var colorsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Colour Palette", subtitle: "Sync automatically with album art or hand-pick each slot")
            SettingSwitch(
                title: "Colours from the album cover",
                detail: "Updates automatically whenever a new track starts.",
                isOn: $settings.autoSyncColors
            )
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)

            HStack(spacing: 12) {
                ForEach(ColorSlot.allCases, id: \.self) { slot in
                    Button { LyricColorPanel.shared.pick(slot) } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(nsColor: settings.color(slot)))
                                .background(Circle().fill(.black))
                                .frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(slot.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(StudioPalette.textPrimary)
                                Text("Click to pick")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(StudioPalette.textTertiary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(11)
                        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .opacity(settings.autoSyncColors ? 0.52 : 1.0)
                }
            }

            HStack {
                Button("Reset colors") { settings.resetColors() }
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                Spacer()
            }
            if settings.style.isPhoneScreen {
                PanelNote(text: "Phone-screen effects supply their own colours and ignore custom palettes.")
            }
        }
        .padding(18)
        .studioCard()
    }
}

// MARK: - Connections Studio

/// Full-page Connections route: side-by-side Spotify & Apple Music setup cards plus global lyric timing.
struct ConnectionsStudioView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Player.allCases, id: \.self) { player in
                    VStack(alignment: .leading, spacing: 0) {
                        PlayerPanel(
                            player: player,
                            link: model.playerLink,
                            monitor: model.monitor,
                            engine: model.engine,
                            settings: settings,
                            compact: true
                        )
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .studioCard()
                }
            }

            timingCard

            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(StudioPalette.amber.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(StudioPalette.amber)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("YouTube & Chrome Setup Guide")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("Full no-extension walkthrough, troubleshooting rules, and a live 5-step verification check.")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                Spacer(minLength: 8)
                Button("Open Guide & Verify") { model.navigate(to: .youtubeGuide) }
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                    .fixedSize()
            }
            .padding(16)
            .studioCard()
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var timingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioSectionHeader("Timing & Sync", subtitle: "Fine-tune lyric timing globally or for the current track")
            StandingTimingControl(settings: settings)
            if model.engine.lyrics != nil {
                Rectangle().fill(StudioPalette.hairline).frame(height: 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Current track nudge")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    LyricTimingControl(engine: model.engine)
                }
            }
        }
        .padding(18)
        .studioCard()
    }
}

// MARK: - Settings Studio

/// Full-page Settings route: General, Keyboard Shortcuts, Sparkle Updates, and About Sonic.
struct SettingsStudioView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var loginItem: LoginItem
    let updater: AppUpdater?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            generalCard
            shortcutsCard
            updatesCard
            aboutCard
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { loginItem.refresh() }
    }

    private var generalCard: some View {
        let switchedOn = loginItem.isOn || loginItem.needsApproval
        return VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("General", subtitle: "Startup and release highlights")
            SettingSwitch(
                title: "Open at login",
                detail: "Launch Sonic automatically when you sign in to this Mac.",
                isOn: Binding(get: { switchedOn }, set: { loginItem.set($0) })
            )
            .disabled(!LoginItem.isInstalled && !switchedOn)

            if !LoginItem.isInstalled && !switchedOn {
                HStack(alignment: .center, spacing: 10) {
                    PanelNote(text: "Move Sonic into your Applications folder and open it from there to use this.")
                    Spacer(minLength: 6)
                    Button("Move to Applications") { loginItem.installToApplicationsAndRelaunch() }
                        .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                        .fixedSize()
                }
            }
            if loginItem.needsApproval {
                PanelNote(text: "Allow Sonic in System Settings › General › Login Items to finish.")
            }
            if let problem = loginItem.problem {
                PanelNote(text: problem)
            }

            Rectangle().fill(StudioPalette.hairline).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Release Notes")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("Review what changed in Sonic \(AppUpdater.currentVersion).")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                Spacer()
                Button("What's New") { model.whatsNewOpen = true }
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))
            }
        }
        .padding(18)
        .studioCard()
    }

    private var shortcutsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader("Global Shortcuts", subtitle: "Control Sonic from anywhere on macOS")
            ShortcutSettings(shortcuts: GlobalShortcuts.shared)
        }
        .padding(18)
        .studioCard()
    }

    private var updatesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader("Updates", subtitle: "Powered by Sparkle")
            if let updater {
                UpdateSettings(updater: updater)
            } else {
                Text("Updates are unavailable in offscreen preview mode.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
        }
        .padding(18)
        .studioCard()
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                StudioBrandMark(size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sonic Studio")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("Version \(AppUpdater.currentVersion) · Crafted by \(SonicLinks.author)")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                Spacer()
            }

            Text("Time-synced lyrics, word by word, on your Mac's desktop and lock screen. Free and open source under the MIT licence. Inspired by Needle. Lyrics from NetEase Cloud Music and LRCLIB.")
                .font(.system(size: 12.5))
                .foregroundStyle(StudioPalette.textSecondary)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button { SonicLinks.open(SonicLinks.portfolio) } label: {
                    Label("github.com/rajadityaaa23", systemImage: "arrow.up.right")
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))

                Button { SonicLinks.open(SonicLinks.source) } label: {
                    Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))

                Button { SonicLinks.open(SonicLinks.changes) } label: {
                    Label("Changelog", systemImage: "list.bullet.rectangle")
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))
            }
        }
        .padding(18)
        .studioCard()
    }
}
