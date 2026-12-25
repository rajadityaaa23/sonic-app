import SwiftUI

/// Liquid Glass Studio Shell: Floating Liquid Glass Sidebar + Unified Top Toolbar + Workspace + Optional Live Preview Pane.
struct StudioShellView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings
    @Environment(\.flatGlass) private var flat
    @Namespace private var sidebarNamespace

    var body: some View {
        GeometryReader { geo in
            let inspectorW: CGFloat = geo.size.width < 1100 ? 278 : StudioLayout.inspectorWidth
            let showsInspector = model.route == .effects && model.inspectorOpen
            let workspaceW = geo.size.width - StudioLayout.railWidth - (showsInspector ? inspectorW : 0)
            let compactHeader = workspaceW < 540

            ZStack {
                StudioAmbientBackground()

                HStack(spacing: 0) {
                    floatingSidebar
                        .padding(.top, 10)
                        .padding(.bottom, 10)
                        .padding(.leading, 10)

                    workspaceColumn(compactHeader: compactHeader)

                    if showsInspector {
                        EffectInspectorView(model: model, settings: settings, stills: model.stills, width: inspectorW)
                            .padding(.top, 10)
                            .padding(.bottom, 10)
                            .padding(.trailing, 10)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .animation(settings.reduceMotion ? nil : StudioMotion.spring, value: showsInspector)
                .animation(settings.reduceMotion ? nil : StudioMotion.snappy, value: model.route)
            }
        }
        .background(searchShortcut)
    }

    // MARK: Floating Liquid Glass Sidebar

    private var floatingSidebar: some View {
        let sidebarShape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let sidebarWidth = StudioLayout.railWidth - 10
        return VStack(alignment: .leading, spacing: 0) {
            // Clearance for macOS traffic lights under fullSizeContentView
            Color.clear.frame(height: 28)

            // Brand header
            HStack(spacing: 10) {
                StudioBrandMark(size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Sonic")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("STUDIO")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.3)
                        .foregroundStyle(StudioPalette.amber.opacity(0.92))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)

            // 6 Consolidated Routes
            StudioGlassContainer(spacing: 4) {
                VStack(spacing: 3) {
                    ForEach(StudioRoute.allCases) { route in
                        railButton(route)
                    }
                }
                .padding(.horizontal, 8)
            }

            Spacer(minLength: 12)

            // Pending update notice
            if let updater = model.updater, let pending = updater.pending {
                Button { updater.act() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.amber)
                        Text(pending.label)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .studioGlassSurface(
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous),
                        tone: .accent,
                        interactive: true,
                        fallbackFill: Color(red: 0.19, green: 0.11, blue: 0.12),
                        stroke: StudioPalette.hairlineAccent
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            // Compact live player status chip
            PlayerStatusChip(
                link: model.playerLink,
                monitor: model.monitor,
                onTap: { model.navigate(to: .players) }
            )
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .studioGlassSurface(
            in: sidebarShape,
            tone: .clear,
            fallbackFill: StudioPalette.rail,
            stroke: flat ? StudioPalette.hairline : nil
        )
        .shadow(color: .black.opacity(flat ? 0.25 : 0.18), radius: 16, y: 6)
    }

    @ViewBuilder
    private func railButton(_ route: StudioRoute) -> some View {
        let selected = model.route == route
        let pillShape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let badge: String? = (route == .effects && !settings.favouriteStyles.isEmpty)
            ? "\(settings.favouriteStyles.count)"
            : nil

        Button { model.navigate(to: route) } label: {
            HStack(spacing: 9) {
                Image(systemName: route.symbol)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? StudioPalette.amber : StudioPalette.textSecondary)
                    .frame(width: 18)

                Text(route.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? StudioPalette.textPrimary : StudioPalette.textSecondary)

                Spacer(minLength: 4)

                if let badge {
                    HStack(spacing: 2.5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(selected ? StudioPalette.amber : StudioPalette.textTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(selected ? 0.14 : 0.07), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 35)
            .modifier(
                StudioSelectableGlassModifier(
                    selected: selected,
                    shape: pillShape,
                    tint: StudioPalette.coral.opacity(0.28),
                    fallbackFill: nil,
                    fallbackTint: StudioPalette.subtleBrandTint,
                    stroke: StudioPalette.hairlineAccent,
                    glassID: "activeRoute",
                    namespace: sidebarNamespace
                )
            )
            .contentShape(pillShape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Center Workspace

    private func workspaceColumn(compactHeader: Bool) -> some View {
        VStack(spacing: 0) {
            workspaceHeader(compact: compactHeader)
                .padding(.horizontal, 16)
                .padding(.top, 10)

            ScrollView(.vertical) {
                routeContent(compact: compactHeader)
            }
            .scrollIndicators(.visible)
            .onScrollPhaseChange { _, phase in model.setScrolling(phase != .idle) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func workspaceHeader(compact: Bool) -> some View {
        let barShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(spacing: compact ? 8 : 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.route.title)
                    .font(.system(size: compact ? 15 : 16, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .lineLimit(1)
                if !compact {
                    Text(model.route.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(StudioPalette.textTertiary)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            if !compact {
                HeaderNowPlayingPill(monitor: model.monitor) {
                    model.navigate(to: .players)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            if model.route.showsStoreControls {
                StudioSearchField(text: $model.searchQuery, focusTick: model.searchFocusTick)
                    .frame(width: compact ? 140 : 172)

                StudioGlassContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        layoutToggle
                        inspectorToggle
                    }
                }
            }
        }
        .padding(.horizontal, compact ? 14 : 16)
        .frame(height: StudioLayout.headerHeight)
        .studioGlassSurface(
            in: barShape,
            tone: .clear,
            fallbackFill: StudioPalette.rail,
            stroke: flat ? StudioPalette.hairline : nil
        )
    }

    private var layoutToggle: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return HStack(spacing: 2) {
            ForEach(StoreLayoutMode.allCases) { mode in
                let active = model.layoutMode == mode
                Button { model.layoutMode = mode } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                        .frame(width: 26, height: 26)
                        .background(
                            active ? Color.white.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .help(mode.label)
                .accessibilityLabel(mode.label)
            }
        }
        .padding(2)
        .studioGlassSurface(
            in: shape,
            tone: .tinted(StudioPalette.glassTintControl),
            interactive: true,
            fallbackFill: StudioPalette.card
        )
    }

    private var inspectorToggle: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { model.inspectorOpen.toggle() } label: {
            Image(systemName: "sidebar.right")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(model.inspectorOpen ? StudioPalette.amber : StudioPalette.textSecondary)
                .frame(width: 30, height: 30)
                .studioGlassSurface(
                    in: shape,
                    tone: model.inspectorOpen ? .accent : .tinted(StudioPalette.glassTintControl),
                    interactive: true,
                    fallbackFill: model.inspectorOpen ? Color(red: 0.22, green: 0.12, blue: 0.12) : StudioPalette.card,
                    stroke: model.inspectorOpen ? StudioPalette.hairlineAccent : nil
                )
        }
        .buttonStyle(.plain)
        .help(model.inspectorOpen ? "Hide Live Preview" : "Show Live Preview")
        .accessibilityLabel(model.inspectorOpen ? "Hide Live Preview" : "Show Live Preview")
    }

    @ViewBuilder
    private func routeContent(compact: Bool) -> some View {
        switch model.route {
        case .effects:
            EffectsStoreView(model: model, settings: settings, stills: model.stills, compact: compact)
        case .appearance:
            AppearanceStudioView(model: model, settings: settings)
        case .lockScreen:
            LockScreenStudioView(settings: settings)
        case .players:
            PlayersSyncStudioView(model: model, settings: settings)
        case .features:
            ExtraFeaturesView(
                settings: settings,
                engine: model.engine,
                monitor: model.monitor,
                sleepTimer: model.sleepTimer,
                powerMonitor: model.powerMonitor,
                viewModel: model.extraFeaturesVM
            )
        case .settings:
            SettingsStudioView(model: model, loginItem: model.loginItem, updater: model.updater)
        }
    }

    private var searchShortcut: some View {
        Button("Search Effects") { model.focusSearch() }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true)
    }
}

private extension AppUpdater.Pending {
    var label: String {
        switch self {
        case .ready: return "Restart to update"
        case .available(let version): return "Update \(version)"
        }
    }
}

/// Live now-playing / connection status pill inside the unified top toolbar.
private struct HeaderNowPlayingPill: View {
    @ObservedObject var monitor: NowPlayingMonitor
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 7) {
                Circle()
                    .fill(monitor.isPlaying ? StudioPalette.liveGreen : (monitor.track != nil ? StudioPalette.amber : StudioPalette.textTertiary))
                    .frame(width: 6.5, height: 6.5)

                if let track = monitor.track {
                    Text("\(track.title) — \(track.artist)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: 160, alignment: .leading)
                } else {
                    Text("No music playing")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .studioGlassSurface(
                in: Capsule(),
                tone: .tinted(StudioPalette.glassTintControl),
                interactive: true,
                fallbackFill: StudioPalette.card
            )
        }
        .buttonStyle(.plain)
        .help("Open Players & Sync")
    }
}

/// Compact live player status indicator at the bottom of the floating Liquid Glass sidebar.
private struct PlayerStatusChip: View {
    @ObservedObject var link: PlayerLink
    @ObservedObject var monitor: NowPlayingMonitor
    let onTap: () -> Void

    var body: some View {
        let spotifyHealth = link.health(of: .spotify, source: monitor.player, isPlaying: monitor.isPlaying)
        let musicHealth = link.health(of: .music, source: monitor.player, isPlaying: monitor.isPlaying)
        let youtubeHealth = link.health(of: .youtube, source: monitor.player, isPlaying: monitor.isPlaying)
        let trackTitle = monitor.track?.title
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        Button(action: onTap) {
            HStack(spacing: 9) {
                HStack(spacing: -3) {
                    StatusDot(health: musicHealth)
                        .padding(1.5)
                        .background(StudioPalette.rail, in: Circle())
                    StatusDot(health: spotifyHealth)
                        .padding(1.5)
                        .background(StudioPalette.rail, in: Circle())
                    StatusDot(health: youtubeHealth)
                        .padding(1.5)
                        .background(StudioPalette.rail, in: Circle())
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(trackTitle ?? "Music Players")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                    Text(trackTitle != nil ? (monitor.player ?? "Playing") : "Players & sync")
                        .font(.system(size: 10))
                        .foregroundStyle(StudioPalette.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .studioGlassSurface(
                in: shape,
                tone: .tinted(StudioPalette.glassTintControl),
                interactive: true,
                fallbackFill: StudioPalette.card
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help("Open Players & Sync")
    }
}
