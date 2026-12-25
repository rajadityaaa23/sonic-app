import AppKit
import Combine

enum LyricFlowDirection: String, CaseIterable, Identifiable {
    case forwardToBackward = "Forward to Backward"
    case backwardToForward = "Backward to Forward"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .forwardToBackward: return "Fwd → Back"
        case .backwardToForward: return "Back → Fwd"
        }
    }

    var subtitle: String {
        switch self {
        case .forwardToBackward: return "Lyrics pull back toward the horizon"
        case .backwardToForward: return "Lyrics glide forward toward you"
        }
    }

    var symbol: String {
        switch self {
        case .forwardToBackward: return "arrow.down.forward.and.arrow.up.backward"
        case .backwardToForward: return "arrow.up.backward.and.arrow.down.forward"
        }
    }
}

enum LyricFont: String, CaseIterable {
    case sfPro = "SF Pro"
    case sfRounded = "SF Rounded"
    case newYork = "New York"
    case helveticaNeue = "Helvetica Neue"
    case avenirNext = "Avenir Next"
    case futura = "Futura"
    case didot = "Didot"

    func font(size: CGFloat) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: .semibold)
        func designed(_ design: NSFontDescriptor.SystemDesign) -> NSFont {
            system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        }
        switch self {
        case .sfPro: return system
        case .sfRounded: return designed(.rounded)
        case .newYork: return designed(.serif)
        case .helveticaNeue: return NSFont(name: "HelveticaNeue-Bold", size: size) ?? system
        case .avenirNext: return NSFont(name: "AvenirNext-Bold", size: size) ?? system
        case .futura: return NSFont(name: "Futura-Bold", size: size) ?? system
        case .didot: return NSFont(name: "Didot-Bold", size: size) ?? system
        }
    }
}

enum ColorSlot: String, CaseIterable {
    case text, highlight, secondary

    var title: String {
        switch self {
        case .text: return "Lyric Text"
        case .highlight: return "Highlight"
        case .secondary: return "Secondary Text"
        }
    }

    var defaultColor: NSColor { self == .secondary ? NSColor.white.withAlphaComponent(0.7) : .white }
    var defaultsKey: String { "color.\(rawValue)" }
}

extension NSColor {
    /// "#RRGGBBAA" in sRGB.
    var hexString: String {
        let color = usingColorSpace(.sRGB) ?? .white
        func byte(_ component: CGFloat) -> Int { Int((component * 255).rounded()) }
        return String(format: "#%02X%02X%02X%02X", byte(color.redComponent), byte(color.greenComponent),
                      byte(color.blueComponent), byte(color.alphaComponent))
    }

    convenience init?(hex: String) {
        let digits = hex.trimmingCharacters(in: .whitespaces).drop { $0 == "#" }
        guard digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 24 & 0xFF) / 255, green: CGFloat(value >> 16 & 0xFF) / 255,
                  blue: CGFloat(value >> 8 & 0xFF) / 255, alpha: CGFloat(value & 0xFF) / 255)
    }
}

/// User preferences, persisted in UserDefaults and observed by the overlay views.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    static let textScaleRange = 0.25...1.5
    /// Seconds added to the lyric clock; positive shows lyrics earlier.
    static let syncOffsetRange = -1.0...1.0
    static let backdropOpacityRange = 0.0...1.0
    static let backdropBlurRange = 0.0...24.0
    static let particleAmountRange = 0.25...2.5

    private enum Key {
        static let style = "lyricStyle", font = "lyricFont", textScale = "textScale", syncOffset = "syncOffset"
        static let lyricFlowDirection = "lyricFlowDirection"
        static let autoSyncColors = "autoSyncColors", keepScreenAwake = "keepScreenAwake"
        static let showWhenUnlocked = "showWhenUnlocked", albumBackdrop = "albumBackdrop", disabledDisplays = "disabledDisplays"
        static let ambientFullscreen = "ambientFullscreen"
        static let backdropOpacity = "backdropOpacity", backdropBlur = "backdropBlur"
        static let clockStyle = "lockClockStyle", supersonicEffect = "supersonicEffect"
        static let particleAmount = "particleAmount"
        static let mapIn3D = "mapIn3D", mapFillsDisplay = "mapFillsDisplay"
        static let pinnedStyles = "pinnedStyles", onboardingDone = "onboardingDone"
        static let lyricOffsetX = "lyricOffsetX", lyricOffsetY = "lyricOffsetY"
        static let perTrackSyncOffsets = "perTrackSyncOffsets"
        // Renamed in 0.4.9 so copies that had only the easily missed 0.4.8 panel see the notes again, in the pop-up.
        static let lastSeenVersion = "whatsNewSeenVersion"
    }

    private let defaults = UserDefaults.standard

    @Published var style: LyricStyle { didSet { defaults.set(style.rawValue, forKey: Key.style); log("style → \(style.rawValue)") } }
    @Published var lyricFlowDirection: LyricFlowDirection {
        didSet {
            defaults.set(lyricFlowDirection.rawValue, forKey: Key.lyricFlowDirection)
            log("lyricFlow → \(lyricFlowDirection.rawValue)")
        }
    }
    @Published var font: LyricFont { didSet { defaults.set(font.rawValue, forKey: Key.font); log("font → \(font.rawValue)") } }
    @Published var textScale: Double { didSet { defaults.set(textScale, forKey: Key.textScale) } }
    @Published var syncOffset: Double { didSet { defaults.set(syncOffset, forKey: Key.syncOffset) } }
    @Published var keepScreenAwake: Bool { didSet { defaults.set(keepScreenAwake, forKey: Key.keepScreenAwake) } }
    @Published var showWhenUnlocked: Bool { didSet { defaults.set(showWhenUnlocked, forKey: Key.showWhenUnlocked) } }
    @Published var albumBackdrop: Bool { didSet { defaults.set(albumBackdrop, forKey: Key.albumBackdrop) } }
    @Published var ambientFullscreen: Bool { didSet { defaults.set(ambientFullscreen, forKey: Key.ambientFullscreen) } }
    @Published var backdropOpacity: Double { didSet { defaults.set(backdropOpacity, forKey: Key.backdropOpacity) } }
    @Published var backdropBlur: Double { didSet { defaults.set(backdropBlur, forKey: Key.backdropBlur) } }
    @Published var clockStyle: LockClockStyle { didSet { defaults.set(clockStyle.rawValue, forKey: Key.clockStyle) } }
    @Published var supersonicEffect: Bool { didSet { defaults.set(supersonicEffect, forKey: Key.supersonicEffect) } }
    /// Multiplier for the max particle count (0.25x...2.5x); actual count still auto-scales with lyric speed.
    @Published var particleAmount: Double { didSet { defaults.set(particleAmount, forKey: Key.particleAmount) } }
    // Extra Features (12 persisted ON/OFF toggles, also exposed in Studio → Extra Features & menu bar submenu)
    @Published var extraMenuBarLyrics: Bool { didSet { defaults.set(extraMenuBarLyrics, forKey: ExtraFeatureID.menuBarLyrics.rawValue) } }
    @Published var extraTrackBadge: Bool { didSet { defaults.set(extraTrackBadge, forKey: ExtraFeatureID.trackBadge.rawValue) } }
    @Published var extraProgressBar: Bool { didSet { defaults.set(extraProgressBar, forKey: ExtraFeatureID.progressBar.rawValue) } }
    @Published var extraTrackToast: Bool { didSet { defaults.set(extraTrackToast, forKey: ExtraFeatureID.trackToast.rawValue) } }
    @Published var extraAdaptiveContrast: Bool { didSet { defaults.set(extraAdaptiveContrast, forKey: ExtraFeatureID.adaptiveContrast.rawValue) } }
    @Published var extraNextLinePreview: Bool { didSet { defaults.set(extraNextLinePreview, forKey: ExtraFeatureID.nextLinePreview.rawValue) } }
    @Published var extraInterludeDots: Bool { didSet { defaults.set(extraInterludeDots, forKey: ExtraFeatureID.interludeDots.rawValue) } }
    @Published var extraQuickCopyExport: Bool { didSet { defaults.set(extraQuickCopyExport, forKey: ExtraFeatureID.quickCopyExport.rawValue) } }
    @Published var extraPerTrackSync: Bool { didSet { defaults.set(extraPerTrackSync, forKey: ExtraFeatureID.perTrackSync.rawValue) } }
    @Published var extraSleepTimer: Bool { didSet { defaults.set(extraSleepTimer, forKey: ExtraFeatureID.sleepTimer.rawValue) } }
    @Published var extraHideInFullscreen: Bool { didSet { defaults.set(extraHideInFullscreen, forKey: ExtraFeatureID.hideInFullscreen.rawValue) } }
    @Published var extraBatterySaver: Bool { didSet { defaults.set(extraBatterySaver, forKey: ExtraFeatureID.batterySaver.rawValue) } }
    /// Map style: tilt the city in 3D, or look straight down.
    @Published var mapIn3D: Bool { didSet { defaults.set(mapIn3D, forKey: Key.mapIn3D) } }
    /// Map style: make the whole display the map, or keep it a rounded window.
    @Published var mapFillsDisplay: Bool { didSet { defaults.set(mapFillsDisplay, forKey: Key.mapFillsDisplay) } }
    /// Styles kept in the status-bar menu for quick switching. No limit on how many.
    /// Starred styles: the menu bar menu lists only these when there are any. Stored under the old "pinned" key, so
    /// styles pinned before Favourites existed carry over.
    @Published private(set) var favouriteStyles: Set<LyricStyle> {
        didSet { defaults.set(Self.rawPins(favouriteStyles), forKey: Key.pinnedStyles) }
    }
    /// Where the lyrics were moved to, as a fraction of the screen away from the middle (Move Lyrics in the menu).
    /// Set it through `Layout.clampedOffset` so the lyrics can never be lost off screen.
    @Published var lyricOffset: CGPoint {
        didSet {
            defaults.set(lyricOffset.x, forKey: Key.lyricOffsetX)
            defaults.set(lyricOffset.y, forKey: Key.lyricOffsetY)
        }
    }
    /// The Map style filling the whole display has nowhere to move to, so it stays put.
    func lyricOffset(for style: LyricStyle) -> CGPoint { style == .map && mapFillsDisplay ? .zero : lyricOffset }
    /// False until the first-run introduction in the window has been finished once.
    @Published var onboardingDone: Bool { didSet { defaults.set(onboardingDone, forKey: Key.onboardingDone) } }
    /// The version whose What's New was last shown, or that this Mac started on. Nil in copies from before 0.4.9.
    var lastSeenVersion: String? {
        get { defaults.string(forKey: Key.lastSeenVersion) }
        set { defaults.set(newValue, forKey: Key.lastSeenVersion) }
    }
    /// The system "Reduce motion" accessibility setting; styles drop their decorative wobble when it is on.
    var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    @Published var disabledDisplays: Set<UInt32> {
        didSet { defaults.set(disabledDisplays.map(String.init).sorted(), forKey: Key.disabledDisplays) }
    }
    @Published var autoSyncColors: Bool {
        didSet {
            defaults.set(autoSyncColors, forKey: Key.autoSyncColors)
            // Album-art colours are never persisted, so switching off restores the hand-picked ones.
            if !autoSyncColors { reloadStoredColors() }
        }
    }
    /// The colours currently on screen: the stored ones, or album-art colours while auto sync is on.
    @Published private(set) var textColor = ColorSlot.text.defaultColor
    @Published private(set) var highlightColor = ColorSlot.highlight.defaultColor
    @Published private(set) var secondaryColor = ColorSlot.secondary.defaultColor
    /// True while the colours on screen come from album art instead of the stored ones.
    private var showsAccent = false

    private init() {
        let defaults = UserDefaults.standard
        func bool(_ key: String, default fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        func clamped(_ key: String, _ range: ClosedRange<Double>, default fallback: Double) -> Double {
            guard let raw = defaults.object(forKey: key) as? Double, raw.isFinite else { return fallback }
            return min(max(raw, range.lowerBound), range.upperBound)
        }
        style = defaults.string(forKey: Key.style).flatMap(LyricStyle.init(rawValue:)) ?? LyricStyle.allCases[0]
        lyricFlowDirection = defaults.string(forKey: Key.lyricFlowDirection).flatMap(LyricFlowDirection.init(rawValue:)) ?? .backwardToForward
        font = defaults.string(forKey: Key.font).flatMap(LyricFont.init(rawValue:)) ?? .sfPro
        textScale = clamped(Key.textScale, Self.textScaleRange, default: 1)
        syncOffset = clamped(Key.syncOffset, Self.syncOffsetRange, default: 0)
        keepScreenAwake = bool(Key.keepScreenAwake, default: true)
        showWhenUnlocked = bool(Key.showWhenUnlocked, default: true)
        albumBackdrop = bool(Key.albumBackdrop, default: true)
        ambientFullscreen = bool(Key.ambientFullscreen, default: false)
        backdropOpacity = clamped(Key.backdropOpacity, Self.backdropOpacityRange, default: 0.75)
        backdropBlur = clamped(Key.backdropBlur, Self.backdropBlurRange, default: 5.0)
        clockStyle = defaults.string(forKey: Key.clockStyle).flatMap(LockClockStyle.init(rawValue:)) ?? .liquidRetina
        supersonicEffect = bool(Key.supersonicEffect, default: true)
        particleAmount = clamped(Key.particleAmount, Self.particleAmountRange, default: 1.0)
        extraMenuBarLyrics = bool(ExtraFeatureID.menuBarLyrics.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .menuBarLyrics).defaultValue)
        extraTrackBadge = bool(ExtraFeatureID.trackBadge.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .trackBadge).defaultValue)
        extraProgressBar = bool(ExtraFeatureID.progressBar.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .progressBar).defaultValue)
        extraTrackToast = bool(ExtraFeatureID.trackToast.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .trackToast).defaultValue)
        extraAdaptiveContrast = bool(ExtraFeatureID.adaptiveContrast.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .adaptiveContrast).defaultValue)
        extraNextLinePreview = bool(ExtraFeatureID.nextLinePreview.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .nextLinePreview).defaultValue)
        extraInterludeDots = bool(ExtraFeatureID.interludeDots.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .interludeDots).defaultValue)
        extraQuickCopyExport = bool(ExtraFeatureID.quickCopyExport.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .quickCopyExport).defaultValue)
        extraPerTrackSync = bool(ExtraFeatureID.perTrackSync.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .perTrackSync).defaultValue)
        extraSleepTimer = bool(ExtraFeatureID.sleepTimer.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .sleepTimer).defaultValue)
        extraHideInFullscreen = bool(ExtraFeatureID.hideInFullscreen.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .hideInFullscreen).defaultValue)
        extraBatterySaver = bool(ExtraFeatureID.batterySaver.rawValue, default: ExtraFeatureDescriptor.descriptor(for: .batterySaver).defaultValue)
        mapIn3D = bool(Key.mapIn3D, default: true)
        mapFillsDisplay = bool(Key.mapFillsDisplay, default: false)
        autoSyncColors = bool(Key.autoSyncColors, default: false)
        disabledDisplays = Set((defaults.stringArray(forKey: Key.disabledDisplays) ?? []).compactMap(UInt32.init))
        favouriteStyles = Self.pins(from: defaults.stringArray(forKey: Key.pinnedStyles) ?? [])
        onboardingDone = bool(Key.onboardingDone, default: false)
        lyricOffset = Layout.clampedOffset(CGPoint(x: defaults.double(forKey: Key.lyricOffsetX), y: defaults.double(forKey: Key.lyricOffsetY)))
        reloadStoredColors()
    }

    func color(_ slot: ColorSlot) -> NSColor {
        switch slot {
        case .text: return textColor
        case .highlight: return highlightColor
        case .secondary: return secondaryColor
        }
    }

    func storedColor(_ slot: ColorSlot) -> NSColor {
        defaults.string(forKey: slot.defaultsKey).flatMap(NSColor.init(hex:)) ?? slot.defaultColor
    }

    func setColor(_ color: NSColor, for slot: ColorSlot) {
        defaults.set(color.hexString, forKey: slot.defaultsKey)
        show(color, in: slot)
    }

    func resetColors() {
        ColorSlot.allCases.forEach { defaults.removeObject(forKey: $0.defaultsKey) }
        // Album-art colours stay up; only the hand-picked ones underneath them were reset.
        if !showsAccent { reloadStoredColors() }
    }

    /// Derives the three lyric colours from an album-art accent, without persisting them.
    func applyAccent(_ accent: NSColor) {
        let color = accent.usingColorSpace(.sRGB) ?? accent
        // Lift dark accents: lyrics sit on arbitrary wallpapers and must stay readable.
        let highlight = NSColor(hue: color.hueComponent, saturation: color.saturationComponent,
                                brightness: max(color.brightnessComponent, 0.75), alpha: 1)
        let text = NSColor(hue: color.hueComponent, saturation: min(color.saturationComponent, 0.45), brightness: 1, alpha: 1)
        show(highlight, in: .highlight)
        show(text, in: .text)
        show(text.withAlphaComponent(0.7), in: .secondary)
        showsAccent = true
    }

    /// Back to the hand-picked colours (for a track without usable artwork).
    func clearAccent() { reloadStoredColors() }

    func toggleDisplay(_ id: UInt32) {
        disabledDisplays = disabledDisplays.symmetricDifference([id])
        log("display \(id) → \(disabledDisplays.contains(id) ? "off" : "on")")
    }

    // MARK: Favourite styles

    static func pins(from names: [String]) -> Set<LyricStyle> { Set(names.compactMap(LyricStyle.init(rawValue:))) }

    /// Stored in gallery order so the saved list reads the same however the set happens to iterate.
    static func rawPins(_ pins: Set<LyricStyle>) -> [String] { LyricStyle.allCases.filter(pins.contains).map(\.rawValue) }

    static func togglingPin(_ style: LyricStyle, in pins: Set<LyricStyle>) -> Set<LyricStyle> { pins.symmetricDifference([style]) }

    /// What the status-bar menu lists. With favourites, only those, plus the style in use when it is not one of them,
    /// so the menu stays short however many styles there are. With none yet, every style, grouped as in the window.
    static func menuGroups(favourites: Set<LyricStyle>, current: LyricStyle) -> [(title: String, styles: [LyricStyle])] {
        let favouriteGroup = LyricStyle.allCases.filter(favourites.contains)
        guard favouriteGroup.isEmpty else {
            return [(title: "Favourites", styles: favouriteGroup)] + (favourites.contains(current) ? [] : [(title: "In Use", styles: [current])])
        }
        let categories = LyricStyle.allCases.map(\.category).reduce(into: [String]()) { order, category in
            if !order.contains(category) { order.append(category) }
        }
        let byCategory = categories.map { category in (title: category, styles: LyricStyle.allCases.filter { $0.category == category }) }
        return byCategory
    }

    /// The style the Next style shortcut moves to: through the favourites when there are any, otherwise through every
    /// style in the menu's order, starting over at the end. From a style outside the list it goes to the first.
    static func nextStyle(after current: LyricStyle, favourites: Set<LyricStyle>) -> LyricStyle {
        let order = favourites.isEmpty ? menuGroups(favourites: [], current: current).flatMap(\.styles)
                                       : LyricStyle.allCases.filter(favourites.contains)
        guard let index = order.firstIndex(of: current) else { return order.first ?? current }
        return order[(index + 1) % order.count]
    }

    func toggleFavourite(_ style: LyricStyle) {
        favouriteStyles = Self.togglingPin(style, in: favouriteStyles)
        log("favourite \(style.rawValue) → \(favouriteStyles.contains(style) ? "on" : "off")")
    }

    // MARK: Extra Features

    func isExtraEnabled(_ id: ExtraFeatureID) -> Bool {
        switch id {
        case .menuBarLyrics: return extraMenuBarLyrics
        case .trackBadge: return extraTrackBadge
        case .progressBar: return extraProgressBar
        case .trackToast: return extraTrackToast
        case .adaptiveContrast: return extraAdaptiveContrast
        case .nextLinePreview: return extraNextLinePreview
        case .interludeDots: return extraInterludeDots
        case .quickCopyExport: return extraQuickCopyExport
        case .perTrackSync: return extraPerTrackSync
        case .sleepTimer: return extraSleepTimer
        case .hideInFullscreen: return extraHideInFullscreen
        case .batterySaver: return extraBatterySaver
        }
    }

    func setExtraEnabled(_ id: ExtraFeatureID, _ enabled: Bool) {
        switch id {
        case .menuBarLyrics: extraMenuBarLyrics = enabled
        case .trackBadge: extraTrackBadge = enabled
        case .progressBar: extraProgressBar = enabled
        case .trackToast: extraTrackToast = enabled
        case .adaptiveContrast: extraAdaptiveContrast = enabled
        case .nextLinePreview: extraNextLinePreview = enabled
        case .interludeDots: extraInterludeDots = enabled
        case .quickCopyExport: extraQuickCopyExport = enabled
        case .perTrackSync: extraPerTrackSync = enabled
        case .sleepTimer: extraSleepTimer = enabled
        case .hideInFullscreen: extraHideInFullscreen = enabled
        case .batterySaver: extraBatterySaver = enabled
        }
        log("extra \(id.rawValue) → \(enabled ? "on" : "off")")
    }

    func toggleExtra(_ id: ExtraFeatureID) {
        setExtraEnabled(id, !isExtraEnabled(id))
    }

    func resetExtraFeatures() {
        for descriptor in ExtraFeatureDescriptor.all {
            setExtraEnabled(descriptor.id, descriptor.defaultValue)
        }
    }

    func setAllExtraFeatures(_ on: Bool) {
        for descriptor in ExtraFeatureDescriptor.all {
            setExtraEnabled(descriptor.id, on)
        }
    }

    // MARK: Per-Track Sync Offset Memory

    static let maxPerTrackSyncEntries = 500

    static func trackSyncKey(for track: Track) -> String {
        "\(track.artist.lowercased())\u{0}\(track.title.lowercased())"
    }

    static func storePerTrackOffset(_ offset: Double, for key: String,
                                    in dict: [String: Double], maxEntries: Int = maxPerTrackSyncEntries) -> [String: Double] {
        var next = dict
        if offset == 0 {
            next.removeValue(forKey: key)
            return next
        }
        next[key] = offset
        if next.count > maxEntries {
            let overflow = next.count - maxEntries
            for oldKey in next.keys.sorted().prefix(overflow) { next.removeValue(forKey: oldKey) }
        }
        return next
    }

    func perTrackSyncOffset(for track: Track) -> Double {
        let dict = defaults.dictionary(forKey: Key.perTrackSyncOffsets) as? [String: Double] ?? [:]
        return dict[Self.trackSyncKey(for: track)] ?? 0
    }

    func setPerTrackSyncOffset(_ offset: Double, for track: Track) {
        let existing = defaults.dictionary(forKey: Key.perTrackSyncOffsets) as? [String: Double] ?? [:]
        let updated = Self.storePerTrackOffset(offset, for: Self.trackSyncKey(for: track), in: existing)
        defaults.set(updated, forKey: Key.perTrackSyncOffsets)
    }

    private func reloadStoredColors() {
        ColorSlot.allCases.forEach { show(storedColor($0), in: $0) }
        showsAccent = false
    }

    private func show(_ color: NSColor, in slot: ColorSlot) {
        switch slot {
        case .text: textColor = color
        case .highlight: highlightColor = color
        case .secondary: secondaryColor = color
        }
    }
}
