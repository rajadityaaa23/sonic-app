import Combine
import SwiftUI

/// Primary routes in Sonic Studio's left navigation rail.
enum StudioRoute: String, CaseIterable, Identifiable {
    case discover, library, lockScreen, typography, connections, youtubeGuide, extraFeatures, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: return "Discover"
        case .library: return "Library"
        case .lockScreen: return "Lock Screen"
        case .typography: return "Typography"
        case .connections: return "Connections"
        case .youtubeGuide: return "YouTube Setup"
        case .extraFeatures: return "Extra Features"
        case .settings: return "Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .discover: return "Curated lyric effects & visualizers"
        case .library: return "Your favourites and installed effects"
        case .lockScreen: return "Album backdrop, clocks & display rules"
        case .typography: return "Typeface, scale & colour sync"
        case .connections: return "Music players & lyric timing"
        case .youtubeGuide: return "No-extension Chrome guide & live verification"
        case .extraFeatures: return "12 toggles for display, lyrics & smart controls"
        case .settings: return "Updates, shortcuts & about Sonic"
        }
    }

    var symbol: String {
        switch self {
        case .discover: return "sparkles"
        case .library: return "square.grid.2x2"
        case .lockScreen: return "lock.display"
        case .typography: return "textformat"
        case .connections: return "waveform.badge.mic"
        case .youtubeGuide: return "checkmark.shield"
        case .extraFeatures: return "wand.and.stars"
        case .settings: return "gearshape"
        }
    }

    var showsStoreControls: Bool { self == .discover || self == .library }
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

/// Capability filter pills in the Discover Effects Store.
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

/// Curated editorial categories for the Discover Effects Store.
enum StoreCategory: String, CaseIterable, Identifiable {
    case all = "All"
    case kinetic = "Kinetic type"
    case motion = "Motion scenes"
    case phone = "Phone screens"

    var id: String { rawValue }
}

/// The window's legacy menu identifiers (retained for compatibility with panel helpers and self-checks).
enum GalleryMenu: String, CaseIterable {
    case size, font, clock, lockScreen, aesthetics, spotify, music, youtube, settings, about

    /// The lyric settings in the bar at the bottom centre; the players and Settings sit at the top right.
    static let lyricSettings: [GalleryMenu] = [.size, .font, .clock, .lockScreen, .aesthetics]

    /// Unfolds above its button in the bottom bar; every other panel opens at the top right.
    var hangsFromBottomBar: Bool { Self.lyricSettings.contains(self) }

    init(player: Player) {
        switch player {
        case .spotify: self = .spotify
        case .music: self = .music
        case .youtube: self = .youtube
        }
    }

    var title: String {
        switch self {
        case .size: return "Size"
        case .font: return "Font"
        case .clock: return "Clock"
        case .lockScreen: return "Lock Screen"
        case .aesthetics: return "Aesthetics"
        case .spotify: return Player.spotify.displayName
        case .music: return Player.music.displayName
        case .youtube: return Player.youtube.displayName
        case .settings: return "Settings"
        case .about: return "About Sonic"
        }
    }

    var player: Player? {
        switch self {
        case .spotify: return .spotify
        case .music: return .music
        case .youtube: return .youtube
        default: return nil
        }
    }
}

enum OnboardingStep: Int, CaseIterable {
    case welcome, player, style, done
}

/// Which control or tile the pointer is over. Kept apart from `GalleryModel` so that moving the mouse
/// re-evaluates a handful of small views, not the hero. (View-local @State is unavailable: see `WordIcon`.)
final class GalleryHover: ObservableObject {
    /// A tile starts playing only after the pointer has rested on it this long.
    static let tilePlayDelay = 0.18

    @Published private(set) var control: String?
    @Published private(set) var tile: LyricStyle?
    @Published private(set) var playingTile: LyricStyle?
    /// The pointer is over the player pill. Its own flag: the icons inside it set `control`.
    @Published private(set) var playerDock = false
    private(set) var playingSince = Date()
    private var playStart: DispatchWorkItem?

    func setControl(_ id: String, hovered: Bool) {
        if hovered {
            control = id
        } else if control == id {
            control = nil
        }
    }

    func setPlayerDock(_ hovered: Bool) {
        if playerDock != hovered { playerDock = hovered }
    }

    func setTile(_ style: LyricStyle, hovered: Bool) {
        // Leaving tile A can be reported after entering tile B; only the tile on record may clear it.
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

/// Everything the window's views share: what is being browsed, which panel is open, and when to stop animating.
final class GalleryModel: ObservableObject {
    /// Scrolling counts as still going for this long after the last movement, so stills do not flicker back to live.
    private static let scrollTail = 0.25
    /// First-run previews start part-way through a line, so there are words on screen at once.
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
    @Published var route: StudioRoute = .discover
    @Published var searchQuery = ""
    @Published var categoryFilter: StoreCategory = .all
    @Published var capabilityFilter: CapabilityFilter = .all
    @Published var layoutMode: StoreLayoutMode = .grid
    @Published var inspectorOpen = true
    @Published var searchFocusTick = 0
    @Published var menu: GalleryMenu? {
        // The card shrinks back to the pill away from the pointer, and no hover exit may follow.
        didSet { if oldValue?.player != menu?.player { hover.setPlayerDock(false) } }
    }
    /// The window cannot be seen (hidden, covered, minimised, app in the background, screen locked).
    @Published var suspended = false { didSet { applyPause() } }
    @Published private(set) var scrolling = false { didSet { applyPause() } }
    @Published var heroOffscreen = false
    @Published private(set) var onboarding: Bool
    /// The release notes the What's New pop-up shows: those not seen yet, once, after an update.
    @Published private(set) var whatsNew: [ReleaseNotes]
    /// The What's New pop-up is on screen.
    @Published var whatsNewOpen = false
    /// Waiting for the window to appear, so the pop-up's bounce is seen.
    private var whatsNewPending = false
    @Published private(set) var onboardingStep = OnboardingStep.welcome
    private var scrollEnd: DispatchWorkItem?
    private let watchesPlayers: Bool
    private var isShutDown = false

    /// `onboarding` overrides the saved first-run flag, and `watchPlayers: false` keeps the players from
    /// being polled (the render tool uses both; nothing is written).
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
            // The render tool previews what a copy from before What's New is shown, and records nothing.
            whatsNew = WhatsNew.unseen(in: releases, current: current, lastSeen: WhatsNew.baseline)
        }
        heroSince = Date().addingTimeInterval(showsOnboarding ? -Self.onboardingHeadStart : 0)
        // The Visual styles need their word pictures looked up before the first preview is drawn.
        WordVisuals.shared.prepare(words: DemoTrack.lyrics.words.map(\.text))
        playerLink.isWatched = watchPlayers
        whatsNewPending = showsWhatsNew && !whatsNew.isEmpty
        // With notes to show, they count as seen only once the pop-up is up (presentWhatsNew); with none, now.
        // Never on notes that failed to load, which would lose them.
        if showsWhatsNew, whatsNew.isEmpty, !releases.isEmpty { recordWhatsNewSeen() }
    }

    /// Called when the window closes: nothing may keep polling on its behalf afterwards.
    func shutDown() {
        isShutDown = true
        scrollEnd?.cancel()
        playerLink.isWatched = false
    }

    // MARK: What's New

    private static let whatsNewDelay = 0.45

    /// Springs the pop-up in a moment after the window comes up: it overshoots and settles back, a small kick that
    /// says "look here". With Reduce Motion it fades in.
    func presentWhatsNew() {
        guard whatsNewPending else { return }
        whatsNewPending = false
        let calm = settings.reduceMotion
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.whatsNewDelay) { [weak self] in
            // A window closed before then shows it next time, since nothing was recorded.
            guard let self, !isShutDown else { return }
            withAnimation(calm ? .easeOut(duration: 0.25) : .spring(response: 0.55, dampingFraction: 0.55)) { self.whatsNewOpen = true }
            recordWhatsNewSeen()
        }
    }

    /// Never lowered by running an older copy, so a later update is not announced twice.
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

    /// Makes the browsed style the one the overlay uses.
    func select() {
        if settings.style != browsed { settings.style = browsed }
    }

    /// Inspects a style in the live Inspector without altering the active desktop/lock-screen overlay.
    func inspect(_ style: LyricStyle) {
        browse(style)
        if !inspectorOpen { inspectorOpen = true }
    }

    /// Applies an effect immediately and updates the Inspector to reflect it.
    func apply(_ style: LyricStyle) {
        browse(style)
        if settings.style != style { settings.style = style }
    }

    /// Switches the active Sonic Studio sidebar route.
    func navigate(to next: StudioRoute) {
        if route != next { route = next }
    }

    /// Focuses the store search field, switching to Discover if needed.
    func focusSearch() {
        if !route.showsStoreControls { route = .discover }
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
            let matchesCategory = categoryFilter == .all || style.category == categoryFilter.rawValue
            return matchesCategory
                && style.matches(capability: capabilityFilter)
                && style.matches(searchQuery: searchQuery)
        }
    }

    var libraryStyles: [LyricStyle] {
        LyricStyle.allCases.filter { $0.matches(searchQuery: searchQuery) }
    }

    var inspectedStyle: LyricStyle { browsed }

    func toggle(_ menu: GalleryMenu) { self.menu = self.menu == menu ? nil : menu }

    /// The song playing now, which the playing previews follow.
    var live: LivePreviewSource { LivePreviewSource(engine: engine, monitor: monitor) }

    var heroDemo: StyleDemo {
        StyleDemo(style: browsed, playingSince: settings.reduceMotion ? nil : heroSince,
                  paused: suspended || heroOffscreen || scrolling)
    }

    /// Tiles fall back to their still picture whenever animating one would be wasted or would stutter.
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
        // A late scroll or visibility change must not restart what closing the window stopped.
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
        // The style picked along the way becomes the one in use.
        select()
        settings.onboardingDone = true
        onboarding = false
        restartHero()
        log("onboarding finished with \(browsed.rawValue)")
    }
}
