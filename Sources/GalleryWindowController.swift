import AppKit
import SwiftUI

/// Owns the Sonic Studio window. Rebuilds its SwiftUI content and model per open session so a closed
/// window releases previews and stills cleanly, while reporting active display presence to `AppDelegate`.
final class GalleryWindowController: NSObject, NSWindowDelegate {
    private enum Metrics {
        static let size = NSSize(width: 1200, height: 760)
        static let minSize = NSSize(width: 960, height: 640)
        static let autosaveName = "SonicStudio"
    }

    private let makeModel: () -> GalleryModel
    private var window: NSWindow?
    private var model: GalleryModel?
    private var lastDisplay: UInt32?

    /// Called when the display the window is being used on changes (including to or from "none").
    var onPresenceChange: () -> Void = {}
    /// Pushed in by the lock monitor: nothing in the window animates behind the lock screen.
    var locked = false { didSet { if locked != oldValue { refreshPresence() } } }

    init(makeModel: @escaping () -> GalleryModel) {
        self.makeModel = makeModel
        super.init()
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(appActivityChanged), name: name, object: nil)
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// The display the window is in use on: nil unless Sonic is the active app and the window can
    /// really be seen (an open window on another Space, or fully covered, is not in use).
    var display: UInt32? {
        guard let window, NSApp.isActive, Self.isInView(window) else { return nil }
        return window.screen.flatMap(OverlayController.displayID(of:))
    }

    private static func isInView(_ window: NSWindow) -> Bool {
        window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if model == nil { installContent(in: window) }
        NSApp.setActivationPolicy(.regular)
        if window.isMiniaturized { window.deminiaturize(nil) }
        DispatchQueue.main.async { [weak self] in
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            self?.refreshPresence()
        }
    }

    func show(route: StudioRoute) {
        show()
        model?.navigate(to: route)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Metrics.size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Sonic"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = StudioPalette.canvasNS
        window.isOpaque = false
        window.isMovableByWindowBackground = true
        window.minSize = Metrics.minSize
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.delegate = self
        window.center()
        window.setFrameAutosaveName(Metrics.autosaveName)
        return window
    }

    private func installContent(in window: NSWindow) {
        let model = makeModel()
        self.model = model
        let hosting = NSHostingView(rootView: GalleryView(model: model))
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        let container = NSView(frame: window.contentLayoutRect)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        window.contentView = container
    }

    // MARK: Presence

    func refreshPresence() {
        let inView = window.map(Self.isInView) ?? false
        let suspended = !inView || locked || !NSApp.isActive
        if let model, model.suspended != suspended { model.suspended = suspended }
        let display = self.display
        guard display != lastDisplay else { return }
        lastDisplay = display
        onPresenceChange()
    }

    @objc private func appActivityChanged() { refreshPresence() }

    func windowDidChangeOcclusionState(_ notification: Notification) { refreshPresence() }
    func windowDidChangeScreen(_ notification: Notification) { refreshPresence() }
    func windowDidMiniaturize(_ notification: Notification) { refreshPresence() }
    func windowDidDeminiaturize(_ notification: Notification) { refreshPresence() }

    func windowWillClose(_ notification: Notification) {
        model?.shutDown()
        model = nil
        window?.contentView = NSView()
        DispatchQueue.main.async { [weak self] in
            if self?.model == nil { NSApp.setActivationPolicy(.accessory) }
            self?.refreshPresence()
        }
    }
}
