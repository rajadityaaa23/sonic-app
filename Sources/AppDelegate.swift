import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Tag {
        static let stylesHeader = 699
        static let style = 700
        static let displayHeader = 701
        static let display = 702
        static let extraFeaturesItem = 710
        static let sleepTimerItem = 711
        static let copyCurrentLine = 712
        static let copyAllLyrics = 713
        static let exportLRC = 714
    }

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
    // Created in buildMenu, after the single-instance check, so a second launch never flashes an icon.
    private var statusItem: NSStatusItem?
    private lazy var engine = LyricEngine(monitor: monitor, settings: settings)
    private lazy var colorSync = ArtworkColorSync(monitor: monitor, settings: settings)
    private lazy var overlays = OverlayController(
        settings: settings,
        makeContent: { [engine, monitor, settings, colorSync, presence] display in
            AnyView(LyricOverlayView(engine: engine, monitor: monitor, settings: settings, artwork: colorSync,
                                     presence: presence, display: display))
        },
        makeToggleContent: { [settings, colorSync, presence] in
            AnyView(BackdropToggleButton(settings: settings, artwork: colorSync, presence: presence))
        }
    )
    private lazy var gallery = GalleryWindowController { [settings, engine, monitor, playerLink, updater, sleepTimer, powerMonitor] in
        GalleryModel(settings: settings, engine: engine, monitor: monitor, playerLink: playerLink, updater: updater,
                     sleepTimer: sleepTimer, powerMonitor: powerMonitor)
    }
    private var lockMonitor: LockMonitor?
    private lazy var placement = LyricPlacement(settings: settings,
                                                raiseAboveLyrics: { [weak self] card in self?.overlays.raiseAboveLyrics(card) },
                                                slideLyrics: { [weak self] share in self?.overlays.slide(by: share) })
    /// Short skip grace before turning off the display when music pauses or stops.
    private var idleTimer: DispatchWorkItem?
    private static let idleDelay = 0.4
    private var observers: Set<AnyCancellable> = []
    private weak var textScaleSlider: SizeSlider?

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
        buildMenu()
        buildMainMenu()
        updater.start()
        lockMonitor = LockMonitor { [weak self] locked in
            if locked { self?.placement.end() }
            self?.gallery.locked = locked
            self?.applyPresence()
            self?.refreshScreenAwake()
        }
        presence.locked = isLocked
        overlays.isIdle = presence.idle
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
    /// over their own previews. Never on the lock screen, where the window cannot be seen anyway.
    private func applyPresence() {
        let locked = isLocked
        if presence.locked != locked { presence.locked = locked }
        let yielding = locked ? nil : gallery.display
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
        let lyricsVisible = isLocked || settings.showWhenUnlocked || settings.ambientFullscreen
        screenAwake.update(playing: monitor.isPlaying && lyricsVisible, enabled: settings.keepScreenAwake)
    }

    // MARK: Menu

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

    private func buildMenu() {
        // Variable length: the logo mark is wider than it is tall and would be squeezed into a square slot.
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = statusItem
        statusItem.button?.image = Self.menuBarImage
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        menu.addItem(item("Open Sonic", #selector(showGallery)))
        menu.addItem(.separator())
        // Styles and displays are filled in each time the menu opens (menuNeedsUpdate).
        let stylesHeader = header("Styles")
        stylesHeader.tag = Tag.stylesHeader
        menu.addItem(stylesHeader)
        menu.addItem(.separator())
        menu.addItem(item("Keep Screen Awake", #selector(toggleKeepAwake)))
        menu.addItem(item("Show When Unlocked", #selector(toggleShowWhenUnlocked)))
        menu.addItem(item("Album Cover Backdrop", #selector(toggleAlbumBackdrop)))
        menu.addItem(item("Ambient Fullscreen", #selector(toggleAmbientFullscreen)))
        menu.addItem(.separator())

        // Extra Features submenu (always-accessible ON/OFF toggles for all 12 features)
        let extraItem = NSMenuItem(title: "Extra Features", action: nil, keyEquivalent: "")
        extraItem.tag = Tag.extraFeaturesItem
        let extraSubmenu = NSMenu(title: "Extra Features")
        extraSubmenu.autoenablesItems = false
        for descriptor in ExtraFeatureDescriptor.all {
            let toggleItem = item(descriptor.title, #selector(toggleExtraFeature(_:)), represented: descriptor.id.rawValue)
            toggleItem.state = settings.isExtraEnabled(descriptor.id) ? .on : .off
            extraSubmenu.addItem(toggleItem)
        }
        extraSubmenu.addItem(.separator())
        extraSubmenu.addItem(item("Open Extra Features…", #selector(openExtraFeatures)))
        extraItem.submenu = extraSubmenu
        menu.addItem(extraItem)

        // Sleep Timer submenu
        let sleepItem = NSMenuItem(title: "Sleep Timer", action: nil, keyEquivalent: "")
        sleepItem.tag = Tag.sleepTimerItem
        let sleepSubmenu = NSMenu(title: "Sleep Timer")
        sleepSubmenu.autoenablesItems = false
        for mins in [15, 30, 45, 60] {
            sleepSubmenu.addItem(item("\(mins) minutes", #selector(startSleepTimerMinutes(_:)), represented: NSNumber(value: mins)))
        }
        sleepSubmenu.addItem(item("End of track", #selector(startSleepTimerEndOfTrack)))
        sleepSubmenu.addItem(.separator())
        sleepSubmenu.addItem(item("Cancel Timer", #selector(cancelSleepTimer)))
        sleepItem.submenu = sleepSubmenu
        menu.addItem(sleepItem)

        // Quick Copy & Export items
        let copyLine = item("Copy Current Lyric", #selector(copyCurrentLyric))
        copyLine.tag = Tag.copyCurrentLine
        menu.addItem(copyLine)
        let copyAll = item("Copy All Lyrics", #selector(copyAllLyrics))
        copyAll.tag = Tag.copyAllLyrics
        menu.addItem(copyAll)
        let exportItem = item("Export Lyrics (.lrc)…", #selector(exportLRC))
        exportItem.tag = Tag.exportLRC
        menu.addItem(exportItem)
        menu.addItem(.separator())

        // Where the lyrics sit and how big the whole style is, together in one place.
        menu.addItem(header("Position and Size"))
        menu.addItem(item("Drag Position", #selector(toggleMoveLyrics)))
        menu.addItem(item("Reset Position", #selector(resetLyricsPosition)))
        let textScale = sliderItem(settings.textScale, AppSettings.textScaleRange, #selector(resetTextScale))
        textScaleSlider = textScale.slider
        menu.addItem(textScale.item)
        menu.addItem(.separator())

        let displayHeader = header("Displays")
        displayHeader.tag = Tag.displayHeader
        menu.addItem(displayHeader)
        menu.addItem(.separator())
        menu.addItem(item("Check for Updates…", #selector(runUpdater)))
        menu.addItem(NSMenuItem(title: "Quit Sonic", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    /// While its window is open Sonic is a regular app, and ⌘Q, ⌘H, ⌘W and ⌘M only work through a main menu.
    private func buildMainMenu() {
        let appMenu = NSMenu()
        // Retitled in menuNeedsUpdate, like the status menu, so it says "Restart to Update" when that is what it does.
        appMenu.delegate = self
        appMenu.autoenablesItems = false
        appMenu.addItem(item("Check for Updates…", #selector(runUpdater)))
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
        textScaleSlider?.value = settings.textScale
        menu.items.filter { $0.tag == Tag.style || $0.tag == Tag.display }.forEach(menu.removeItem)
        if let headerIndex = menu.items.firstIndex(where: { $0.tag == Tag.stylesHeader }) {
            for (offset, styleItem) in styleItems().enumerated() { menu.insertItem(styleItem, at: headerIndex + 1 + offset) }
        }
        if let headerIndex = menu.items.firstIndex(where: { $0.tag == Tag.displayHeader }) {
            for (offset, screen) in NSScreen.screens.enumerated() {
                guard let id = OverlayController.displayID(of: screen) else { continue }
                let displayItem = item(screen.localizedName, #selector(toggleDisplay(_:)), represented: NSNumber(value: id))
                displayItem.tag = Tag.display
                displayItem.state = settings.disabledDisplays.contains(id) ? .off : .on
                menu.insertItem(displayItem, at: headerIndex + 1 + offset)
            }
        }
        for menuItem in menu.items {
            switch menuItem.action {
            case #selector(toggleKeepAwake): menuItem.state = settings.keepScreenAwake ? .on : .off
            case #selector(toggleShowWhenUnlocked): menuItem.state = settings.showWhenUnlocked ? .on : .off
            case #selector(toggleAlbumBackdrop): menuItem.state = settings.albumBackdrop ? .on : .off
            case #selector(toggleAmbientFullscreen): menuItem.state = settings.ambientFullscreen ? .on : .off
            case #selector(toggleMoveLyrics): menuItem.state = placement.isActive ? .on : .off
            case #selector(resetLyricsPosition): menuItem.isEnabled = settings.lyricOffset != .zero
            case #selector(runUpdater):
                menuItem.title = updater.actionTitle
                menuItem.isEnabled = updater.canAct
            default: break
            }
            if menuItem.tag == Tag.extraFeaturesItem, let sub = menuItem.submenu {
                for subItem in sub.items {
                    if let raw = subItem.representedObject as? String, let id = ExtraFeatureID(rawValue: raw) {
                        subItem.state = settings.isExtraEnabled(id) ? .on : .off
                    }
                }
            } else if menuItem.tag == Tag.sleepTimerItem {
                menuItem.isHidden = !settings.extraSleepTimer
                menuItem.title = sleepTimer.remainingText.map { "Sleep Timer (\($0))" } ?? "Sleep Timer"
            } else if menuItem.tag == Tag.copyCurrentLine || menuItem.tag == Tag.copyAllLyrics || menuItem.tag == Tag.exportLRC {
                menuItem.isHidden = !settings.extraQuickCopyExport
                menuItem.isEnabled = engine.lyrics != nil
            }
        }
    }

    /// The favourites (or, with none yet, every style by group), the one in use ticked, then a way to the rest.
    private func styleItems() -> [NSMenuItem] {
        let favourites = settings.favouriteStyles
        var items = AppSettings.menuGroups(favourites: favourites, current: settings.style).flatMap { group -> [NSMenuItem] in
            let styles = group.styles.map { style -> NSMenuItem in
                let styleItem = item(style.rawValue, #selector(pickStyle(_:)), represented: style.rawValue)
                styleItem.state = style == settings.style ? .on : .off
                styleItem.indentationLevel = 1
                return styleItem
            }
            return [header(group.title)] + styles
        }
        if favourites.isEmpty {
            items.append(note("Star styles in the Sonic window to list only your favourites here."))
        } else {
            let all = item("All Styles…", #selector(showGallery))
            all.indentationLevel = 1
            items.append(all)
        }
        let flowItem = NSMenuItem(title: "Lyrics Flow", action: nil, keyEquivalent: "")
        let flowMenu = NSMenu()
        for direction in LyricFlowDirection.allCases {
            let choice = item(direction.rawValue, #selector(pickFlowDirection(_:)), represented: direction.rawValue)
            choice.state = direction == settings.lyricFlowDirection ? .on : .off
            flowMenu.addItem(choice)
        }
        flowItem.submenu = flowMenu
        items.append(flowItem)
        items.forEach { $0.tag = Tag.style }
        return items
    }

    /// A line of small grey help text in the menu.
    private func note(_ text: String) -> NSMenuItem {
        let note = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        note.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor])
        note.isEnabled = false
        note.indentationLevel = 1
        return note
    }

    private func header(_ title: String) -> NSMenuItem {
        let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        header.isEnabled = false
        return header
    }

    private func item(_ title: String, _ action: Selector, represented: Any? = nil) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.representedObject = represented
        return menuItem
    }

    private func sliderItem(_ value: Double, _ range: ClosedRange<Double>, _ reset: Selector) -> (item: NSMenuItem, slider: SizeSlider) {
        let slider = SizeSlider(frame: NSRect(x: 14, y: 4, width: 140, height: 22), value: value, range: range) { [weak self] scale in
            self?.settings.textScale = scale
        }
        let resetButton = NSButton(title: "Reset Size", target: self, action: reset)
        resetButton.bezelStyle = .rounded
        resetButton.controlSize = .small
        resetButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        resetButton.frame = NSRect(x: 160, y: 3, width: 80, height: 24)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 30))
        container.addSubview(slider)
        container.addSubview(resetButton)
        let menuItem = NSMenuItem()
        menuItem.view = container
        return (menuItem, slider)
    }

    // MARK: Actions

    @objc private func pickStyle(_ sender: NSMenuItem) {
        (sender.representedObject as? String).flatMap(LyricStyle.init(rawValue:)).map { settings.style = $0 }
    }

    @objc private func pickFlowDirection(_ sender: NSMenuItem) {
        (sender.representedObject as? String).flatMap(LyricFlowDirection.init(rawValue:)).map { settings.lyricFlowDirection = $0 }
    }

    /// A keyboard shortcut from Settings. Hiding flips the same switch as the menu, so both always agree.
    private func perform(_ action: ShortcutAction) {
        switch action {
        case .toggleLyrics: settings.showWhenUnlocked.toggle()
        case .nextStyle: settings.style = AppSettings.nextStyle(after: settings.style, favourites: settings.favouriteStyles)
        }
    }

    @objc private func showGallery() { gallery.show() }
    @objc private func runUpdater() { updater.act() }
    @objc private func toggleMoveLyrics() { placement.isActive ? placement.end() : placement.begin() }
    @objc private func resetLyricsPosition() { placement.reset() }
    @objc private func toggleKeepAwake() { settings.keepScreenAwake.toggle() }
    @objc private func toggleShowWhenUnlocked() { settings.showWhenUnlocked.toggle() }
    @objc private func toggleAlbumBackdrop() { settings.albumBackdrop.toggle() }
    @objc private func toggleAmbientFullscreen() { settings.ambientFullscreen.toggle() }

    @objc private func toggleExtraFeature(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let id = ExtraFeatureID(rawValue: raw) {
            settings.toggleExtra(id)
        }
    }

    @objc private func openExtraFeatures() {
        gallery.show(route: .extraFeatures)
    }

    @objc private func startSleepTimerMinutes(_ sender: NSMenuItem) {
        guard let mins = (sender.representedObject as? NSNumber)?.intValue else { return }
        sleepTimer.start(.minutes(mins), currentTrack: monitor.track)
    }

    @objc private func startSleepTimerEndOfTrack() {
        sleepTimer.start(.endOfTrack, currentTrack: monitor.track)
    }

    @objc private func cancelSleepTimer() {
        sleepTimer.cancel()
    }

    @objc private func copyCurrentLyric() {
        guard let lyrics = engine.lyrics, let line = lyrics.activeLine(at: engine.position(at: Date())) else { return }
        LyricExporter.copyToClipboard(line.words.map(\.text).joined(separator: " "))
    }

    @objc private func copyAllLyrics() {
        guard let lyrics = engine.lyrics else { return }
        LyricExporter.copyToClipboard(LyricExporter.plainText(lyrics: lyrics))
    }

    @objc private func exportLRC() {
        guard let lyrics = engine.lyrics else { return }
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

    @objc private func resetTextScale() {
        settings.textScale = 1
        textScaleSlider?.value = 1
    }

    @objc private func toggleDisplay(_ sender: NSMenuItem) {
        (sender.representedObject as? NSNumber).map { settings.toggleDisplay($0.uint32Value) }
    }
}
