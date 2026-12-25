import AppKit
import SwiftUI

/// Pictures of the window without opening it:
///   Sonic --render-gallery <output.png> [view] [<width>x<height>]   the window or popover laid out offscreen
///   Sonic --render-tile "<style name>" <output.png>                 one shelf tile's still
/// Nothing is saved to the preferences; pass `-textScale '<real>1.5</real>'` and the like to try variants.
extension Diagnostics {
    static let galleryViews = [
        "effects", "appearance", "lockscreen", "players", "features", "settings", "menubar",
        "whatsnew", "onboarding", "onboarding-player", "onboarding-style", "onboarding-done",
        // Legacy aliases retained for scripts & self-checks
        "discover", "library", "typography", "connections", "youtube-guide", "youtubeguide", "setup",
        "none", "size", "font", "clock", "aesthetics", "spotify", "music", "youtube", "about", "shelf"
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
        let monitor = NowPlayingMonitor()
        let engine = LyricEngine(monitor: monitor, settings: settings)

        if view == "menubar" {
            return renderMenuBarPopover(to: path, settings: settings, engine: engine, monitor: monitor, size: requested)
        }

        let model = GalleryModel(
            settings: settings,
            engine: engine,
            monitor: monitor,
            playerLink: PlayerLink(),
            updater: (view == "settings" || view == "about") ? AppUpdater() : nil,
            onboarding: view.hasPrefix("onboarding"),
            watchPlayers: false,
            showsWhatsNew: false
        )
        defer { model.shutDown() }

        let routes: [String: StudioRoute] = [
            "effects": .effects, "discover": .effects, "library": .effects, "none": .effects, "size": .effects, "shelf": .effects,
            "appearance": .appearance, "typography": .appearance, "font": .appearance, "aesthetics": .appearance,
            "lockscreen": .lockScreen, "clock": .lockScreen,
            "players": .players, "connections": .players, "spotify": .players, "music": .players, "youtube": .players,
            "youtube-guide": .players, "youtubeguide": .players, "setup": .players,
            "features": .features,
            "settings": .settings, "about": .settings
        ]
        model.route = routes[view] ?? .effects
        if view == "library" { model.storeScope = .favourites }
        if view == "youtube-guide" || view == "youtubeguide" || view == "setup" {
            model.playersSection = .youtube
        }
        model.whatsNewOpen = view == "whatsnew"
        let onboardingSteps = ["onboarding-player": 1, "onboarding-style": 2, "onboarding-done": 3]
        (0..<(onboardingSteps[view] ?? 0)).forEach { _ in model.advanceOnboarding() }

        let size = requested ?? (view == "shelf" ? shelfSize : gallerySize)
        let root = AnyView(GalleryView(model: model))
        return renderOffscreenView(root, to: path, size: size, settle: settleSeconds)
    }

    @MainActor
    private static func renderMenuBarPopover(
        to path: String,
        settings: AppSettings,
        engine: LyricEngine,
        monitor: NowPlayingMonitor,
        size requested: CGSize?
    ) -> Bool {
        let artwork = ArtworkColorSync(monitor: monitor, settings: settings)
        let sleepTimer = SleepTimer(monitor: monitor, pauseAction: {})
        let popover = MenuBarPopoverView(
            settings: settings,
            engine: engine,
            monitor: monitor,
            artwork: artwork,
            sleepTimer: sleepTimer,
            updater: nil,
            isPlacementActive: false,
            onOpenRoute: { _ in },
            onTogglePlacement: {},
            onResetPlacement: {},
            onExportLRC: {},
            onCheckUpdates: {},
            onQuit: {}
        )
        let measureHosting = NSHostingView(rootView: AnyView(popover.environment(\.flatGlass, true)))
        measureHosting.safeAreaRegions = []
        let fitting = measureHosting.fittingSize
        let size = requested ?? CGSize(width: max(MenuBarPopoverView.width + 32, fitting.width + 32),
                                       height: max(320, fitting.height + 32))
        let framed = ZStack {
            StudioAmbientBackground()
            popover.padding(16)
        }
        return renderOffscreenView(AnyView(framed), to: path, size: size, settle: 0.4)
    }

    @MainActor
    private static func renderOffscreenView(_ root: AnyView, to path: String, size: CGSize, settle: TimeInterval) -> Bool {
        let hosting = NSHostingView(rootView: root.environment(\.flatGlass, true))
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView?.addSubview(hosting)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(settle))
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
