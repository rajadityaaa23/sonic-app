import AppKit
import SwiftUI

// Draws the background of the install window that opens with the Sonic disk image:
// Sonic.app on the left, a coral-to-amber arrow in the centre, Applications on the right.
// Finder places the two icons over the marked spots and draws their labels in dark text,
// so the canvas stays bright, airy, and frosted with subtle indigo/plum/coral/amber depth.
//
// Run from the repository root:
//   swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 design/dmg/dmg_background.swift -o /tmp/sonic-dmg-bg
//   /tmp/sonic-dmg-bg && tiffutil -cathidpicheck /tmp/dmg-bg.png /tmp/dmg-bg@2x.png -out Resources/DMGBackground.tiff
// scripts/release.sh uses the same window size and icon spots.

let size = CGSize(width: 640, height: 400)
let iconCentreY: CGFloat = 186
let appX: CGFloat = 170, applicationsX: CGFloat = 470

func hex(_ value: UInt32, alpha: Double = 1.0) -> Color {
    Color(.sRGB,
          red: Double(value >> 16 & 0xFF) / 255,
          green: Double(value >> 8 & 0xFF) / 255,
          blue: Double(value & 0xFF) / 255,
          opacity: alpha)
}

enum Palette {
    static let baseTop = hex(0xF6F7FB)
    static let baseBottom = hex(0xECEBF5)
    static let indigoTint = hex(0x3D3566)
    static let plumGlow = hex(0x8D5A97)
    static let coral = hex(0xFF5F5E)
    static let amber = hex(0xFFB36B)
    static let ink = hex(0x16162A)
}

struct Background: View {
    var body: some View {
        ZStack {
            // Soft frosted pearl base.
            LinearGradient(
                colors: [Palette.baseTop, Palette.baseBottom],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            // Subtle atmospheric blooms echoing the Sonic logo palette without sacrificing Finder label contrast.
            RadialGradient(
                colors: [Palette.plumGlow.opacity(0.14), .clear],
                center: UnitPoint(x: 0.16, y: 0.18),
                startRadius: 10, endRadius: 280
            )
            RadialGradient(
                colors: [Palette.coral.opacity(0.10), .clear],
                center: UnitPoint(x: 0.82, y: 0.24),
                startRadius: 10, endRadius: 250
            )
            RadialGradient(
                colors: [Palette.amber.opacity(0.12), .clear],
                center: UnitPoint(x: 0.50, y: 0.94),
                startRadius: 10, endRadius: 280
            )

            // Frosted landing ring accents subtly marking the two icon drop zones.
            Circle()
                .strokeBorder(Palette.indigoTint.opacity(0.08), lineWidth: 1.5)
                .frame(width: 146, height: 146)
                .position(x: appX, y: iconCentreY)

            Circle()
                .strokeBorder(Palette.indigoTint.opacity(0.08), lineWidth: 1.5)
                .frame(width: 146, height: 146)
                .position(x: applicationsX, y: iconCentreY)

            // Glowing coral-to-amber transfer arrow.
            arrow.position(x: (appX + applicationsX) / 2, y: iconCentreY)

            // Title & instructions.
            Text("Install Sonic")
                .font(.system(size: 16, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Palette.ink.opacity(0.88))
                .position(x: size.width / 2, y: 44)

            HStack(spacing: 8) {
                Circle()
                    .fill(LinearGradient(colors: [Palette.coral, Palette.amber], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 7, height: 7)
                Text("Drag Sonic into Applications to get started")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.ink.opacity(0.68))
            }
            .position(x: size.width / 2, y: 334)
        }
        .frame(width: size.width, height: size.height)
    }

    private var arrow: some View {
        HStack(spacing: -2) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Palette.indigoTint.opacity(0.20), Palette.coral.opacity(0.85), Palette.amber],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .frame(width: 96, height: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Palette.coral)
        }
        .shadow(color: Palette.coral.opacity(0.22), radius: 8, y: 2)
    }
}

MainActor.assumeIsolated {
    for (scale, suffix) in [(1.0, ""), (2.0, "@2x")] {
        let renderer = ImageRenderer(content: Background())
        renderer.scale = scale
        guard let image = renderer.cgImage else { fatalError("could not draw the background") }
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try! png.write(to: URL(fileURLWithPath: "/tmp/dmg-bg\(suffix).png"))
    }
}
print("wrote /tmp/dmg-bg.png and /tmp/dmg-bg@2x.png")
