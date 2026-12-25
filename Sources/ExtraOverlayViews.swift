import SwiftUI

/// Compact Liquid Glass Now-Playing card displaying water-animated album art, song title, and artist on the overlay.
struct TrackBadgeView: View {
    let artwork: NSImage?
    var blurredArtwork: NSImage? = nil
    var palette: [NSColor]? = nil
    let track: Track
    let showProgress: Bool
    let position: Double
    let duration: Double
    var isPlaying: Bool = true
    var reduceMotion: Bool = false
    var clock: Double? = nil
    /// When set, the progress bar becomes an interactive seek slider that scrubs the active player.
    var onSeek: ((Double) -> Void)? = nil
    @Environment(\.flatGlass) private var flat

    private var glassTint: Color {
        if let primary = palette?.first {
            let srgb = primary.usingColorSpace(.sRGB) ?? primary
            return Color(
                red: 0.06 + srgb.redComponent * 0.14,
                green: 0.07 + srgb.greenComponent * 0.14,
                blue: 0.11 + srgb.blueComponent * 0.14
            ).opacity(0.40)
        }
        return StudioPalette.glassTintDark
    }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Group {
                    if let artwork {
                        WaterAlbumArtView(
                            image: artwork,
                            blurredImage: blurredArtwork,
                            palette: palette,
                            isPlaying: isPlaying,
                            reduceMotion: reduceMotion,
                            cornerRadius: 11,
                            overrideClock: clock
                        )
                    } else {
                        ZStack {
                            Color.white.opacity(0.12)
                            Image(systemName: "music.note")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.30), radius: 8, y: 3)

                VStack(alignment: .leading, spacing: 3) {
                    Text(isPlaying ? "NOW PLAYING" : "PAUSED")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.60))
                    Text(track.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.97))
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                    if showProgress && duration > 0 {
                        ProgressBarView(position: position, duration: duration, onSeek: onSeek)
                            .padding(.top, 3)
                    }
                }
                .frame(width: 214, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .modifier(BadgeGlassSurface(
            shape: cardShape,
            tint: glassTint,
            interactive: onSeek != nil,
            artwork: artwork,
            blurredArtwork: blurredArtwork,
            palette: palette,
            isPlaying: isPlaying,
            reduceMotion: reduceMotion,
            clock: clock,
            flat: flat
        ))
        .shadow(color: .black.opacity(flat ? 0.42 : 0.24), radius: flat ? 20 : 12, y: 6)
        .allowsHitTesting(onSeek != nil)
        .accessibilityHidden(onSeek == nil)
    }
}

private struct BadgeGlassSurface: ViewModifier {
    let shape: RoundedRectangle
    let tint: Color
    let interactive: Bool
    let artwork: NSImage?
    let blurredArtwork: NSImage?
    let palette: [NSColor]?
    let isPlaying: Bool
    let reduceMotion: Bool
    let clock: Double?
    let flat: Bool

    func body(content: Content) -> some View {
        if flat {
            content
                .background {
                    ZStack {
                        if let artwork {
                            WaterAlbumArtView(
                                image: artwork,
                                blurredImage: blurredArtwork ?? artwork,
                                palette: palette,
                                isPlaying: isPlaying,
                                reduceMotion: reduceMotion,
                                cornerRadius: 16,
                                overrideClock: clock
                            )
                            .blur(radius: 10, opaque: true)
                            .opacity(0.42)
                        }
                        shape.fill(Color(red: 0.068, green: 0.076, blue: 0.118).opacity(0.84))
                        shape.fill(StudioPalette.topSheen)
                    }
                    .clipShape(shape)
                }
                .overlay(
                    shape.strokeBorder(StudioPalette.specularRim, lineWidth: 1.0)
                )
        } else {
            content
                .glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.28), Color.white.opacity(0.06), Color.white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                )
        }
    }
}

/// Slim hairline playback progress bar with elapsed / total timecode, optionally interactive for scrubbing.
struct ProgressBarView: View {
    let position: Double
    let duration: Double
    var onSeek: ((Double) -> Void)? = nil
    @State private var dragFraction: Double?
    @State private var isHovering = false

    private var fraction: Double {
        if let dragFraction { return min(1, max(0, dragFraction)) }
        guard duration > 0 else { return 0 }
        return min(1, max(0, position / duration))
    }

    private var displayedPosition: Double {
        if let dragFraction, duration > 0 { return min(duration, max(0, dragFraction * duration)) }
        return position
    }

    var body: some View {
        let interactive = onSeek != nil && duration > 0
        let active = dragFraction != nil || isHovering
        HStack(spacing: 7) {
            Text(LyricExporter.formatClock(displayedPosition))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.68))

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let barHeight: CGFloat = (interactive && active) ? 5 : 3
                let thumbSize: CGFloat = dragFraction != nil ? 11 : 9
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.24 : 0.18))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                        .frame(height: barHeight)
                    Capsule()
                        .fill(Color.white.opacity(active ? 0.98 : 0.90))
                        .frame(width: max(0, width * fraction), height: barHeight)
                    if interactive && active {
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.5))
                            .frame(width: thumbSize, height: thumbSize)
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                            .offset(x: max(0, min(width - thumbSize, width * fraction - thumbSize * 0.5)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onHover { hovering in
                    if interactive { isHovering = hovering }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard interactive else { return }
                            dragFraction = min(1, max(0, value.location.x / width))
                        }
                        .onEnded { value in
                            guard interactive, let onSeek else { return }
                            let finalFraction = min(1, max(0, value.location.x / width))
                            dragFraction = nil
                            onSeek(finalFraction * duration)
                        }
                )
            }
            .frame(height: interactive ? 14 : 3)

            Text(LyricExporter.formatClock(duration))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.58))
        }
        .frame(maxWidth: 214)
        .animation(.easeOut(duration: 0.14), value: active)
    }
}

/// Brief Liquid Glass banner shown when a new song starts.
struct TrackToastView: View {
    let artwork: NSImage?
    let track: Track
    @Environment(\.flatGlass) private var flat

    var body: some View {
        let toastShape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        HStack(spacing: 11) {
            Group {
                if let artwork {
                    Image(nsImage: artwork)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        Color.white.opacity(0.14)
                        Image(systemName: "music.note")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
            }
            .frame(width: 38, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text("NOW PLAYING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.60))
                Text(track.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.97))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.74))
                    .lineLimit(1)
            }
            .frame(maxWidth: 260, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .modifier(GlassSurface(shape: toastShape, tint: StudioPalette.glassTintDark))
        .shadow(color: .black.opacity(flat ? 0.42 : 0.24), radius: flat ? 20 : 14, y: 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Subtle upcoming lyric line pill shown beneath the main lyric band.
struct NextLinePreviewView: View {
    let text: String
    let shadowStrength: Double

    var body: some View {
        Text(text)
            .font(.system(size: 14.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(1)
            .truncationMode(.tail)
            .shadow(color: .black.opacity(shadowStrength * 0.7), radius: 6, y: 1)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .modifier(GlassSurface(shape: Capsule(), tint: Color.black.opacity(0.24), clear: true))
            .padding(.horizontal, 40)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Gentle three-dot breathing indicator inside a subtle Liquid Glass pill during long instrumental gaps.
struct InterludeDotsView: View {
    let clock: Double
    let animated: Bool

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { index in
                let phase = animated ? (sin(clock * 2.4 - Double(index) * 0.75) * 0.5 + 0.5) : 0.7
                Circle()
                    .fill(Color.white.opacity(0.36 + 0.58 * phase))
                    .frame(width: 9, height: 9)
                    .scaleEffect(0.82 + 0.28 * phase)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .modifier(GlassSurface(shape: Capsule(), tint: Color.black.opacity(0.22), clear: true))
        .shadow(color: .black.opacity(0.28), radius: 8, y: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
