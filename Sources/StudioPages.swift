import AppKit
import SwiftUI

// MARK: - Color Panel Helper

/// Points the shared system colour panel at one of the three lyric colours.
final class LyricColorPanel: NSObject {
    static let shared = LyricColorPanel()

    private let settings = AppSettings.shared
    private var slot: ColorSlot?

    func pick(_ slot: ColorSlot) {
        self.slot = slot
        let panel = NSColorPanel.shared
        panel.showsAlpha = true
        panel.color = settings.storedColor(slot)
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.title = "Sonic — \(slot.title)"
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        guard let slot else { return }
        if settings.autoSyncColors { settings.autoSyncColors = false }
        settings.setColor(sender.color, for: slot)
    }
}

// MARK: - Appearance Studio (Consolidated Typography, Scale, Colors, Flow & Placement)

struct AppearanceStudioView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            typePreviewStrip
            fontGridCard
            scaleCard
            colorsCard
            motionAndPlacementCard
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var typePreviewStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StudioBadge(
                    text: settings.font.rawValue,
                    tint: StudioPalette.coral.opacity(0.18),
                    foreground: StudioPalette.amber,
                    border: StudioPalette.hairlineAccent
                )
                StudioBadge(text: "\(Int((settings.textScale * 100).rounded()))% scale")
                if settings.autoSyncColors {
                    StudioBadge(
                        text: "Album-synced colors",
                        tint: StudioPalette.indigo.opacity(0.22),
                        foreground: .white.opacity(0.88),
                        border: StudioPalette.indigo.opacity(0.45)
                    )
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
        .studioGlassCard(cornerRadius: StudioLayout.largeCardCorner, tone: .elevated, stroke: StudioPalette.hairlineStrong)
    }

    private var fontGridCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Typeface", subtitle: "Applied to kinetic type & motion scene effects")
            let cols = [GridItem(.adaptive(minimum: 152, maximum: 230), spacing: 10)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                ForEach(LyricFont.allCases, id: \.self) { font in
                    let selected = settings.font == font
                    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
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
                        .studioGlassSurface(
                            in: shape,
                            tone: selected ? .elevated : .tinted(StudioPalette.glassTintControl),
                            interactive: true,
                            fallbackFill: selected ? StudioPalette.elevated : Color.white.opacity(0.03),
                            stroke: selected ? StudioPalette.hairlineAccent : StudioPalette.hairline,
                            lineWidth: selected ? 1.5 : 1
                        )
                        .contentShape(shape)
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
        .studioGlassCard()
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
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                    .disabled(settings.textScale == 1.0)
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private var colorsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Colour Palette", subtitle: "Sync automatically with album art or hand-pick each slot")
            SettingSwitch(
                title: "Colours from the album cover",
                detail: "Updates automatically whenever a new track starts.",
                isOn: $settings.autoSyncColors
            )
            PanelRule()

            StudioGlassContainer(spacing: 12) {
                HStack(spacing: 12) {
                    ForEach(ColorSlot.allCases, id: \.self) { slot in
                        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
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
                            .studioGlassSurface(
                                in: shape,
                                tone: .tinted(StudioPalette.glassTintControl),
                                interactive: true,
                                fallbackFill: StudioPalette.elevated,
                                stroke: StudioPalette.hairline
                            )
                            .contentShape(shape)
                        }
                        .buttonStyle(.plain)
                        .opacity(settings.autoSyncColors ? 0.52 : 1.0)
                    }
                }
            }

            HStack {
                Button("Reset colors") { settings.resetColors() }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                Spacer()
            }
            if settings.style.isPhoneScreen {
                PanelNote(text: "Phone-screen effects supply their own colours and ignore custom palettes.")
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private var motionAndPlacementCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Motion & Placement", subtitle: "Control lyrics depth flow and where lyrics sit on screen")

            // Lyrics Flow direction
            VStack(alignment: .leading, spacing: 8) {
                Text("Lyrics Flow")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)

                StudioGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(LyricFlowDirection.allCases) { direction in
                            let selected = settings.lyricFlowDirection == direction
                            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                            Button { settings.lyricFlowDirection = direction } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: direction.symbol)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(selected ? StudioPalette.amber : StudioPalette.textTertiary)
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(direction.rawValue)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(StudioPalette.textPrimary)
                                        Text(direction.subtitle)
                                            .font(.system(size: 11))
                                            .foregroundStyle(StudioPalette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(StudioPalette.amber)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .studioGlassSurface(
                                    in: shape,
                                    tone: selected ? .elevated : .tinted(StudioPalette.glassTintControl),
                                    interactive: true,
                                    fallbackFill: selected ? StudioPalette.elevated : StudioPalette.card,
                                    stroke: selected ? StudioPalette.hairlineAccent : StudioPalette.hairline,
                                    lineWidth: selected ? 1.5 : 1
                                )
                                .contentShape(shape)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }

            PanelRule()

            // Position on Screen (Drag Position / Done Moving + Reset Position)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text("Position on Screen")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(settings.lyricOffset == .zero
                         ? "Centered in the default lyric band. Drag to reposition across all displays."
                         : "Custom screen position saved. Reset anytime to return to center.")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)

                StudioGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            model.togglePlacement()
                        } label: {
                            Label(
                                model.placementActive ? "Done Moving" : "Drag Position",
                                systemImage: model.placementActive ? "checkmark" : "arrow.up.and.down.and.arrow.left.and.right"
                            )
                        }
                        .buttonStyle(
                            StudioGlassProminentButtonStyle(
                                compact: true,
                                tint: model.placementActive ? StudioPalette.liveGreen : StudioPalette.coral
                            )
                        )
                        .fixedSize()

                        Button("Reset Position") {
                            model.resetPlacement()
                        }
                        .buttonStyle(StudioGlassButtonStyle(compact: true))
                        .disabled(settings.lyricOffset == .zero)
                        .fixedSize()
                    }
                }
            }
        }
        .padding(18)
        .studioGlassCard()
    }
}

// MARK: - Lock Screen Studio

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
                        .foregroundStyle(.white.opacity(0.68))
                    Text("LOCK SCREEN PREVIEW")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.68))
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
        .overlay(shape.strokeBorder(StudioPalette.specularRim, lineWidth: 1))
    }

    private var backdropCard: some View {
        let backdropControlsActive = settings.albumBackdrop || (settings.showWhenUnlocked && settings.ambientFullscreen)
        return VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Album Cover Backdrop", subtitle: "Full-bleed artwork tinted behind your lock-screen lyrics & clock")
            SettingSwitch(
                title: "Enable Album Cover Backdrop",
                detail: "Shows a water-animated cover behind your lock screen whenever music plays.",
                isOn: $settings.albumBackdrop
            )
            SettingSwitch(
                title: "Ambient Fullscreen",
                detail: settings.showWhenUnlocked
                    ? "Keep the full-bleed water album cover backdrop & particles active when unlocked too."
                    : "Requires \"Show lyrics when unlocked too\" to be turned on.",
                isOn: $settings.ambientFullscreen
            )
            .opacity(settings.showWhenUnlocked ? 1 : 0.45)
            .disabled(!settings.showWhenUnlocked)
            PanelRule()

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
        .studioGlassCard()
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
                    let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                        .studioGlassSurface(
                            in: cardShape,
                            tone: selected ? .elevated : .tinted(StudioPalette.glassTintControl),
                            interactive: true,
                            fallbackFill: selected ? StudioPalette.elevated : Color.white.opacity(0.03),
                            stroke: selected ? StudioPalette.hairlineAccent : StudioPalette.hairline,
                            lineWidth: selected ? 1.5 : 1
                        )
                        .contentShape(cardShape)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private var behaviorAndDisplaysCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSectionHeader("Display, Particles & Screens", subtitle: "Where and how Sonic renders overlays and airflow lines")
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
                detail: "Airflow streaks scale automatically with lyric speed — from calm drift to full burst.",
                isOn: $settings.supersonicEffect
            )
            studioSlider(
                title: "Particle amount",
                valueLabel: "\(Int((settings.particleAmount * 100).rounded()))%",
                value: $settings.particleAmount,
                range: AppSettings.particleAmountRange
            )
            .opacity(settings.supersonicEffect ? 1 : 0.42)
            .disabled(!settings.supersonicEffect)

            PanelRule()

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
        .studioGlassCard()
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

// MARK: - Players & Sync Studio (Consolidated Connections, Timing & YouTube Setup)

struct PlayersSyncStudioView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings
    @Environment(\.flatGlass) private var flat
    @Namespace private var playersNamespace

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            sectionPicker
                .padding(.horizontal, 24)
                .padding(.top, 18)

            if model.playersSection == .connections {
                connectionsContent
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
            } else {
                YouTubeGuideView(model: model)
                    .padding(.top, -16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sectionPicker: some View {
        StudioGlassContainer(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(PlayersSection.allCases) { section in
                    let selected = model.playersSection == section
                    Button {
                        withAnimation(settings.reduceMotion ? nil : StudioMotion.snappy) {
                            model.playersSection = section
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: section == .connections ? "waveform" : "checkmark.shield")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(selected ? StudioPalette.amber : StudioPalette.textTertiary)
                            Text(section.rawValue)
                                .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .modifier(
                            StudioSelectableGlassModifier(
                                selected: selected,
                                shape: Capsule(),
                                tint: StudioPalette.coral.opacity(0.28),
                                fallbackFill: StudioPalette.elevated,
                                fallbackTint: StudioPalette.subtleBrandTint,
                                stroke: StudioPalette.hairlineAccent,
                                glassID: "playersSection",
                                namespace: playersNamespace
                            )
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .studioGlassSurface(
                in: Capsule(),
                tone: .clear,
                fallbackFill: StudioPalette.rail
            )
        }
    }

    private var connectionsContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            StudioGlassContainer(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Player.allCases, id: \.self) { player in
                        PlayerPanel(
                            player: player,
                            link: model.playerLink,
                            monitor: model.monitor,
                            engine: model.engine,
                            settings: settings,
                            compact: false,
                            showsTiming: false
                        )
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .studioGlassCard()
                    }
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
                    Text("Run the 5-step live verification check or follow the no-extension Chrome walkthrough.")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                Spacer(minLength: 8)
                Button("Open Guide & Verify") {
                    withAnimation(settings.reduceMotion ? nil : StudioMotion.snappy) {
                        model.playersSection = .youtube
                    }
                }
                .buttonStyle(StudioGlassButtonStyle(compact: true))
                .fixedSize()
            }
            .padding(16)
            .studioGlassCard()
        }
    }

    private var timingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioSectionHeader("Timing & Sync", subtitle: "Fine-tune lyric timing globally or for the current track")
            StandingTimingControl(settings: settings)
            if model.engine.lyrics != nil {
                PanelRule()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Current track nudge")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    LyricTimingControl(engine: model.engine, settings: settings)
                }
            }
        }
        .padding(18)
        .studioGlassCard()
    }
}

// MARK: - Settings Studio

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
                        .buttonStyle(StudioGlassButtonStyle(compact: true))
                        .fixedSize()
                }
            }
            if loginItem.needsApproval {
                PanelNote(text: "Allow Sonic in System Settings › General › Login Items to finish.")
            }
            if let problem = loginItem.problem {
                PanelNote(text: problem)
            }

            PanelRule()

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
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
            }
        }
        .padding(18)
        .studioGlassCard()
    }

    private var shortcutsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader("Global Shortcuts", subtitle: "Control Sonic from anywhere on macOS")
            ShortcutSettings(shortcuts: GlobalShortcuts.shared)
        }
        .padding(18)
        .studioGlassCard()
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
        .studioGlassCard()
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

            StudioGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button { SonicLinks.open(SonicLinks.portfolio) } label: {
                        Label("github.com/rajadityaaa23", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))

                    Button { SonicLinks.open(SonicLinks.source) } label: {
                        Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))

                    Button { SonicLinks.open(SonicLinks.changes) } label: {
                        Label("Changelog", systemImage: "list.bullet.rectangle")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                }
            }
        }
        .padding(18)
        .studioGlassCard()
    }
}
