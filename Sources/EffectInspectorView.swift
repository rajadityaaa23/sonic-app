import SwiftUI

/// Sleek docked Live Preview Pane (`320px`, collapsible on `.effects`).
/// Focused strictly on previewing, stepping, starring, and applying an effect (plus contextual Map controls),
/// with zero duplicated sliders or toggles from Appearance / Lock Screen / Players & Sync.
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
        let paneShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        VStack(spacing: 0) {
            inspectorHeader(isActive: isActive)
            PanelRule()

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    livePreview(for: style)
                    identityBlock(for: style)
                    actionControls(for: style, isActive: isActive, isPinned: isPinned)

                    if style == .map {
                        PanelRule()
                        mapControls
                    }
                }
                .padding(16)
            }
            .scrollIndicators(.never)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .studioGlassSurface(
            in: paneShape,
            tone: .clear,
            fallbackFill: StudioPalette.inspector,
            stroke: flat ? StudioPalette.hairline : nil
        )
        .shadow(color: .black.opacity(flat ? 0.25 : 0.18), radius: 16, y: 6)
    }

    private func inspectorHeader(isActive: Bool) -> some View {
        HStack(spacing: 8) {
            Text("Live Preview")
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
                    tint: StudioPalette.coral.opacity(0.18),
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
        .overlay(shape.strokeBorder(StudioPalette.specularRim, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .accessibilityHidden(true)
    }

    private func identityBlock(for style: LyricStyle) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(style.category.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(StudioPalette.amber.opacity(0.92))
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

    private func actionControls(for style: LyricStyle, isActive: Bool, isPinned: Bool) -> some View {
        VStack(spacing: 10) {
            StudioGlassContainer(spacing: 8) {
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
                        .background(
                            StudioPalette.liveGreen.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(StudioPalette.liveGreen.opacity(0.38), lineWidth: 1)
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

            StudioGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button { model.step(-1) } label: {
                        Label("Previous", systemImage: "chevron.left")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))

                    Button { model.step(1) } label: {
                        HStack(spacing: 4) {
                            Text("Next")
                            Image(systemName: "chevron.right")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                }
            }
        }
    }

    private var mapControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MAP DISPLAY")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(StudioPalette.textTertiary)

            StudioGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button { settings.mapIn3D.toggle() } label: {
                        Label(
                            settings.mapIn3D ? "3D View" : "Flat View",
                            systemImage: settings.mapIn3D ? "cube" : "map"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))

                    Button { settings.mapFillsDisplay.toggle() } label: {
                        Label(
                            settings.mapFillsDisplay ? "Fullscreen" : "Window",
                            systemImage: settings.mapFillsDisplay ? "rectangle.inset.filled" : "macwindow"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                }
            }
        }
    }
}

/// Compact wrapping badge layout for the Live Preview Pane.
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
