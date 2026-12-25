import SwiftUI

/// Compact translucent Now-Playing card displaying water-animated album art, song title, and artist on the overlay.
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
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.32), radius: 8, y: 3)

                VStack(alignment: .leading, spacing: 3) {
                    Text(isPlaying ? "NOW PLAYING" : "PAUSED")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.55))
                    Text(track.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.97))
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                    if showProgress && duration > 0 {
                        ProgressBarView(position: position, duration: duration)
                            .padding(.top, 3)
                    }
                }
                .frame(width: 214, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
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
                cardShape.fill(.ultraThinMaterial.opacity(0.62))
                cardShape.fill(Color.black.opacity(0.30))
            }
            .clipShape(cardShape)
        }
        .overlay(
            cardShape
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.38), radius: 18, y: 7)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Slim hairline playback progress bar with elapsed / total timecode.
struct ProgressBarView: View {
    let position: Double
    let duration: Double

    private var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, position / duration))
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(LyricExporter.formatClock(position))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.65))

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                    Capsule()
                        .fill(Color.white.opacity(0.88))
                        .frame(width: max(0, geo.size.width * fraction))
                }
            }
            .frame(height: 3)

            Text(LyricExporter.formatClock(duration))
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: 214)
    }
}

/// Brief glassy banner shown when a new song starts.
struct TrackToastView: View {
    let artwork: NSImage?
    let track: Track

    var body: some View {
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

            VStack(alignment: .leading, spacing: 2) {
                Text("NOW PLAYING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.58))
                Text(track.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            .frame(maxWidth: 260, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial.opacity(0.8), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.38), radius: 18, y: 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Subtle upcoming lyric line shown beneath the main lyric band.
struct NextLinePreviewView: View {
    let text: String
    let shadowStrength: Double

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white.opacity(0.52))
            .lineLimit(1)
            .truncationMode(.tail)
            .shadow(color: .black.opacity(shadowStrength), radius: 8, y: 2)
            .padding(.horizontal, 40)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Gentle three-dot breathing indicator shown during long instrumental gaps / intros / outros.
struct InterludeDotsView: View {
    let clock: Double
    let animated: Bool

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<3, id: \.self) { index in
                let phase = animated ? (sin(clock * 2.4 - Double(index) * 0.75) * 0.5 + 0.5) : 0.7
                Circle()
                    .fill(Color.white.opacity(0.32 + 0.58 * phase))
                    .frame(width: 9, height: 9)
                    .scaleEffect(0.82 + 0.28 * phase)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
