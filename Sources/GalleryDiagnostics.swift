import AppKit
import SwiftUI

/// Pictures of the window without opening it:
///   Sonic --render-gallery <output.png> [view] [<width>x<height>]   the window laid out offscreen
///   Sonic --render-tile "<style name>" <output.png>                 one shelf tile's still
/// Nothing is saved to the preferences; pass `-textScale '<real>1.5</real>'` and the like to try variants.
/// Known limit: the window picture is taken from its layers, which cannot draw 3D transforms, so in the
/// hero the tilted words of Ship, Visual and the Fisheye styles land in the wrong place (try
/// `-lyricStyle Branches`). Tiles are drawn by SwiftUI itself and are exact.
extension Diagnostics {
    static let galleryViews = [
        "discover", "library", "lockscreen", "typography", "connections", "youtube-guide", "settings",
        "whatsnew", "onboarding", "onboarding-player", "onboarding-style", "onboarding-done",
        // Legacy aliases retained for scripts & self-checks
        "none", "size", "font", "clock", "aesthetics", "spotify", "music", "youtube", "youtubeguide", "setup", "about", "shelf"
    ]
    static let gallerySize = CGSize(width: 1200, height: 760)
    /// Tall enough to show more catalog rows when rendering `shelf`.
    private static let shelfSize = CGSize(width: 1200, height: 1120)
    /// Time for the stills to render one by one and for word pictures to come back.
    private static let settleSeconds = 5.35
    private static let wordPictureSeconds = 1.5

    @MainActor
    static func renderGallery(to path: String, showing view: String, size requested: CGSize?) -> Bool {
        _ = NSApplication.shared
        let settings = AppSettings.shared
        // Neither the monitor nor the link is started, so nothing polls a player.
        let monitor = NowPlayingMonitor()
        let model = GalleryModel(settings: settings, engine: LyricEngine(monitor: monitor, settings: settings), monitor: monitor,
                                 playerLink: PlayerLink(),
                                 updater: (view == "settings" || view == "about") ? AppUpdater() : nil,
                                 onboarding: view.hasPrefix("onboarding"), watchPlayers: false,
                                 showsWhatsNew: false)
        defer { model.shutDown() }

        let routes: [String: StudioRoute] = [
            "discover": .discover, "none": .discover, "size": .discover, "shelf": .discover,
            "library": .library,
            "lockscreen": .lockScreen, "clock": .lockScreen,
            "typography": .typography, "font": .typography, "aesthetics": .typography,
            "connections": .connections, "spotify": .connections, "music": .connections, "youtube": .connections,
            "youtube-guide": .youtubeGuide, "youtubeguide": .youtubeGuide, "setup": .youtubeGuide,
            "settings": .settings, "about": .settings
        ]
        model.route = routes[view] ?? .discover
        model.whatsNewOpen = view == "whatsnew"
        let onboardingSteps = ["onboarding-player": 1, "onboarding-style": 2, "onboarding-done": 3]
        (0..<(onboardingSteps[view] ?? 0)).forEach { _ in model.advanceOnboarding() }

        let size = requested ?? (view == "shelf" ? shelfSize : gallerySize)
        let root = AnyView(GalleryView(model: model))
        let hosting = NSHostingView(rootView: root.environment(\.flatGlass, true))
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        // Never ordered in: the window only gives the view an appearance and a layout pass. The view is a
        // subview, not the content view, so a render taller than the screen is not squeezed to fit it.
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView?.addSubview(hosting)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(settleSeconds))
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            print("could not make a bitmap for the window")
            return false
        }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        return writePNG(bitmap, to: path)
    }

    @MainActor
    static func renderTile(style: LyricStyle, to path: String) -> Bool {
        WordVisuals.shared.prepare(words: DemoTrack.lyrics.words.map(\.text))
        RunLoop.main.run(until: Date().addingTimeInterval(wordPictureSeconds))
        guard let image = StyleStills.render(style, settings: AppSettings.shared) else {
            print("could not render the \(style.rawValue) tile")
            return false
        }
        return writePNG(NSBitmapImageRep(cgImage: image), to: path)
    }

    /// "1180x740" → a size; nil for anything else.
    static func size(from text: String) -> CGSize? {
        let parts = text.lowercased().split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2, parts.allSatisfy({ $0 >= 1 }) else { return nil }
        return CGSize(width: parts[0], height: parts[1])
    }

    private static func writePNG(_ bitmap: NSBitmapImageRep, to path: String) -> Bool {
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            print("could not encode \(path) as PNG")
            return false
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            return true
        } catch {
            print("could not write \(path): \(error.localizedDescription)")
            return false
        }
    }
}
