import SwiftUI

/// Small clickable circular toggle button anchored at the bottom-right corner of the lock screen.
/// Displays the current song's sharp, high-detail album cover and toggles lyrics + blur + cover together.
struct BackdropToggleButton: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var artwork: ArtworkColorSync
    @ObservedObject var presence: OverlayPresence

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
                        .animation(.easeInOut(duration: 0.45), value: trackID)
                } else {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Image(systemName: isOn ? "photo.fill" : "photo")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(isOn ? 0.92 : 0.50))
                        }
                }

                // Delicate glass rim highlights the circle cleanly against any wallpaper or cover.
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

                // Subtle corner badge only when turned off so the cover stays pure and detailed when on.
                if !isOn {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(Color.black.opacity(0.72)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .offset(x: 1, y: 1)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .shadow(color: .black.opacity(0.42), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .frame(width: 56, height: 56)
        .help(isOn ? "Hide lock-screen lyrics & album cover" : "Show lock-screen lyrics & album cover")
    }
}
