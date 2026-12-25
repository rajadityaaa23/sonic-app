import AppKit
import SwiftUI

// Draws the README banner and the GitHub social preview using Sonic's frosted-S identity palette:
// Obsidian (#0B0B14), Indigo Night (#17162A), Aurora Plum (#4A2B52), Frosted Mist (#E8EAF2),
// Coral Pulse (#FF5F5E), and Amber Wave (#FFB36B).
//
// Run from the repository root after rendering the style frames:
//   swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 design/banner/banner.swift -o /tmp/sonic-banner
//   /tmp/sonic-banner
// Writes assets/banner.png (1600x640, rounded corners) and assets/social-preview.png (1280x640, full bleed).

func hex(_ value: UInt32, alpha: Double = 1.0) -> Color {
    Color(.sRGB,
          red: Double(value >> 16 & 0xFF) / 255,
          green: Double(value >> 8 & 0xFF) / 255,
          blue: Double(value & 0xFF) / 255,
          opacity: alpha)
}

enum Palette {
    static let obsidian = hex(0x0B0B14)
    static let indigoNight = hex(0x17162A)
    static let deepIndigo = hex(0x231B3E)
    static let auroraPlum = hex(0x4A2B52)
    static let frosted = hex(0xE8EAF2)
    static let slate = hex(0x9B9AB8)
    static let coral = hex(0xFF5F5E)
    static let amber = hex(0xFFB36B)
}

/// Four curated style frames for the hero showcase strip: caption, asset path, horizontal focus (0...1).
let frames: [(caption: String, category: String, path: String, centre: CGFloat)] = [
    ("Messages", "Phone screens", "assets/style-messages.png", 0.50),
    ("Map", "Phone screens", "assets/style-map.png", 0.50),
    ("Departure Board", "Motion scenes", "assets/style-departureboard.png", 0.50),
    ("Notifications", "Phone screens", "assets/style-notifications.png", 0.50),
]
let logoPath = "Resources/SonicLogo_1024.png"

func loadImage(_ path: String) -> NSImage {
    guard let image = NSImage(contentsOfFile: path) else {
        print("missing \(path): run from the repository root after rendering the frames")
        exit(1)
    }
    return image
}

struct Layout {
    let width: CGFloat, height: CGFloat
    let margin: CGFloat, logo: CGFloat, title: CGFloat, tagline: CGFloat
    let frameGap: CGFloat, frameAspect: CGFloat, corner: CGFloat
    let compact: Bool

    var frameWidth: CGFloat { (width - 2 * margin - CGFloat(frames.count - 1) * frameGap) / CGFloat(frames.count) }
    var frameHeight: CGFloat { frameWidth / frameAspect }

    static let banner = Layout(
        width: 1600, height: 640, margin: 60, logo: 176, title: 92, tagline: 24,
        frameGap: 22, frameAspect: 1.48, corner: 28, compact: false
    )
    static let social = Layout(
        width: 1280, height: 640, margin: 48, logo: 160, title: 82, tagline: 21,
        frameGap: 18, frameAspect: 1.18, corner: 0, compact: true
    )
}

/// Glowing sine-wave pulse echoing the bottom stroke of the Sonic app icon.
struct WaveformLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let midY = rect.midY
        let steps = 160
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let x = rect.minX + CGFloat(t) * rect.width
            // Envelope peaks near the center-left like the logo's heartbeat pulse.
            let envelope = pow(sin(t * .pi), 1.4)
            let wave = sin(t * .pi * 8.0) * 0.65 + sin(t * .pi * 16.0) * 0.35
            let y = midY - CGFloat(wave * envelope) * rect.height * 0.44
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}

struct Pill: View {
    let text: String
    let accent: Color?
    let compact: Bool

    var body: some View {
        HStack(spacing: 7) {
            if let accent {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                    .shadow(color: accent.opacity(0.8), radius: 4)
            }
            Text(text)
                .font(.system(size: compact ? 13 : 14, weight: .semibold))
                .foregroundStyle(Palette.frosted.opacity(0.92))
        }
        .padding(.horizontal, compact ? 11 : 13)
        .padding(.vertical, compact ? 6 : 7)
        .background(
            Capsule()
                .fill(Palette.indigoNight.opacity(0.75))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Palette.frosted.opacity(0.22), Palette.frosted.opacity(0.06)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
    }
}

struct Banner: View {
    let layout: Layout
    let logo: NSImage
    let shots: [(caption: String, category: String, image: NSImage, centre: CGFloat)]

    var body: some View {
        ZStack {
            // Obsidian base with foggy aurora blooms sampled from the Sonic logo.
            Palette.obsidian
            auroraBackground

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: layout.compact ? 22 : 28) {
                    // Subtle frosted halo behind the app icon.
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Palette.auroraPlum.opacity(0.55), Palette.coral.opacity(0.18), .clear],
                                    center: .center, startRadius: 12, endRadius: layout.logo * 0.65
                                )
                            )
                            .frame(width: layout.logo * 1.25, height: layout.logo * 1.25)
                            .blur(radius: 16)
                        Image(nsImage: logo)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: layout.logo, height: layout.logo)
                            .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
                    }
                    .frame(width: layout.logo * 0.92, height: layout.logo * 0.92)

                    VStack(alignment: .leading, spacing: layout.compact ? 10 : 12) {
                        HStack(alignment: .bottom, spacing: 18) {
                            Text("Sonic")
                                .font(.system(size: layout.title, weight: .bold, design: .default))
                                .tracking(-2.4)
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [.white, Palette.frosted.opacity(0.82)],
                                        startPoint: .top, endPoint: .bottom
                                    )
                                )
                            WaveformLine()
                                .stroke(
                                    LinearGradient(
                                        colors: [Palette.coral.opacity(0.1), Palette.coral, Palette.amber, Palette.amber.opacity(0.1)],
                                        startPoint: .leading, endPoint: .trailing
                                    ),
                                    style: StrokeStyle(lineWidth: layout.compact ? 3 : 3.5, lineCap: .round, lineJoin: .round)
                                )
                                .frame(width: layout.compact ? 120 : 180, height: layout.compact ? 36 : 44)
                                .shadow(color: Palette.coral.opacity(0.65), radius: 10, y: 2)
                                .padding(.bottom, layout.compact ? 12 : 16)
                        }

                        Text("Time-synced lyrics, word by word, on your desktop and lock screen.")
                            .font(.system(size: layout.tagline, weight: .medium))
                            .foregroundStyle(Palette.frosted.opacity(0.82))

                        HStack(spacing: 10) {
                            Pill(text: "Free & Open Source", accent: Palette.coral, compact: layout.compact)
                            Pill(text: "Inspired by Needle", accent: Palette.amber, compact: layout.compact)
                            Pill(text: "24 Styles", accent: nil, compact: layout.compact)
                            Pill(text: "macOS & Windows", accent: nil, compact: layout.compact)
                        }
                        .padding(.top, 2)
                    }

                    Spacer(minLength: 0)
                }

                Spacer(minLength: 0)

                // Hairline aurora divider separating hero from showcase strip.
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Palette.frosted.opacity(0.16), Palette.coral.opacity(0.28), Palette.amber.opacity(0.18), .clear],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(height: 1)
                    .padding(.bottom, layout.compact ? 22 : 24)

                HStack(spacing: layout.frameGap) {
                    ForEach(shots.indices, id: \.self) { index in frame(shots[index]) }
                }
            }
            .padding(.horizontal, layout.margin)
            .padding(.top, layout.compact ? 42 : 46)
            .padding(.bottom, layout.compact ? 40 : 44)
        }
        .frame(width: layout.width, height: layout.height)
        .clipShape(RoundedRectangle(cornerRadius: layout.corner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: layout.corner, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Palette.frosted.opacity(0.18), Palette.auroraPlum.opacity(0.32), Palette.amber.opacity(0.18)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: layout.corner > 0 ? 1.5 : 0
                )
        )
    }

    private var auroraBackground: some View {
        ZStack {
            // Top-left deep indigo glow behind the logo.
            RadialGradient(
                colors: [Palette.deepIndigo.opacity(0.95), .clear],
                center: UnitPoint(x: 0.14, y: 0.22),
                startRadius: 20, endRadius: layout.width * 0.42
            )
            // Center-right plum aurora haze.
            RadialGradient(
                colors: [Palette.auroraPlum.opacity(0.50), .clear],
                center: UnitPoint(x: 0.72, y: 0.18),
                startRadius: 20, endRadius: layout.width * 0.45
            )
            // Subtle coral pulse glow on the lower-left edge.
            RadialGradient(
                colors: [Palette.coral.opacity(0.16), .clear],
                center: UnitPoint(x: 0.18, y: 0.88),
                startRadius: 10, endRadius: layout.width * 0.34
            )
            // Warm amber glow on the lower-right edge.
            RadialGradient(
                colors: [Palette.amber.opacity(0.14), .clear],
                center: UnitPoint(x: 0.88, y: 0.86),
                startRadius: 10, endRadius: layout.width * 0.38
            )
        }
    }

    /// One style frame, cropped to its focal band inside a frosted-glass bezel.
    private func frame(_ shot: (caption: String, category: String, image: NSImage, centre: CGFloat)) -> some View {
        let scale = layout.frameHeight / shot.image.size.height
        let drawnWidth = shot.image.size.width * scale
        let left = min(max(shot.centre * drawnWidth - layout.frameWidth / 2, 0), max(0, drawnWidth - layout.frameWidth))
        return VStack(alignment: .leading, spacing: 8) {
            Image(nsImage: shot.image)
                .resizable()
                .interpolation(.high)
                .frame(width: drawnWidth, height: layout.frameHeight)
                .offset(x: -left)
                .frame(width: layout.frameWidth, height: layout.frameHeight, alignment: .topLeading)
                .background(Palette.indigoNight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Palette.frosted.opacity(0.24), Palette.frosted.opacity(0.08)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

            HStack(spacing: 6) {
                Text(shot.caption)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.frosted.opacity(0.92))
                Text("·")
                    .foregroundStyle(Palette.slate.opacity(0.5))
                Text(shot.category)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.slate)
            }
            .padding(.leading, 2)
        }
    }
}

@MainActor
func write(_ layout: Layout, to path: String, logo: NSImage, shots: [(caption: String, category: String, image: NSImage, centre: CGFloat)]) {
    let renderer = ImageRenderer(content: Banner(layout: layout, logo: logo, shots: shots).environment(\.colorScheme, .dark))
    renderer.scale = 1
    guard let image = renderer.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        print("could not render \(path)")
        exit(1)
    }
    guard image.width == Int(layout.width), image.height == Int(layout.height) else {
        print("\(path) came out \(image.width)x\(image.height), expected \(Int(layout.width))x\(Int(layout.height))")
        exit(1)
    }
    do {
        try png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) (\(image.width)x\(image.height))")
    } catch {
        print("could not write \(path): \(error.localizedDescription)")
        exit(1)
    }
}

MainActor.assumeIsolated {
    let logo = loadImage(logoPath)
    let shots = frames.map { (caption: $0.caption, category: $0.category, image: loadImage($0.path), centre: $0.centre) }
    write(.banner, to: "assets/banner.png", logo: logo, shots: shots)
    write(.social, to: "assets/social-preview.png", logo: logo, shots: shots)
}
