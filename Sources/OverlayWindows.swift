import AppKit
import SwiftUI

/// The private window-server space that sits above the lock screen. Undocumented API: every call is
/// looked up at runtime, and the overlay simply stays below the lock screen if a symbol is missing.
final class LockScreenSpace {
    // kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock
    private static let lockScreenLevel: Int32 = 400
    private static let moveWindowFlags: Int32 = 7
    private(set) static var isAvailable = false

    // The functions are undocumented, so there is no header to check these signatures against.
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let showSpaces: ShowSpaces
    private let addWindows: AddWindows

    init?() {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let mainConnection = dlsym(skyLight, "SLSMainConnectionID"),
              let spaceCreate = dlsym(skyLight, "SLSSpaceCreate"),
              let spaceSetLevel = dlsym(skyLight, "SLSSpaceSetAbsoluteLevel"),
              let showSpaces = dlsym(skyLight, "SLSShowSpaces"),
              let addWindows = dlsym(skyLight, "SLSSpaceAddWindowsAndRemoveFromSpaces") else {
            log("lock screen: SkyLight symbols unavailable; falling back to desktop overlay only")
            Self.isAvailable = false
            return nil
        }
        connection = unsafeBitCast(mainConnection, to: MainConnection.self)()
        space = unsafeBitCast(spaceCreate, to: SpaceCreate.self)(connection, 1, 0)
        guard space != 0 else {
            log("lock screen: SLSSpaceCreate returned 0; falling back to desktop overlay only")
            Self.isAvailable = false
            return nil
        }
        _ = unsafeBitCast(spaceSetLevel, to: SpaceSetLevel.self)(connection, space, Self.lockScreenLevel)
        self.showSpaces = unsafeBitCast(showSpaces, to: ShowSpaces.self)
        self.addWindows = unsafeBitCast(addWindows, to: AddWindows.self)
        Self.isAvailable = true
    }

    func adopt(_ window: NSWindow) {
        _ = showSpaces(connection, [space] as CFArray)
        _ = addWindows(connection, space, [window.windowNumber] as CFArray, Self.moveWindowFlags)
    }
}

/// Single source of truth for overlay window visibility, fullscreen backdrop gating,
/// content opacity, and screen-awake behavior. Covered by SelfCheck.swift.
enum OverlayRules {
    /// Whether the overlay window should be ordered front on a display.
    /// When unlocked, `ambientFullscreen` never overrides `showWhenUnlocked == false`.
    static func shouldShowWindow(
        locked: Bool,
        showWhenUnlocked: Bool,
        yielding: Bool
    ) -> Bool {
        if locked { return true }
        return showWhenUnlocked && !yielding
    }

    /// Whether the full-bleed water-animated album cover backdrop should render.
    /// When unlocked, requires BOTH `showWhenUnlocked` AND `ambientFullscreen`.
    static func shouldShowFullscreenBackdrop(
        locked: Bool,
        showWhenUnlocked: Bool,
        albumBackdrop: Bool,
        ambientFullscreen: Bool
    ) -> Bool {
        if locked { return albumBackdrop }
        return showWhenUnlocked && ambientFullscreen
    }

    /// Whether the overlay content opacity is 0 (hidden).
    static func isContentHidden(
        locked: Bool,
        idle: Bool,
        lockScreenHidden: Bool,
        showWhenUnlocked: Bool,
        ambientFullscreen: Bool,
        hideInFullscreen: Bool,
        fullscreenAppActive: Bool
    ) -> Bool {
        if idle { return true }
        if locked { return lockScreenHidden }
        if !showWhenUnlocked { return true }
        if !ambientFullscreen && hideInFullscreen && fullscreenAppActive { return true }
        return false
    }

    /// Whether the display should be prevented from sleeping while music plays.
    static func shouldKeepScreenAwake(
        playing: Bool,
        keepScreenAwake: Bool,
        locked: Bool,
        showWhenUnlocked: Bool
    ) -> Bool {
        playing && keepScreenAwake && (locked || showWhenUnlocked)
    }

    /// Whether playback visuals justify keeping the TimelineView animation running.
    static func hasPlaybackVisual(
        hasTrack: Bool,
        locked: Bool,
        showWhenUnlocked: Bool,
        albumBackdrop: Bool,
        ambientFullscreen: Bool,
        extraTrackBadge: Bool,
        extraProgressBar: Bool
    ) -> Bool {
        guard hasTrack else { return false }
        let backdrop = shouldShowFullscreenBackdrop(
            locked: locked,
            showWhenUnlocked: showWhenUnlocked,
            albumBackdrop: albumBackdrop,
            ambientFullscreen: ambientFullscreen
        )
        return extraTrackBadge || extraProgressBar || backdrop
    }
}

/// One transparent, click-through, full-screen lyrics window per enabled display.
final class OverlayController {
    /// Just under the very top, so lyrics show over other apps and, through `LockScreenSpace`, the lock screen.
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)) - 2)

    private let settings: AppSettings
    private let makeContent: (UInt32) -> AnyView
    private let makeToggleContent: (() -> AnyView)?
    private let makeBadgeContent: (() -> AnyView)?
    private let lockScreenSpace = LockScreenSpace()
    private var windows: [UInt32: NSWindow] = [:]
    private var toggleWindows: [UInt32: NSWindow] = [:]
    private var badgeWindows: [UInt32: NSWindow] = [:]
    /// The display whose overlay steps aside while the Sonic window is in use on it.
    var yieldingDisplay: UInt32?
    /// True when playback has paused/stopped past the grace delay, so interactive lock-screen controls hide.
    var isIdle = false
    /// Whether the interactive bottom-left player window should currently be shown.
    var showBadgeWindow = false

    static func shouldShowToggle(locked: Bool, idle: Bool, yielding: Bool) -> Bool {
        locked && !idle && !yielding
    }

    init(settings: AppSettings,
         makeContent: @escaping (UInt32) -> AnyView,
         makeToggleContent: (() -> AnyView)? = nil,
         makeBadgeContent: (() -> AnyView)? = nil) {
        self.settings = settings
        self.makeContent = makeContent
        self.makeToggleContent = makeToggleContent
        self.makeBadgeContent = makeBadgeContent
        if lockScreenSpace == nil { log("lock screen: private window-server calls unavailable, overlay will only show when unlocked") }
    }

    static func displayID(of screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// Creates, removes and re-frames windows to match the connected, enabled displays.
    func rebuild(locked: Bool) {
        let wanted = NSScreen.screens.reduce(into: [UInt32: NSScreen]()) { wanted, screen in
            if let id = Self.displayID(of: screen), !settings.disabledDisplays.contains(id) { wanted[id] = screen }
        }
        for (id, window) in windows where wanted[id] == nil {
            window.orderOut(nil)
            windows[id] = nil
        }
        for (id, window) in toggleWindows where wanted[id] == nil {
            window.orderOut(nil)
            toggleWindows[id] = nil
        }
        for (id, window) in badgeWindows where wanted[id] == nil {
            window.orderOut(nil)
            badgeWindows[id] = nil
        }
        for (id, screen) in wanted {
            if let window = windows[id] {
                window.setFrame(screen.frame, display: true)
            } else {
                windows[id] = makeWindow(on: screen, id: id)
                log("overlay created for display \(id) (\(screen.localizedName))")
            }
            if let makeToggleContent {
                let frame = toggleFrame(on: screen)
                if let toggle = toggleWindows[id] {
                    toggle.setFrame(frame, display: true)
                } else {
                    toggleWindows[id] = makeToggleWindow(on: screen, frame: frame, content: makeToggleContent())
                }
            }
            if let makeBadgeContent {
                let frame = badgeFrame(on: screen)
                if let badge = badgeWindows[id] {
                    badge.setFrame(frame, display: true)
                } else {
                    badgeWindows[id] = makeToggleWindow(on: screen, frame: frame, content: makeBadgeContent())
                }
            }
        }
        applyVisibility(locked: locked)
    }

    /// Puts `window` in the lyrics' own window-server layer, the one above the lock screen. Nothing outside that layer
    /// can sit in front of the lyrics, whatever its window level, so the Drag Position card joins it.
    func raiseAboveLyrics(_ window: NSWindow) {
        lockScreenSpace?.adopt(window)
        window.orderFrontRegardless()
    }

    /// Slides every lyrics window by `share` of its own display (from the top left), or puts them back with nil. Used
    /// while the Drag Position card is held: moving a window is free, redrawing the style at every step is not.
    func slide(by share: CGPoint?) {
        // One transaction, with the lyrics redrawn at their saved spot first, so putting a window back shows no jump.
        CATransaction.begin()
        defer { CATransaction.commit() }
        for screen in NSScreen.screens {
            guard let id = Self.displayID(of: screen), let window = windows[id] else { continue }
            let frame = screen.frame
            guard let share else {
                window.contentView?.layoutSubtreeIfNeeded()
                window.setFrame(frame, display: true)
                continue
            }
            window.setFrameOrigin(NSPoint(x: frame.minX + share.x * frame.width, y: frame.minY - share.y * frame.height))
        }
    }

    func applyVisibility(locked: Bool) {
        for (id, window) in windows {
            let visible = OverlayRules.shouldShowWindow(
                locked: locked,
                showWhenUnlocked: settings.showWhenUnlocked,
                yielding: id == yieldingDisplay
            )
            guard visible else {
                window.orderOut(nil)
                toggleWindows[id]?.orderOut(nil)
                badgeWindows[id]?.orderOut(nil)
                continue
            }
            lockScreenSpace?.adopt(window)
            window.orderFrontRegardless()
            // The circular bottom-right album-cover toggle button is shown on the lock screen only while active.
            if let toggle = toggleWindows[id] {
                if Self.shouldShowToggle(locked: locked, idle: isIdle, yielding: id == yieldingDisplay) {
                    lockScreenSpace?.adopt(toggle)
                    toggle.orderFrontRegardless()
                } else {
                    toggle.orderOut(nil)
                }
            }
            // The interactive bottom-left player card (with seek slider) stays clickable without making the overlay block clicks.
            if let badge = badgeWindows[id] {
                if showBadgeWindow && !isIdle && id != yieldingDisplay {
                    lockScreenSpace?.adopt(badge)
                    badge.orderFrontRegardless()
                } else {
                    badge.orderOut(nil)
                }
            }
        }
    }

    private func badgeFrame(on screen: NSScreen) -> NSRect {
        let width: CGFloat = 350
        let height: CGFloat = 132
        let marginX: CGFloat = 12
        let marginY: CGFloat = 10
        return NSRect(x: screen.frame.minX + marginX, y: screen.frame.minY + marginY, width: width, height: height)
    }

    private func toggleFrame(on screen: NSScreen) -> NSRect {
        let size: CGFloat = 56
        let margin: CGFloat = 24
        return NSRect(x: screen.frame.maxX - size - margin, y: screen.frame.minY + margin, width: size, height: size)
    }

    private func makeToggleWindow(on screen: NSScreen, frame: NSRect, content: AnyView) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.canBecomeVisibleWithoutLogin = true
        window.level = NSWindow.Level(rawValue: Self.level.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.contentView = FirstClickHostingView(rootView: content)
        window.setFrame(frame, display: true)
        return window
    }

    private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private func makeWindow(on screen: NSScreen, id: UInt32) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.canBecomeVisibleWithoutLogin = true
        window.level = Self.level
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: makeContent(id))
        window.setFrame(screen.frame, display: true)
        return window
    }
}
