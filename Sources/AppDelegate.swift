import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    private let settings = AppSettings.shared
    private let monitor = NowPlayingMonitor()
    private let screenAwake = ScreenAwake()
    private let presence = OverlayPresence()
    private let playerLink = PlayerLink()
    private let updater = AppUpdater()
    private let powerMonitor = PowerAndScreenMonitor()
    private lazy var sleepTimer = SleepTimer(monitor: monitor) { [weak monitor] in
        SleepTimer.pauseActivePlayer(named: monitor?.player)
    }
    private var menuBarTickerTimer: Timer?
    private var toastDismissWork: DispatchWorkItem?
    // Created in buildStatusBar, after the single-instance check, so a second launch never flashes an icon.
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var popoverHostingController: NSHostingController<MenuBarPopoverView>?
    private var lastCloseEventNumber: Int?
    private weak var activeGalleryModel: GalleryModel?
    private lazy var engine = LyricEngine(monitor: monitor, settings: settings)
    private lazy var colorSync = ArtworkColorSync(monitor: monitor, settings: settings)
    private lazy var overlays = OverlayController(
        settings: settings,
        makeContent: { [engine, monitor, settings, colorSync, presence] display in
            AnyView(LyricOverlayView(engine: engine, monitor: monitor, settings: settings, artwork: colorSync,
                                     presence: presence, display: display, embedBadge: false))
        },
        makeToggleContent: { [settings, colorSync, presence] in
            AnyView(BackdropToggleButton(settings: settings, artwork: colorSync, presence: presence))
        },
        makeBadgeContent: { [engine, monitor, settings, colorSync, presence] in
            AnyView(FloatingTrackBadgeWindowView(engine: engine, monitor: monitor, settings: settings,
                                                 artwork: colorSync, presence: presence))
        }
    )
    private lazy var gallery = GalleryWindowController { [weak self, settings, engine, monitor, playerLink, updater, sleepTimer, powerMonitor] in
        let model = GalleryModel(settings: settings, engine: engine, monitor: monitor, playerLink: playerLink, updater: updater,
                                 sleepTimer: sleepTimer, powerMonitor: powerMonitor)
        model.placementActive = self?.placement.isActive ?? false
        model.onTogglePlacement = { [weak self] in self?.toggleMoveLyrics() }
        model.onResetPlacement = { [weak self] in self?.resetLyricsPosition() }
        self?.activeGalleryModel = model
        return model
    }
    private var lockMonitor: LockMonitor?
    private lazy var placement = LyricPlacement(settings: settings,
                                                raiseAboveLyrics: { [weak self] card in self?.overlays.raiseAboveLyrics(card) },
                                                slideLyrics: { [weak self] share in self?.overlays.slide(by: share) })
    /// Short skip grace before turning off the display when music pauses or stops.
    private var idleTimer: DispatchWorkItem?
    private static let idleDelay = 0.4
    private var observers: Set<AnyCancellable> = []

    private var isLocked: Bool { lockMonitor?.isLocked ?? LockMonitor.currentlyLocked() }

    /// When a copy started, and as which process.
    typealias Launch = (date: Date?, pid: pid_t)

    /// Whether this copy gives way to `other`. The earlier launch stays; when the times tie or are not
    /// known the lower process number does, so two copies started together never both exit.
    static func yields(_ mine: Launch, to other: Launch) -> Bool {
        if let mineDate = mine.date, let otherDate = other.date, mineDate != otherDate { return otherDate < mineDate }
        return other.pid < mine.pid
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let current = NSRunningApplication.current
        let mine: Launch = (current.launchDate, current.processIdentifier)
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != current }
        guard !others.contains(where: { Self.yields(mine, to: ($0.launchDate, $0.processIdentifier)) }) else {
            log("another Sonic instance is running — exiting this one")
            return NSApp.terminate(nil)
        }
        buildStatusBar()
        buildMainMenu()
        placement.onActiveChange = { [weak self] active in
            guard let self else { return }
            self.activeGalleryModel?.placementActive = active
            if self.popover?.isShown == true {
                self.refreshPopoverView()
            }
            self.applyPresence()
        }
        updater.start()
        lockMonitor = LockMonitor { [weak self] locked in
            if locked { self?.placement.end() }
            self?.gallery.locked = locked
            self?.applyPresence()
            self?.refreshScreenAwake()
        }
        presence.locked = isLocked
        overlays.isIdle = presence.idle
        overlays.showBadgeWindow = (settings.extraTrackBadge || settings.extraProgressBar) && monitor.track != nil
        overlays.rebuild(locked: isLocked)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: settings.$disabledDisplays.dropFirst().map { _ in Notification(name: .init("displays")) })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                placement.end()
                overlays.rebuild(locked: isLocked)
            }
            .store(in: &observers)
        settings.$showWhenUnlocked.dropFirst()
            .merge(with: settings.$ambientFullscreen.dropFirst())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self.map { $0.overlays.applyVisibility(locked: $0.isLocked) } }
            .store(in: &observers)
        monitor.$track.combineLatest(settings.$extraTrackBadge, settings.$extraProgressBar)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] track, badge, progress in
                guard let self else { return }
                let show = (badge || progress) && track != nil
                if self.overlays.showBadgeWindow != show {
                    self.overlays.showBadgeWindow = show
                    self.overlays.applyVisibility(locked: self.isLocked)
                }
            }
            .store(in: &observers)
        monitor.$track.removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] track in self?.showTrackToastIfNeeded(track) }
            .store(in: &observers)
        powerMonitor.$fullscreenAppActive.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                guard let self else { return }
                self.presence.hiddenForFullscreen = active && self.settings.extraHideInFullscreen
            }
            .store(in: &observers)
        settings.$extraHideInFullscreen.receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                self.presence.hiddenForFullscreen = enabled && self.powerMonitor.fullscreenAppActive
            }
            .store(in: &observers)
        powerMonitor.$lowPowerActive.combineLatest(powerMonitor.$isOnLowBattery, settings.$extraBatterySaver)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] lowPower, lowBattery, enabled in
                self?.presence.batterySaverActive = enabled && (lowPower || lowBattery)
            }
            .store(in: &observers)
        settings.$extraMenuBarLyrics.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshMenuBarTickerState() }
            .store(in: &observers)
        monitor.$isPlaying.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] playing in
                self?.playingChanged(playing)
                self?.refreshMenuBarTickerState()
            }
            .store(in: &observers)
        presence.$idle.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] idle in
                guard let self else { return }
                overlays.isIdle = idle
                overlays.applyVisibility(locked: isLocked)
            }
            .store(in: &observers)
        monitor.$isPlaying
            .combineLatest(settings.$keepScreenAwake, settings.$showWhenUnlocked, settings.$ambientFullscreen)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshScreenAwake() }
            .store(in: &observers)

        _ = colorSync
        monitor.start()
        GlobalShortcuts.shared.start { [weak self] action in self?.perform(action) }

        gallery.onPresenceChange = { [weak self] in self?.applyPresence() }
        gallery.locked = isLocked
        // Started at login, Sonic waits in the menu bar; the window opens when it is asked for.
        if !LoginItem.launchedAtLogin(NSAppleEventManager.shared().currentAppleEvent) { gallery.show() }
    }

    /// Clicking the Dock icon brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        gallery.show()
        return false
    }

    /// The overlay steps aside on the display where the Sonic window is in use, so lyrics never play
    /// over their own previews. Never on the lock screen or while `PlacementCard` is active so live
    /// lyrics stay visible and slide smoothly when Drag Position is triggered from Studio.
    private func applyPresence() {
        let locked = isLocked
        if presence.locked != locked { presence.locked = locked }
        let yielding = (locked || placement.isActive) ? nil : gallery.display
        let displays = Set([yielding].compactMap { $0 })
        if presence.yielding != displays { presence.yielding = displays }
        overlays.yieldingDisplay = yielding
        overlays.applyVisibility(locked: locked)
    }

    /// Automatically turns the lyrics display ON when music starts playing, and turns it OFF
    /// promptly when music stops or pauses (with a brief skip grace so track changes do not blink).
    private func playingChanged(_ playing: Bool) {
        idleTimer?.cancel()
        if playing {
            if presence.idle { presence.idle = false }
            if presence.lockScreenHidden { presence.lockScreenHidden = false }
            overlays.applyVisibility(locked: isLocked)
            return
        }
        guard monitor.track != nil else {
            if !presence.idle { presence.idle = true }
            return
        }
        let timer = DispatchWorkItem { [weak self] in self?.presence.idle = true }
        idleTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleDelay, execute: timer)
    }

    /// The display is only kept awake while lyrics can actually be seen.
    private func refreshScreenAwake() {
        let shouldHold = OverlayRules.shouldKeepScreenAwake(
            playing: monitor.isPlaying,
            keepScreenAwake: settings.keepScreenAwake,
            locked: isLocked,
            showWhenUnlocked: settings.showWhenUnlocked
        )
        screenAwake.update(playing: shouldHold, enabled: settings.keepScreenAwake)
    }

    // MARK: Status Bar & Popover

    /// The logo's one-colour mark, tinted by macOS to suit a light or dark menu bar; a stock symbol if the file is missing.
    private static let menuBarImage: NSImage? = {
        guard let mark = NSImage(named: "SonicMenuBar") else {
            log("menu bar: logo mark not found in the app bundle, using a stock symbol")
            return NSImage(systemSymbolName: "music.note.list", accessibilityDescription: "Sonic")
        }
        mark.isTemplate = true
        mark.accessibilityDescription = "Sonic"
        return mark
    }()

    private func buildStatusBar() {
        // Variable length: the logo mark is wider than it is tall and would be squeezed into a square slot.
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = statusItem
        if let button = statusItem.button {
            button.image = Self.menuBarImage
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        }

        let hosting = NSHostingController(rootView: makeMenuBarPopoverView())
        hosting.sizingOptions = [.preferredContentSize]
        hosting.view.appearance = NSAppearance(named: .darkAqua)
        self.popoverHostingController = hosting

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = hosting
        self.popover = popover
    }

    private func makeMenuBarPopoverView() -> MenuBarPopoverView {
        MenuBarPopoverView(
            settings: settings,
            engine: engine,
            monitor: monitor,
            artwork: colorSync,
            sleepTimer: sleepTimer,
            updater: updater,
            isPlacementActive: placement.isActive,
            onOpenRoute: { [weak self] route in self?.openRoute(route) },
            onTogglePlacement: { [weak self] in self?.toggleMoveLyrics() },
            onResetPlacement: { [weak self] in self?.resetLyricsPosition() },
            onExportLRC: { [weak self] in self?.exportLRC() },
            onCheckUpdates: { [weak self] in self?.runUpdater() },
            onQuit: { NSApp.terminate(nil) }
        )
    }

    private func refreshPopoverView() {
        popoverHostingController?.rootView = makeMenuBarPopoverView()
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover?.isShown == true {
            closePopover()
            return
        }
        if let eventNumber = NSApp.currentEvent?.eventNumber, eventNumber == lastCloseEventNumber {
            lastCloseEventNumber = nil
            return
        }
        lastCloseEventNumber = nil
        guard let button = statusItem?.button, let popover else { return }
        refreshPopoverView()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        lastCloseEventNumber = NSApp.currentEvent?.eventNumber
    }

    /// While its window is open Sonic is a regular app, and ⌘Q, ⌘H, ⌘W and ⌘M only work through a main menu.
    private func buildMainMenu() {
        let appMenu = NSMenu()
        // Retitled in menuNeedsUpdate so it says "Restart to Update" when an update is ready.
        appMenu.delegate = self
        appMenu.autoenablesItems = false
        let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(runUpdater), keyEquivalent: "")
        updateItem.target = self
        appMenu.addItem(updateItem)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide Sonic", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Sonic", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        let mainMenu = NSMenu()
        for submenu in [appMenu, windowMenu] {
            let holder = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            mainMenu.addItem(holder)
        }
        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for menuItem in menu.items where menuItem.action == #selector(runUpdater) {
            menuItem.title = updater.actionTitle
            menuItem.isEnabled = updater.canAct
        }
    }

    // MARK: Actions

    /// A keyboard shortcut from Settings. Hiding flips the same switch as the popover, so both always agree.
    private func perform(_ action: ShortcutAction) {
        switch action {
        case .toggleLyrics: settings.showWhenUnlocked.toggle()
        case .nextStyle: settings.style = AppSettings.nextStyle(after: settings.style, favourites: settings.favouriteStyles)
        }
    }

    private func openRoute(_ route: StudioRoute) {
        closePopover()
        gallery.show(route: route)
    }

    @objc private func runUpdater() {
        closePopover()
        updater.act()
    }

    private func toggleMoveLyrics() {
        if placement.isActive {
            placement.end()
        } else {
            closePopover()
            placement.begin()
        }
    }

    private func resetLyricsPosition() {
        placement.reset()
    }

    private func exportLRC() {
        guard let lyrics = engine.lyrics else { return }
        closePopover()
        NSApp.activate()
        LyricExporter.exportLRCWithPanel(lyrics: lyrics, track: monitor.track)
    }

    private func showTrackToastIfNeeded(_ track: Track?) {
        toastDismissWork?.cancel()
        guard settings.extraTrackToast, let track else {
            presence.toastTrack = nil
            return
        }
        presence.toastTrack = track
        let work = DispatchWorkItem { [weak self] in
            self?.presence.toastTrack = nil
        }
        toastDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    private func refreshMenuBarTickerState() {
        menuBarTickerTimer?.invalidate()
        menuBarTickerTimer = nil
        guard settings.extraMenuBarLyrics, monitor.isPlaying else {
            statusItem?.button?.title = ""
            return
        }
        updateMenuBarLyric()
        menuBarTickerTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.updateMenuBarLyric()
        }
    }

    private func updateMenuBarLyric() {
        guard settings.extraMenuBarLyrics, monitor.isPlaying,
              let lyrics = engine.lyrics,
              let line = lyrics.activeLine(at: engine.position(at: Date())) else {
            statusItem?.button?.title = ""
            return
        }
        let raw = line.words.map(\.text).joined(separator: " ")
        let clipped = raw.count > 44 ? String(raw.prefix(43)) + "…" : raw
        statusItem?.button?.title = clipped.isEmpty ? "" : " \(clipped)"
    }
}
