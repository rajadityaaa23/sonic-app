import SwiftUI

/// Full-bleed album cover backdrop with live opacity/blur sliders, soft atmospheric orb depth,
/// full edge-to-edge blur over the top notch and bottom login area, and the selected real-time clock.
struct AlbumBackdropView: View {
    let image: NSImage
    let track: Track?
    let palette: [NSColor]?
    let clockStyle: LockClockStyle
    let opacity: Double
    let blurRadius: Double
    let reduceMotion: Bool
    var isPaused = false

    private var trackID: String {
        track.map { "\($0.title)\u{0}\($0.artist)\u{0}\($0.duration)" } ?? ""
    }

    private var orbColors: [Color] {
        let extracted = (palette ?? []).prefix(3).map { Color(nsColor: $0) }
        if extracted.count == 3 { return extracted }
        if extracted.count == 2 { return [extracted[0], extracted[1], .white.opacity(0.65)] }
        if extracted.count == 1 { return [extracted[0], extracted[0].opacity(0.75), .white.opacity(0.6)] }
        return [
            Color(red: 0.90, green: 0.25, blue: 0.20),
            Color(red: 0.95, green: 0.55, blue: 0.35),
            Color(red: 1.00, green: 0.92, blue: 0.85)
        ]
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let colors = orbColors
            let coverAlpha = min(max(opacity, 0), 1)
            let edgeBlur = max(14, blurRadius + 14)

            ZStack {
                // Solid dark base scaled with cover visibility so nothing peeks through at the top or bottom.
                Color.black.opacity(coverAlpha * 0.96)

                // Full-bleed album cover covering edge-to-edge (including top notch and bottom login area).
                // opaque: true clamps edges inside SwiftUI's blur so outer borders never feather to black.
                Color.clear
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: blurRadius, opaque: true)
                            .saturation(1.06)
                            .contrast(1.04)
                            .opacity(coverAlpha)
                            .id(trackID)
                            .transition(.opacity)
                    }
                    .clipped()
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: trackID)

                // Extra fully blurred cover veil over the top notch strip and bottom login area.
                Color.clear
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: edgeBlur, opaque: true)
                            .saturation(1.02)
                            .opacity(coverAlpha)
                            .id(trackID)
                            .transition(.opacity)
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white.opacity(0.85), location: 0.09),
                                .init(color: .clear, location: 0.22),
                                .init(color: .clear, location: 0.72),
                                .init(color: .white.opacity(0.90), location: 0.86),
                                .init(color: .white, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipped()
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: trackID)

                // Soft dark atmospheric gradient keeps top notch and bottom area completely hidden and calm.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.36 * coverAlpha), location: 0.0),
                        .init(color: .clear, location: 0.16),
                        .init(color: .clear, location: 0.70),
                        .init(color: .black.opacity(0.52 * coverAlpha), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Soft glowing spotlight orb tinted from the album palette, drifting gently behind lyrics.
                // Scaled by coverAlpha so 0% Cover visibility clears the orb completely.
                if coverAlpha > 0.001 {
                    TimelineView(.animation(paused: reduceMotion || isPaused)) { timeline in
                        let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                        liquidOrb(size: size, time: t, colors: colors)
                    }
                    .opacity(coverAlpha)
                }

                // Gentle edge vignette keeps white lyrics crisp without hiding the album cover.
                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.44),
                        .init(color: .black.opacity(0.34 * coverAlpha), location: 1.0)
                    ],
                    center: .center,
                    startRadius: min(size.width, size.height) * 0.16,
                    endRadius: max(size.width, size.height) * 0.78
                )

                // Real-time clock runs on its own 1 s schedule so Reduce Motion pauses only the orb, never the time.
                clockLayer(height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func clockLayer(height: CGFloat) -> some View {
        let topPadding = max(42, height * 0.068)
        if isPaused {
            LockClockView(style: clockStyle, date: Date(), palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, topPadding)
        } else {
            let nextSecond = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate) + 1.01)
            TimelineView(.periodic(from: nextSecond, by: 1.0)) { timeline in
                LockClockView(style: clockStyle, date: timeline.date, palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, topPadding)
            }
        }
    }

    private func liquidOrb(size: CGSize, time t: Double, colors: [Color]) -> some View {
        let diameter = min(size.width, size.height) * 0.62
        let driftX = -size.width * 0.14 + sin(t * 0.34) * size.width * 0.10
        let driftY = -size.height * 0.08 + cos(t * 0.27) * size.height * 0.09
        return Circle()
            .fill(
                RadialGradient(
                    colors: [colors[0].opacity(0.50), colors[1].opacity(0.22), .clear],
                    center: .center,
                    startRadius: diameter * 0.06,
                    endRadius: diameter * 0.56
                )
            )
            .frame(width: diameter, height: diameter)
            .offset(x: driftX, y: driftY)
            .blur(radius: 20)
            .blendMode(.screen)
    }
}
