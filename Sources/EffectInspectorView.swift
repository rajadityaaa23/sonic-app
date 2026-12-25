import SwiftUI

/// Right docked live-preview inspector (`320px`, collapsible).
/// Lets users preview and tweak any effect without changing their live overlay until they click Apply.
struct EffectInspectorView: View {
    private enum Metrics {
        static let previewAspect: CGFloat = 1.56
        static let previewCorner: CGFloat = 14
        static let sectionSpacing: CGFloat = 16
    }

    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var stills: StyleStills
    var width: CGFloat = StudioLayout.inspectorWidth
    @Environment(\.flatGlass) private var flat

    var body: some View {
        let style = model.inspectedStyle
        let isActive = settings.style == style
        let isPinned = settings.favouriteStyles.contains(style)

        VStack(spacing: 0) {
            inspectorHeader(isActive: isActive)
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    livePreview(for: style)
                    identityBlock(for: style, isActive: isActive)
                    actionRow(for: style, isActive: isActive, isPinned: isPinned)
                    Rectangle().fill(StudioPalette.hairline).frame(height: 1)
                    quickControls(for: style)
                    Rectangle().fill(StudioPalette.hairline).frame(height: 1)
                    quickLinks
                }
                .padding(16)
            }
            .scrollIndicators(.never)
        }
        .frame(width: width)
        .background(StudioPalette.inspector.opacity(0.92))
        .overlay(alignment: .leading) {
            Rectangle().fill(StudioPalette.hairline).frame(width: 1)
        }
    }

    private func inspectorHeader(isActive: Bool) -> some View {
        HStack(spacing: 8) {
            Text("Inspector")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudioPalette.textPrimary)
            HStack(spacing: 4) {
                Circle()
                    .fill(model.suspended ? StudioPalette.textTertiary : StudioPalette.liveGreen)
                    .frame(width: 6, height: 6)
                Text(model.suspended ? "Paused" : "Live")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Color.white.opacity(0.06), in: Capsule())

            Spacer()

            if isActive {
                StudioBadge(
                    text: "Active",
                    tint: StudioPalette.coral.opacity(0.16),
                    foreground: StudioPalette.amber,
                    border: StudioPalette.hairlineAccent
                )
            }
        }
        .padding(.horizontal, 16)
        .frame(height: StudioLayout.headerHeight)
    }

    private func livePreview(for style: LyricStyle) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.previewCorner, style: .continuous)
        return GeometryReader { geo in
            if flat, let still = stills.images[style] {
                Image(decorative: still, scale: StyleStills.scale)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                TileScene(demo: model.heroDemo, size: geo.size, settings: settings, live: model.live)
                    .id(style)
            }
        }
        .aspectRatio(Metrics.previewAspect, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(StudioPalette.hairlineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .accessibilityHidden(true)
    }

    private func identityBlock(for style: LyricStyle, isActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(style.category.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(StudioPalette.amber.opacity(0.9))
                Spacer()
                Text("\(Int((style.footprint * 100).rounded()))% footprint")
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(StudioPalette.textTertiary)
            }

            Text(style.rawValue)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(StudioPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(style.summary)
                .font(.system(size: 12.5))
                .foregroundStyle(StudioPalette.textSecondary)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

            let badges = style.capabilityBadges
            if !badges.isEmpty {
                InspectorBadgeWrap(badges: badges)
                    .padding(.top, 2)
            }
        }
    }

    private func actionRow(for style: LyricStyle, isActive: Bool, isPinned: Bool) -> some View {
        HStack(spacing: 8) {
            if isActive {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.liveGreen)
                    Text("Applied Live")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(StudioPalette.liveGreen.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(StudioPalette.liveGreen.opacity(0.35), lineWidth: 1)
                )
            } else {
                Button { model.apply(style) } label: {
                    Label("Apply Effect", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioPrimaryButtonStyle())
            }

            StudioStarButton(pinned: isPinned, size: 34) {
                settings.toggleFavourite(style)
            }
        }
    }

    private func quickControls(for style: LyricStyle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("QUICK CONTROLS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(StudioPalette.textTertiary)

            // Scale slider
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Scale")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Spacer()
                    Text("\(Int((settings.textScale * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(StudioPalette.amber)
                    if settings.textScale != 1.0 {
                        Button("Reset") { settings.textScale = 1.0 }
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(StudioPalette.textSecondary)
                            .buttonStyle(.plain)
                    }
                }
                Slider(value: $settings.textScale, in: AppSettings.textScaleRange) { Text("Scale") }
                    .adjustsWithScroll($settings.textScale, in: AppSettings.textScaleRange)
                    .labelsHidden()
                    .tint(StudioPalette.coral)
            }

            // Lyrics flow direction (Forward -> Backward or Backward -> Forward)
            VStack(alignment: .leading, spacing: 6) {
                Text("Lyrics Flow")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)

                HStack(spacing: 4) {
                    ForEach(LyricFlowDirection.allCases) { direction in
                        let selected = settings.lyricFlowDirection == direction
                        Button {
                            settings.lyricFlowDirection = direction
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: direction.symbol)
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(direction.shortLabel)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? StudioPalette.textPrimary : StudioPalette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(
                                selected ? StudioPalette.elevated : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(selected ? StudioPalette.hairlineAccent : .clear, lineWidth: 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(direction.subtitle)
                        .accessibilityLabel(direction.rawValue)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
            }

            // Contextual Map controls
            if style == .map {
                HStack(spacing: 8) {
                    Button { settings.mapIn3D.toggle() } label: {
                        Label(settings.mapIn3D ? "3D View" : "Flat View",
                              systemImage: settings.mapIn3D ? "cube" : "map")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))

                    Button { settings.mapFillsDisplay.toggle() } label: {
                        Label(settings.mapFillsDisplay ? "Fullscreen" : "Window",
                              systemImage: settings.mapFillsDisplay ? "rectangle.inset.filled" : "macwindow")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                }
            }

            // Standing timing nudge (preserves negated sign binding: later = -settings.syncOffset)
            let later = Binding(get: { -settings.syncOffset }, set: { settings.syncOffset = -$0 })
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Global Timing")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Spacer()
                    Text(PlayerSteps.offsetReadout(later.wrappedValue))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                Slider(value: later, in: AppSettings.syncOffsetRange) { Text("Global Timing") }
                    .adjustsWithScroll(later, in: AppSettings.syncOffsetRange)
                    .labelsHidden()
                    .tint(StudioPalette.amber)
            }

            // Ambient Fullscreen & Supersonic quick toggles
            HStack(spacing: 8) {
                Button { settings.ambientFullscreen.toggle() } label: {
                    Label(settings.ambientFullscreen ? "Ambient On" : "Ambient Off",
                          systemImage: settings.ambientFullscreen ? "rectangle.inset.filled" : "rectangle.dashed")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))

                Button { settings.supersonicEffect.toggle() } label: {
                    Label(settings.supersonicEffect ? "Particles On" : "Particles Off",
                          systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))
            }

            // Step previous / next
            HStack(spacing: 8) {
                Button { model.step(-1) } label: {
                    Label("Previous", systemImage: "chevron.left")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))

                Button { model.step(1) } label: {
                    HStack(spacing: 4) {
                        Text("Next")
                        Image(systemName: "chevron.right")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))
            }
        }
    }

    private var quickLinks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("STUDIO SHORTCUTS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(StudioPalette.textTertiary)

            quickLinkRow("Typography & Colors", subtitle: settings.font.rawValue, symbol: "textformat") {
                model.navigate(to: .typography)
            }
            quickLinkRow("Lock Screen & Clocks", subtitle: settings.clockStyle.rawValue, symbol: "lock.display") {
                model.navigate(to: .lockScreen)
            }
            quickLinkRow("Player Connections", subtitle: model.monitor.player ?? "Not connected", symbol: "waveform") {
                model.navigate(to: .connections)
            }
        }
    }

    private func quickLinkRow(_ title: String, subtitle: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioPalette.amber.opacity(0.9))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(StudioPalette.textTertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Compact wrapping badge layout without requiring `Layout` complexity issues.
private struct InspectorBadgeWrap: View {
    let badges: [String]

    var body: some View {
        let rows = chunked(badges, size: 2)
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { badge in
                        StudioBadge(
                            text: badge,
                            tint: Color.white.opacity(0.065),
                            foreground: StudioPalette.textSecondary,
                            border: StudioPalette.hairlineStrong
                        )
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func chunked(_ items: [String], size: Int) -> [[String]] {
        stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<min($0 + size, items.count)])
        }
    }
}
