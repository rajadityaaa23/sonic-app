import Combine
import SwiftUI

/// Primary 6-route navigation for Sonic Studio.
enum StudioRoute: String, CaseIterable, Identifiable {
    case effects, appearance, lockScreen, players, features, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .effects: return "Effects"
        case .appearance: return "Appearance"
        case .lockScreen: return "Lock Screen"
        case .players: return "Players & Sync"
        case .features: return "Features"
        case .settings: return "Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .effects: return "24 lyric effects & favourites"
        case .appearance: return "Typeface, scale, colour palette, flow & placement"
        case .lockScreen: return "Album backdrop, clocks, particles & displays"
        case .players: return "Spotify, Apple Music, YouTube & lyric sync"
        case .features: return "Display, lyric helpers & smart playback controls"
        case .settings: return "Startup, global shortcuts, updates & about"
        }
    }

    var symbol: String {
        switch self {
        case .effects: return "sparkles"
        case .appearance: return "textformat"
        case .lockScreen: return "lock.display"
        case .players: return "waveform"
        case .features: return "wand.and.stars"
        case .settings: return "gearshape"
        }
    }

    var showsStoreControls: Bool { self == .effects }
}

/// Top-level filter scope in the consolidated Effects Store.
enum StoreScope: String, CaseIterable, Identifiable {
    case all = "All Effects"
    case favourites = "Favourites"

    var id: String { rawValue }
}

/// Sub-sections inside the consolidated Players & Sync route.
enum PlayersSection: String, CaseIterable, Identifiable {
    case connections = "Connections & Timing"
    case youtube = "YouTube Setup & Live Check"

    var id: String { rawValue }
}

/// Display density for Effects Store catalogs.
enum StoreLayoutMode: String, CaseIterable, Identifiable {
    case grid, list

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }

    var label: String {
        switch self {
        case .grid: return "Grid view"
        case .list: return "List view"
        }
    }
}

/// Capability filter pills in the Effects Store.
enum CapabilityFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case artworkReactive = "Artwork-reactive"
    case wholeSong = "Whole song"
    case wordIcons = "Word icons"
    case mapVisuals = "Map visuals"
    case persistentCard = "Persistent card"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .all: return "All"
        case .artworkReactive: return "Artwork"
        case .wholeSong: return "Whole song"
        case .wordIcons: return "Icons"
        case .mapVisuals: return "Maps"
        case .persistentCard: return "Persistent"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "circle.grid.2x2"
        case .artworkReactive: return "paintpalette"
        case .wholeSong: return "timeline.selection"
        case .wordIcons: return "photo.on.rectangle"
        case .mapVisuals: return "map"
        case .persistentCard: return "rectangle.stack"
        }
    }
}

/// Curated editorial categories for the Effects Store.
enum StoreCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case kinetic = "Kinetic type"
    case motion = "Motion scenes"
    case phone = "Phone screens"

    var id: String { rawValue }
}

enum OnboardingStep: Int, CaseIterable {
    case welcome, player, style, done
}

/// Which control or tile the pointer is over. Kept apart from `GalleryModel` so that moving the mouse
/// re-evaluates a handful of small views, not the whole studio.
final class GalleryHover: ObservableObject {
    /// A tile starts playing only after the pointer has rested on it this long.
    static let tilePlayDelay = 0.18

    @Published private(set) var control: String?
    @Published private(set) var tile: LyricStyle?
    @Published private(set) var playingTile: LyricStyle?
    private(set) var playingSince = Date()
    private var playStart: DispatchWorkItem?

    func setControl(_ id: String, hovered: Bool) {
        if hovered {
            control = id
        } else if control == id {
            control = nil
        }
    }

    func setTile(_ style: LyricStyle, hovered: Bool) {
        guard hovered ? tile != style : tile == style else { return }
        playStart?.cancel()
        if playingTile != nil { playingTile = nil }
        tile = hovered ? style : nil
        guard hovered else { return }
        let start = DispatchWorkItem { [weak self] in
            self?.playingSince = Date()
            self?.playingTile = style
        }
        playStart = start
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tilePlayDelay, execute: start)
    }
}

/// Shared state for the Sonic Studio window.
final class GalleryModel: ObservableObject {
    private static let scrollTail = 0.25
    private static let onboardingHeadStart = 1.3

    let settings: AppSettings
    let engine: LyricEngine
    let monitor: NowPlayingMonitor
    let playerLink: PlayerLink
    /// Absent in the offscreen render tool, which must never go online.
    let updater: AppUpdater?
    let loginItem = LoginItem()
    let stills: StyleStills
    let hover = GalleryHover()
    let sleepTimer: SleepTimer
    let powerMonitor: PowerAndScreenMonitor
    let extraFeaturesVM = ExtraFeaturesViewModel()

    @Published private(set) var browsed: LyricStyle
    @Published private(set) var heroSince: Date
    @Published var route: StudioRoute = .effects
    @Published var storeScope: StoreScope = .all
    @Published var playersSection: PlayersSection = .connections
    @Published var searchQuery = ""
    @Published var categoryFilter: StoreCategory = .all
    @Published var capabilityFilter: CapabilityFilter = .all
    @Published var layoutMode: StoreLayoutMode = .grid
    @Published var inspectorOpen = true
    @Published var searchFocusTick = 0

    // Placement hooks wired by AppDelegate (M5); default to false/nil for standalone diagnostics.
    @Published var placementActive = false
    var onTogglePlacement: (() -> Void)? = nil
    var onResetPlacement: (() -> Void)? = nil

    /// The window cannot be seen (hidden, covered, minimised, app in the background, screen locked).
    @Published var suspended = false { didSet { applyPause() } }
    @Published private(set) var scrolling = false { didSet { applyPause() } }
    @Published var heroOffscreen = false
    @Published private(set) var onboarding: Bool
    @Published private(set) var whatsNew: [ReleaseNotes]
    @Published var whatsNewOpen = false
    private var whatsNewPending = false
    @Published private(set) var onboardingStep = OnboardingStep.welcome
    private var scrollEnd: DispatchWorkItem?
    private let watchesPlayers: Bool
    private var isShutDown = false

    init(settings: AppSettings, engine: LyricEngine, monitor: NowPlayingMonitor, playerLink: PlayerLink, updater: AppUpdater? = nil,
         sleepTimer: SleepTimer? = nil, powerMonitor: PowerAndScreenMonitor? = nil,
         onboarding: Bool? = nil, watchPlayers: Bool = true, showsWhatsNew: Bool = true) {
        self.settings = settings
        self.updater = updater
        self.engine = engine
        self.monitor = monitor
        self.playerLink = playerLink
        self.sleepTimer = sleepTimer ?? SleepTimer(monitor: monitor, pauseAction: { [weak monitor] in
            SleepTimer.pauseActivePlayer(named: monitor?.player)
        })
        self.powerMonitor = powerMonitor ?? PowerAndScreenMonitor()
        watchesPlayers = watchPlayers
        stills = StyleStills(settings: settings)
        browsed = settings.style
        let showsOnboarding = onboarding ?? !settings.onboardingDone
        self.onboarding = showsOnboarding
        let releases = WhatsNew.bundled(), current = AppUpdater.currentVersion
        if showsWhatsNew {
            whatsNew = WhatsNew.toShow(in: releases, current: current, lastSeen: settings.lastSeenVersion,
                                       onboardingDone: !showsOnboarding)
        } else {
            whatsNew = WhatsNew.unseen(in: releases, current: current, lastSeen: WhatsNew.baseline)
        }
        heroSince = Date().addingTimeInterval(showsOnboarding ? -Self.onboardingHeadStart : 0)
        WordVisuals.shared.prepare(words: DemoTrack.lyrics.words.map(\.text))
        playerLink.isWatched = watchPlayers
        whatsNewPending = showsWhatsNew && !whatsNew.isEmpty
        if showsWhatsNew, whatsNew.isEmpty, !releases.isEmpty { recordWhatsNewSeen() }
    }

    /// Called when the window closes: nothing may keep polling on its behalf afterwards.
    func shutDown() {
        isShutDown = true
        scrollEnd?.cancel()
        playerLink.isWatched = false
    }

    // MARK: Placement Hooks

    func togglePlacement() {
        onTogglePlacement?()
    }

    func resetPlacement() {
        if let onResetPlacement {
            onResetPlacement()
        } else {
            settings.lyricOffset = .zero
        }
    }

    // MARK: What's New

    private static let whatsNewDelay = 0.45

    func presentWhatsNew() {
        guard whatsNewPending else { return }
        whatsNewPending = false
        let calm = settings.reduceMotion
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.whatsNewDelay) { [weak self] in
            guard let self, !isShutDown else { return }
            withAnimation(calm ? .easeOut(duration: 0.25) : .spring(response: 0.55, dampingFraction: 0.55)) { self.whatsNewOpen = true }
            recordWhatsNewSeen()
        }
    }

    private func recordWhatsNewSeen() {
        let current = AppUpdater.currentVersion
        if settings.lastSeenVersion.map({ WhatsNew.isNewer(current, than: $0) }) ?? true { settings.lastSeenVersion = current }
    }

    func dismissWhatsNew() {
        withAnimation(.easeIn(duration: 0.18)) { whatsNewOpen = false }
    }

    // MARK: Browsing

    static func stepped(from style: LyricStyle, by delta: Int) -> LyricStyle {
        let all = LyricStyle.allCases
        let index = all.firstIndex(of: style) ?? 0
        return all[((index + delta) % all.count + all.count) % all.count]
    }

    func browse(_ style: LyricStyle) {
        guard style != browsed else { return }
        browsed = style
        restartHero()
    }

    func step(_ delta: Int) { browse(Self.stepped(from: browsed, by: delta)) }

    func select() {
        if settings.style != browsed { settings.style = browsed }
    }

    func inspect(_ style: LyricStyle) {
        browse(style)
        if !inspectorOpen { inspectorOpen = true }
    }

    func apply(_ style: LyricStyle) {
        browse(style)
        if settings.style != style { settings.style = style }
    }

    func navigate(to next: StudioRoute) {
        if route != next { route = next }
    }

    func focusSearch() {
        if !route.showsStoreControls { route = .effects }
        searchFocusTick += 1
    }

    func resetStoreFilters() {
        searchQuery = ""
        categoryFilter = .all
        capabilityFilter = .all
    }

    var hasActiveStoreFilters: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || categoryFilter != .all
            || capabilityFilter != .all
    }

    var filteredStyles: [LyricStyle] {
        LyricStyle.allCases.filter { style in
            let matchesScope = storeScope == .all || settings.favouriteStyles.contains(style)
            let matchesCategory = categoryFilter == .all || style.category == categoryFilter.rawValue
            return matchesScope
                && matchesCategory
                && style.matches(capability: capabilityFilter)
                && style.matches(searchQuery: searchQuery)
        }
    }

    var inspectedStyle: LyricStyle { browsed }

    var live: LivePreviewSource { LivePreviewSource(engine: engine, monitor: monitor) }

    var heroDemo: StyleDemo {
        StyleDemo(style: browsed, playingSince: settings.reduceMotion ? nil : heroSince,
                  paused: suspended || heroOffscreen || scrolling)
    }

    var tilesStillOnly: Bool { suspended || scrolling }

    private func restartHero() { heroSince = Date().addingTimeInterval(onboarding ? -Self.onboardingHeadStart : 0) }

    // MARK: Pausing

    func setScrolling(_ moving: Bool) {
        scrollEnd?.cancel()
        if moving {
            if !scrolling { scrolling = true }
            return
        }
        let end = DispatchWorkItem { [weak self] in self?.scrolling = false }
        scrollEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.scrollTail, execute: end)
    }

    private func applyPause() {
        guard !isShutDown else { return }
        stills.paused = suspended || scrolling
        playerLink.isWatched = watchesPlayers && !suspended
    }

    // MARK: First run

    func advanceOnboarding() {
        guard let next = OnboardingStep(rawValue: onboardingStep.rawValue + 1) else { return finishOnboarding() }
        onboardingStep = next
    }

    func retreatOnboarding() {
        OnboardingStep(rawValue: onboardingStep.rawValue - 1).map { onboardingStep = $0 }
    }

    func finishOnboarding() {
        select()
        settings.onboardingDone = true
        onboarding = false
        restartHero()
        log("onboarding finished with \(browsed.rawValue)")
    }
}
