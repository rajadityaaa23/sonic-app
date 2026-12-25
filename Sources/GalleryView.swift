import SwiftUI

/// Root Sonic Studio window view: presents onboarding on first launch, otherwise the Liquid Glass
/// 6-route Studio shell (`StudioShellView`), with the `WhatsNewCard` modal overlay and Esc key handling.
struct GalleryView: View {
    @ObservedObject var model: GalleryModel

    var body: some View {
        GeometryReader { geometry in
            let calm = model.settings.reduceMotion
            Group {
                if model.onboarding {
                    OnboardingView(model: model, settings: model.settings, stills: model.stills)
                        .transition(.opacity)
                } else {
                    StudioShellView(model: model, settings: model.settings)
                        .transition(.opacity)
                        .disabled(model.whatsNewOpen)
                        .overlay { whatsNew(in: geometry.size, calm: calm) }
                        .onAppear { model.presentWhatsNew() }
                }
            }
        }
        .background(StudioPalette.canvas)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.25), value: model.onboarding)
        .background(escapeKey)
    }

    @ViewBuilder private func whatsNew(in size: CGSize, calm: Bool) -> some View {
        if model.whatsNewOpen {
            ZStack {
                Color.black.opacity(0.62)
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .transition(.opacity)
                WhatsNewCard(model: model, maxHeight: size.height - 2 * WhatsNewCard.margin)
                    .transition(calm ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
            }
            .frame(width: size.width, height: size.height)
        }
    }

    /// Esc dismisses What's New or clears an active store search filter.
    private var escapeKey: some View {
        Button("Dismiss") {
            if model.whatsNewOpen {
                model.dismissWhatsNew()
            } else if !model.searchQuery.isEmpty {
                model.searchQuery = ""
            }
        }
        .keyboardShortcut(.cancelAction)
        .disabled(!model.whatsNewOpen && model.searchQuery.isEmpty)
        .opacity(0)
        .accessibilityHidden(true)
    }
}
