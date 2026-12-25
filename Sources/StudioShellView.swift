import SwiftUI

/// The 3-zone Sonic Studio shell: Left Navigation Rail + Center Route Workspace + Right Docked Live Inspector.
struct StudioShellView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            let inspectorW: CGFloat = geo.size.width < 1100 ? 268 : StudioLayout.inspectorWidth
            let compactHeader = (geo.size.width - StudioLayout.railWidth - (model.inspectorOpen ? inspectorW : 0)) < 540
            ZStack {
                StudioAmbientBackground()

                HStack(spacing: 0) {
                    leftRail
                    workspaceColumn(compactHeader: compactHeader)
                    if model.inspectorOpen {
                        EffectInspectorView(model: model, settings: settings, stills: model.stills, width: inspectorW)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .animation(settings.reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.88), value: model.inspectorOpen)
            }
        }
        .background(searchShortcut)
    }

    // MARK: Left Navigation Rail

    private var leftRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Room for macOS traffic lights (fullSizeContentView titlebar)
            Color.clear.frame(height: 36)

            // Brand header
            HStack(spacing: 10) {
                StudioBrandMark(size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Sonic")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text("STUDIO")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(1.3)
                        .foregroundStyle(StudioPalette.amber.opacity(0.9))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)

            // Primary Store group
            railGroupHeader("EFFECTS STORE")
            VStack(spacing: 2) {
                railButton(.discover)
                railButton(.library, badge: settings.favouriteStyles.isEmpty ? nil : "\(settings.favouriteStyles.count)")
            }
            .padding(.horizontal, 10)

            // Studio editors group
            railGroupHeader("STUDIO")
                .padding(.top, 18)
            VStack(spacing: 2) {
                railButton(.lockScreen)
                railButton(.typography)
                railButton(.connections)
                railButton(.youtubeGuide)
                railButton(.extraFeatures)
            }
            .padding(.horizontal, 10)

            Spacer(minLength: 12)

            // Update notice if waiting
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
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(StudioPalette.subtleBrandTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(StudioPalette.hairlineAccent, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            // Settings link
            VStack(spacing: 2) {
                railButton(.settings)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)

            // Compact live player status pill
            playerStatusPill
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
        }
        .frame(width: StudioLayout.railWidth)
        .background(StudioPalette.rail.opacity(0.92))
        .overlay(alignment: .trailing) {
            Rectangle().fill(StudioPalette.hairline).frame(width: 1)
        }
    }

    private func railGroupHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.0)
            .foregroundStyle(StudioPalette.textTertiary)
            .padding(.horizontal, 18)
            .padding(.bottom, 6)
    }

    private func railButton(_ route: StudioRoute, badge: String? = nil) -> some View {
        let selected = model.route == route
        return Button { model.navigate(to: route) } label: {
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
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(selected ? StudioPalette.amber : StudioPalette.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(selected ? 0.14 : 0.08), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(StudioPalette.subtleBrandTint)
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(StudioPalette.hairlineAccent, lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var playerStatusPill: some View {
        PlayerStatusChip(
            link: model.playerLink,
            monitor: model.monitor,
            onTap: { model.navigate(to: .connections) }
        )
    }

    // MARK: Center Workspace

    private func workspaceColumn(compactHeader: Bool) -> some View {
        VStack(spacing: 0) {
            workspaceHeader(compact: compactHeader)
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)

            ScrollView(.vertical) {
                routeContent(compact: compactHeader)
            }
            .scrollIndicators(.visible)
            .onScrollPhaseChange { _, phase in model.setScrolling(phase != .idle) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func workspaceHeader(compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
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

            if model.route.showsStoreControls {
                StudioSearchField(text: $model.searchQuery, focusTick: model.searchFocusTick)
                    .frame(minWidth: compact ? 130 : 180, maxWidth: compact ? 190 : 260)

                layoutToggle
            }

            // Inspector collapse button
            Button { model.inspectorOpen.toggle() } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(model.inspectorOpen ? StudioPalette.amber : StudioPalette.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(
                        model.inspectorOpen ? StudioPalette.coral.opacity(0.14) : Color.white.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(model.inspectorOpen ? StudioPalette.hairlineAccent : StudioPalette.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(model.inspectorOpen ? "Hide Inspector" : "Show Inspector")
            .accessibilityLabel(model.inspectorOpen ? "Hide Inspector" : "Show Inspector")
        }
        .padding(.horizontal, compact ? 16 : 24)
        .frame(height: StudioLayout.headerHeight)
        .background(StudioPalette.canvas.opacity(0.75))
    }

    private var layoutToggle: some View {
        HStack(spacing: 2) {
            ForEach(StoreLayoutMode.allCases) { mode in
                let active = model.layoutMode == mode
                Button { model.layoutMode = mode } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(active ? StudioPalette.textPrimary : StudioPalette.textTertiary)
                        .frame(width: 26, height: 26)
                        .background(active ? Color.white.opacity(0.12) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(mode.label)
                .accessibilityLabel(mode.label)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
    }

    @ViewBuilder
    private func routeContent(compact: Bool) -> some View {
        switch model.route {
        case .discover:
            EffectsStoreView(model: model, settings: settings, stills: model.stills, compact: compact)
        case .library:
            EffectsLibraryView(model: model, settings: settings, stills: model.stills)
        case .lockScreen:
            LockScreenStudioView(settings: settings)
        case .typography:
            TypographyStudioView(settings: settings)
        case .connections:
            ConnectionsStudioView(model: model, settings: settings)
        case .youtubeGuide:
            YouTubeGuideView(model: model)
        case .extraFeatures:
            ExtraFeaturesView(settings: settings, engine: model.engine, monitor: model.monitor,
                              sleepTimer: model.sleepTimer, powerMonitor: model.powerMonitor,
                              viewModel: model.extraFeaturesVM)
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

/// Compact live player status indicator at the bottom of the left navigation rail.
private struct PlayerStatusChip: View {
    @ObservedObject var link: PlayerLink
    @ObservedObject var monitor: NowPlayingMonitor
    let onTap: () -> Void

    var body: some View {
        let spotifyHealth = link.health(of: .spotify, source: monitor.player, isPlaying: monitor.isPlaying)
        let musicHealth = link.health(of: .music, source: monitor.player, isPlaying: monitor.isPlaying)
        let youtubeHealth = link.health(of: .youtube, source: monitor.player, isPlaying: monitor.isPlaying)
        let trackTitle = monitor.track?.title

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
                    Text(trackTitle != nil ? (monitor.player ?? "Playing") : "Manage connections")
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
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Open player connections & timing")
    }
}
