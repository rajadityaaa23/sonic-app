import SwiftUI

/// Small clickable circular Liquid Glass toggle button anchored at the bottom-right corner of the lock screen.
/// Displays the current song's sharp, high-detail album cover and toggles lyrics + blur + cover together.
struct BackdropToggleButton: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var artwork: ArtworkColorSync
    @ObservedObject var presence: OverlayPresence
    @Environment(\.flatGlass) private var flat

    private var isOn: Bool {
        !presence.lockScreenHidden
    }

    private var trackID: String {
        artwork.backdropTrack.map { "\($0.title)\u{0}\($0.artist)\u{0}\($0.duration)" } ?? ""
    }

    private var coverImage: NSImage? {
        artwork.rawBackdrop ?? artwork.blurredBackdrop
    }

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                if presence.lockScreenHidden {
                    presence.lockScreenHidden = false
                    if !settings.albumBackdrop { settings.albumBackdrop = true }
                } else {
                    presence.lockScreenHidden = true
                }
            }
        } label: {
            ZStack {
                if let image = coverImage {
                    Color.clear
                        .overlay {
                            Image(nsImage: image)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fill)
                                .saturation(isOn ? 1.05 : 0.35)
                                .opacity(isOn ? 1.0 : 0.52)
                                .id(trackID)
                                .transition(.opacity)
                        }
                        .clipShape(Circle())
                        .padding(flat ? 0 : 1.5)
                        .animation(.easeInOut(duration: 0.45), value: trackID)
                } else {
                    Image(systemName: isOn ? "photo.fill" : "photo")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(isOn ? 0.92 : 0.50))
                }
            }
            .frame(width: 44, height: 44)
            .modifier(ToggleGlassSurface(isOn: isOn, hasCover: coverImage != nil, flat: flat))
            .overlay(alignment: .bottomTrailing) {
                // Subtle corner badge only when turned off so the cover stays pure and detailed when on.
                if !isOn {
                    offBadge
                }
            }
            .contentShape(Circle())
            .shadow(color: .black.opacity(flat ? 0.42 : 0.28), radius: flat ? 10 : 8, y: 4)
        }
        .buttonStyle(.plain)
        .frame(width: 56, height: 56)
        .contentShape(Circle())
        .help(isOn ? "Hide lock-screen lyrics & album cover" : "Show lock-screen lyrics & album cover")
    }

    @ViewBuilder private var offBadge: some View {
        let icon = Image(systemName: "eye.slash.fill")
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 17, height: 17)
        if flat {
            icon
                .background(Circle().fill(Color.black.opacity(0.76)))
                .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 0.8))
                .offset(x: 1, y: 1)
        } else {
            icon
                .glassEffect(Glass.regular.tint(Color.black.opacity(0.45)), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.40), lineWidth: 0.75))
                .offset(x: 1, y: 1)
        }
    }
}

private struct ToggleGlassSurface: ViewModifier {
    let isOn: Bool
    let hasCover: Bool
    let flat: Bool

    func body(content: Content) -> some View {
        if flat {
            content
                .background {
                    if !hasCover {
                        Circle().fill(StudioPalette.card.opacity(0.90))
                    }
                }
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: isOn
                                    ? [.white.opacity(0.85), .white.opacity(0.28), .white.opacity(0.60)]
                                    : [.white.opacity(0.42), .white.opacity(0.14), .white.opacity(0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                )
        } else {
            content
                .glassEffect(Glass.regular.interactive(), in: Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: isOn
                                    ? [.white.opacity(0.45), .white.opacity(0.14), .white.opacity(0.28)]
                                    : [.white.opacity(0.24), .white.opacity(0.08), .white.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                )
        }
    }
}
