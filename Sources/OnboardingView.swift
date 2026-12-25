import SwiftUI

extension OnboardingStep {
    var title: String {
        switch self {
        case .welcome: return "Your lyrics, reimagined in motion"
        case .player: return "Connect your music player"
        case .style: return "Pick your first lyric effect"
        case .done: return "Sonic Studio is ready"
        }
    }

    var message: String {
        switch self {
        case .welcome:
            return "Sonic watches what plays in Spotify, Apple Music, or YouTube and renders word-synced lyric effects across your Mac's desktop and lock screen."
        case .player:
            return "Sonic asks your player which song is playing and how far along it is. macOS prompts once per player: open yours, then choose Allow."
        case .style:
            return "\(LyricStyle.allCases.count) handcrafted effects to explore. Switch anytime in the Effects store or right from the menu bar."
        case .done:
            return "Start a song and lock your screen to see Sonic live. Sonic Studio stays one click away in your menu bar."
        }
    }

    var actionTitle: String {
        switch self {
        case .welcome: return "Start setup"
        case .player, .style: return "Continue"
        case .done: return "Open Sonic Studio"
        }
    }
}

/// First-run 4-step Liquid Glass onboarding flow: Welcome, Player, Style, and Done.
struct OnboardingView: View {
    private enum Metrics {
        static let textWidth: CGFloat = 400
        static let sideMaxWidth: CGFloat = 600
        static let columnSpacing: CGFloat = 52
        static let previewAspect: CGFloat = 1.6
        static let previewCorner: CGFloat = 18
        static let thumbColumns = 6
        static let thumbSpacing: CGFloat = 8
        static let thumbCorner: CGFloat = 9
        static let dot: CGFloat = 6
    }

    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var stills: StyleStills
    @Environment(\.flatGlass) private var flat
    @Namespace private var glassNamespace

    var body: some View {
        let step = model.onboardingStep
        let calm = settings.reduceMotion
        ZStack {
            StudioAmbientBackground()

            StudioGlassContainer(spacing: 18) {
                HStack(spacing: Metrics.columnSpacing) {
                    textColumn(step)
                        .frame(width: Metrics.textWidth, alignment: .leading)
                    sideColumn(step)
                        .frame(maxWidth: Metrics.sideMaxWidth)
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 56)
        }
        .animation(calm ? nil : StudioMotion.spring, value: step)
        .animation(calm ? nil : StudioMotion.spring, value: model.browsed)
    }

    // MARK: Left Column

    private func textColumn(_ step: OnboardingStep) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                StudioBrandMark(size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sonic")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("STUDIO")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(StudioPalette.amber)
                }
            }
            .padding(.bottom, 26)

            progress(step)

            Text(step.title)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(StudioPalette.textPrimary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)

            Text(step.message)
                .font(.system(size: 14))
                .foregroundStyle(StudioPalette.textSecondary)
                .lineSpacing(3.5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)

            StudioGlassContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button(step.actionTitle) { model.advanceOnboarding() }
                        .buttonStyle(StudioPrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                    if step != .welcome {
                        Button("Back") { model.retreatOnboarding() }
                            .buttonStyle(StudioGlassButtonStyle())
                    }
                }
            }
            .padding(.top, 28)
        }
        .id(step)
        .transition(.opacity)
    }

    private func progress(_ step: OnboardingStep) -> some View {
        let steps = OnboardingStep.allCases
        return HStack(spacing: 10) {
            HStack(spacing: 5) {
                ForEach(steps, id: \.self) { each in
                    let active = each == step
                    let passed = each.rawValue < step.rawValue
                    Group {
                        if active {
                            Capsule().fill(StudioPalette.brandHorizontal)
                        } else {
                            Capsule().fill(Color.white.opacity(passed ? 0.55 : 0.20))
                        }
                    }
                    .frame(width: active ? 20 : Metrics.dot, height: Metrics.dot)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .studioGlassSurface(
                in: Capsule(),
                tone: .tinted(StudioPalette.glassTintControl),
                fallbackFill: StudioPalette.card
            )

            Text("Step \(step.rawValue + 1) of \(steps.count)")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(StudioPalette.textTertiary)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Right Column

    @ViewBuilder private func sideColumn(_ step: OnboardingStep) -> some View {
        switch step {
        case .welcome, .done:
            preview(badgeExtra: step == .done ? "Ready to play" : nil)
        case .player:
            StudioGlassContainer(spacing: 12) {
                VStack(spacing: 12) {
                    ForEach(Player.allCases, id: \.self) { player in
                        PlayerPanel(
                            player: player,
                            link: model.playerLink,
                            monitor: model.monitor,
                            engine: model.engine,
                            settings: settings,
                            compact: true
                        )
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .studioGlassCard(cornerRadius: 16, tone: .regular)
                    }
                }
            }
        case .style:
            VStack(spacing: 16) {
                preview(badgeExtra: nil)
                thumbnails
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
        }
    }

    private func preview(badgeExtra: String?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.previewCorner, style: .continuous)
        return model.browsed.placeholderColor
            .aspectRatio(Metrics.previewAspect, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    if flat, let still = stills.images[model.browsed] {
                        Image(decorative: still, scale: StyleStills.scale)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    } else {
                        TileScene(demo: model.heroDemo, size: geometry.size, settings: settings, live: model.live)
                            .id(model.browsed)
                            .transition(.opacity)
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(StudioPalette.specularRim, lineWidth: 1))
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 8) {
                    StudioBadge(
                        text: model.browsed.category,
                        tint: StudioPalette.coral.opacity(0.24),
                        foreground: StudioPalette.amber,
                        border: StudioPalette.hairlineAccent
                    )
                    .fixedSize()
                    Text(model.browsed.rawValue)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                    if let badgeExtra {
                        Text("· \(badgeExtra)")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioPalette.liveGreen)
                            .lineLimit(1)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .studioGlassSurface(
                    in: Capsule(),
                    tone: .elevated,
                    fallbackFill: Color.black.opacity(0.72)
                )
                .padding(12)
            }
            .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
            .accessibilityHidden(true)
    }

    private var thumbnails: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Metrics.thumbSpacing), count: Metrics.thumbColumns)
        return LazyVGrid(columns: columns, spacing: Metrics.thumbSpacing) {
            ForEach(LyricStyle.allCases, id: \.self) { style in
                thumbnail(style, watching: style == model.browsed)
            }
        }
    }

    private func thumbnail(_ style: LyricStyle, watching: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.thumbCorner, style: .continuous)
        return Button { model.browse(style) } label: {
            VStack(spacing: 4) {
                style.placeholderColor
                    .aspectRatio(Metrics.previewAspect, contentMode: .fit)
                    .overlay {
                        if let still = stills.images[style] {
                            Image(decorative: still, scale: StyleStills.scale)
                                .resizable()
                                .interpolation(.high)
                        }
                    }
                    .clipShape(shape)
                    .overlay(
                        shape.strokeBorder(
                            watching ? StudioPalette.amber : StudioPalette.hairline,
                            lineWidth: watching ? 2 : 1
                        )
                    )
                Text(style.rawValue)
                    .font(.system(size: 10, weight: watching ? .semibold : .regular))
                    .foregroundStyle(watching ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Preview \(style.rawValue)")
        .accessibilityAddTraits(watching ? .isSelected : [])
    }
}
