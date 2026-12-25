import SwiftUI

enum LyricStyle: String, CaseIterable {
    case ship = "Ship"
    case fisheye = "Fisheye"
    case visual = "Visual"
    case fisheyeVisual = "Fisheye Visual"
    case aeroplane = "Aeroplane"
    case stretch = "Stretch"
    case ransomNote = "Ransom Note"
    case ink = "Ink"
    case liquid = "Liquid"
    case codestyle = "Codestyle"
    case codestyleVisual = "Codestyle Visual"
    case branches = "Branches"
    case web = "Web"
    case constellation = "Constellation"
    case departureBoard = "Departure Board"
    case score = "Score"
    case highlighter = "Highlighter"
    case receipt = "Receipt"
    // The "phone screen" styles: each lyric line arrives as a message, a payment, a notification or a map turn.
    case messages = "Messages"
    case money = "Money"
    case notifications = "Notifications"
    case map = "Map"
    case calendar = "Calendar"
    case voiceMemo = "Voice Memo"

    /// These styles show history and react to gaps, so they are drawn for the whole song, not just while a line is sung.
    var drawsWholeSong: Bool {
        switch self {
        case .messages, .money, .notifications, .map, .calendar, .voiceMemo: return true
        default: return false
        }
    }

    /// These cards stay on screen through gaps, dimming like Messages instead of vanishing (`StyleContext.gapPresence`).
    var keepsCardBetweenLines: Bool { self == .departureBoard || self == .receipt }

    /// These styles tint their cards with colours from the album cover.
    var usesArtworkPalette: Bool { self == .money || self == .notifications }

    /// Evens out how much of the screen each style takes at the same Size: a style that is large by nature is scaled
    /// down, a small one up, so all of them fill about the same box (measured with `--render`, see the README).
    var footprint: Double {
        // Each fits a box half the screen wide and 45% tall at 100%. Branches and Constellation are drawn as a line
        // across the whole screen by design, so only their height is matched.
        switch self {
        case .ship: return 0.75
        case .fisheye, .fisheyeVisual, .aeroplane: return 0.98
        case .visual: return 0.99
        case .codestyle, .codestyleVisual: return 0.96
        case .branches: return 0.92
        case .web: return 0.87
        case .constellation: return 0.89
        case .messages: return 1.15
        case .money: return 0.81
        case .notifications: return 1.08
        case .map: return 0.69
        // The newer styles were drawn close to the box already; small words are not blown up past 1.2.
        case .stretch: return 1.2
        case .highlighter: return 1.05
        case .ink: return 1.14
        case .liquid: return 1.1
        case .ransomNote: return 0.85
        // A staff runs across the screen like Branches; trimmed so it still fits at 150%.
        case .score: return 0.85
        case .departureBoard, .receipt, .calendar, .voiceMemo: return 1
        }
    }

    /// The one scale a style draws at: the Size setting times its `footprint`. The Map filling the whole display keeps
    /// its full size and only scales its text.
    func scale(with settings: AppSettings) -> Double {
        self == .map && settings.mapFillsDisplay ? 1 : settings.textScale * footprint
    }

    /// How strongly the whole lyric block slowly sways in 3D (0 = perfectly still).
    var sway: Double {
        switch self {
        case .ship: return 1
        case .visual: return 0.5
        default: return 0
        }
    }
}

enum Layout {
    /// Lyrics live in a band this tall (fraction of the screen), starting `bandTop` from the top.
    static let bandHeight = 0.56
    static let bandTop = 0.28
    static let swayYawDegrees = 16.0, swayYawSpeed = 0.35
    static let swayPitchDegrees = 7.0, swayPitchSpeed = 0.22
    static let swayScale = 0.035, swayScaleSpeed = 0.17
    static let swayPerspective = 0.45
    /// Where the band's centre sits until it is moved, as a fraction of the screen measured from the top left.
    static let defaultCentre = CGPoint(x: 0.5, y: bandTop + bandHeight / 2)
    /// How far past an edge a moved centre may go, as a fraction of the screen. The lyrics follow the Drag Position
    /// card anywhere, even partly off screen (Reset Position brings them back); this only stops a stray value from
    /// sending them somewhere no drag could reach.
    static let overshoot = 0.5

    /// Keeps a moved band within reach. `offset` is a fraction of the screen away from `defaultCentre`.
    static func clampedOffset(_ offset: CGPoint) -> CGPoint {
        func clamp(_ shift: Double, from centre: Double) -> Double { min(max(centre + shift, -overshoot), 1 + overshoot) - centre }
        return CGPoint(x: clamp(offset.x, from: defaultCentre.x), y: clamp(offset.y, from: defaultCentre.y))
    }
}

/// Everything a style needs to draw one frame.
struct StyleContext {
    let line: ActiveLine
    let lyrics: TimedLyrics
    /// Seconds into the song.
    let position: Double
    /// Wall-clock seconds, for motion that runs regardless of the music.
    let clock: Double
    let canvas: CGSize
    let band: CGFloat
    let settings: AppSettings
    /// Size times the style's footprint (`LyricStyle.scale(with:)`); styles scale by this, never by Size directly.
    var scale: Double = 1
    /// What is playing, for styles that show it (empty in previews without a real track).
    var trackTitle = ""
    var trackArtist = ""
    /// A few colours taken from the album cover, for styles that tint cards with it; nil when there is none.
    var artworkPalette: [NSColor]?

    /// The words of the current line that have started; the newest is last.
    var sung: [TimedWord] { Array(line.words.prefix(line.shown)) }
    /// Index in `lyrics.words` of the newest started word of the current line. Lines are consecutive
    /// slices of `words`, so this is exact even when lines overlap in time (duets), where searching
    /// by start time would land in the wrong line.
    var newestWordIndex: Int { lyrics.lines[..<line.index].reduce(0) { $0 + $1.count } + max(1, line.shown) - 1 }
    func font(_ size: CGFloat) -> Font { Font(settings.font.font(size: size) as CTFont) }

    /// The Messages rule for a card kept up through gaps: full while a line is sung, eased down to 55% after 5 s of
    /// quiet, awake again 2 s before the next line, and gone a few seconds after the last one. Before the first line
    /// it is 1, so each style keeps its own entrance.
    var gapPresence: Double {
        let lines = lyrics.lines, index = line.index
        let quiet = position - (line.words.last?.end ?? position)
        guard index + 1 < lines.count else { return 1 - GapDimming.ease((quiet - GapDimming.endAfter) / GapDimming.endRamp) }
        return 1 - GapDimming.dimDepth * GapDimming.ease((quiet - GapDimming.dimAfter) / GapDimming.dimRamp)
            * GapDimming.ease((lines[index + 1][0].start - position - GapDimming.wakeBefore) / GapDimming.wakeRamp)
    }
}

/// The same timings as the Messages style's own dimming.
private enum GapDimming {
    static let dimAfter = 5.0, dimRamp = 2.0, dimDepth = 0.45, wakeBefore = 2.0, wakeRamp = 0.8
    static let endAfter = 4.0, endRamp = 2.5

    /// Clamped smoothstep.
    static func ease(_ value: Double) -> Double { let x = min(max(value, 0), 1); return x * x * (3 - 2 * x) }
}

/// Deterministic value in 0..<1 derived from a seed (usually a word's start time), so each word keeps the
/// same tilt and placement for as long as it is on screen. SplitMix64 finaliser.
func seededUnit(_ seed: Double, salt: UInt64) -> Double {
    var value = seed.bitPattern &* 0x9E37_79B9_7F4A_7C15 &+ salt
    value = (value ^ (value >> 31)) &* 0x94D0_49BB_1331_11EB
    return Double((value ^ (value >> 29)) % 10_000) / 10_000
}

/// Black or white, whichever reads better on `background`.
func contrastColor(on background: NSColor) -> Color {
    let color = background.usingColorSpace(.sRGB) ?? background
    let luma = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
    return luma > 0.55 ? .black : .white
}

/// The slow 3D drift of the whole lyric block. Skipped entirely for styles that stay still.
private struct Sway: ViewModifier {
    let amount: Double
    let clock: Double

    func body(content: Content) -> some View {
        if amount == 0 {
            content
        } else {
            content
                .rotation3DEffect(.degrees(sin(clock * Layout.swayYawSpeed) * Layout.swayYawDegrees * amount),
                                  axis: (x: 0, y: 1, z: 0), perspective: Layout.swayPerspective)
                .rotation3DEffect(.degrees(sin(clock * Layout.swayPitchSpeed) * Layout.swayPitchDegrees * amount),
                                  axis: (x: 1, y: 0, z: 0), perspective: Layout.swayPerspective)
                .scaleEffect(1 + sin(clock * Layout.swayScaleSpeed) * Layout.swayScale * amount)
        }
    }
}

/// Which displays the overlay currently gives up to the Sonic window, so lyrics never sit on top of it.
final class OverlayPresence: ObservableObject {
    @Published var yielding: Set<UInt32> = []
    /// Nothing has played for a while, so the lyrics are put away instead of hanging on the paused line.
    @Published var idle = false
    /// Whether the Mac is currently on the lock screen.
    @Published var locked = false
    /// Master toggle controlled by the circular bottom-right lock-screen button (hides lyrics + blur + cover together).
    @Published var lockScreenHidden = false
    /// Brief toast banner shown when a new song starts (only when Track-Change Toast is enabled).
    @Published var toastTrack: Track?
    /// True when the unlocked overlay is hidden because another app is fullscreen.
    @Published var hiddenForFullscreen = false
    /// True when Battery-Saver mode is actively throttling animations.
    @Published var batterySaverActive = false
}

/// One frame of a style, placed in the lyric band of a screen-sized canvas. The live overlay and the
/// window's previews both draw through this, so a preview cannot drift from the real thing.
struct LyricStage: View {
    let style: LyricStyle
    let lyrics: TimedLyrics?
    let position: Double
    let clock: Double
    let size: CGSize
    let settings: AppSettings
    var trackTitle = ""
    var trackArtist = ""
    var artworkPalette: [NSColor]?
    /// Where the user moved the lyrics, as a fraction of the screen; previews in the window leave it at zero.
    var offset = CGPoint.zero

    var body: some View {
        let band = size.height * Layout.bandHeight
        Group {
            // Nothing is drawn without lyrics, and most styles draw nothing before the first word or in a long gap.
            if let lyrics, let line = lyrics.line(at: position, alwaysDrawn: style.drawsWholeSong || style.keepsCardBetweenLines || style == .aeroplane) {
                styleView(style, StyleContext(line: line, lyrics: lyrics, position: position, clock: clock, canvas: size,
                                              band: band, settings: settings, scale: style.scale(with: settings),
                                              trackTitle: trackTitle, trackArtist: trackArtist, artworkPalette: artworkPalette))
            }
        }
        .frame(width: size.width, height: band)
        .modifier(Sway(amount: style.sway, clock: clock))
        .position(x: size.width * (Layout.defaultCentre.x + offset.x), y: size.height * (Layout.defaultCentre.y + offset.y))
    }
}

struct LyricOverlayView: View {
    @ObservedObject var engine: LyricEngine
    @ObservedObject var monitor: NowPlayingMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var artwork: ArtworkColorSync
    @ObservedObject var presence: OverlayPresence
    /// The display this overlay covers; nil in tools that draw it without a screen.
    var display: UInt32?
    /// When false, the bottom-left player card is hosted in its own interactive window so its seek slider can be dragged.
    var embedBadge = true

    var body: some View {
        GeometryReader { geometry in
            let showFullscreenBackdrop = OverlayRules.shouldShowFullscreenBackdrop(
                locked: presence.locked,
                showWhenUnlocked: settings.showWhenUnlocked,
                albumBackdrop: settings.albumBackdrop,
                ambientFullscreen: settings.ambientFullscreen
            )
            let pausedPlayback = !monitor.isPlaying || presence.idle || (presence.locked && presence.lockScreenHidden)
            ZStack {
                if showFullscreenBackdrop, let backdrop = artwork.rawBackdrop ?? artwork.blurredBackdrop {
                    AlbumBackdropView(image: backdrop,
                                      blurredImage: artwork.blurredBackdrop,
                                      track: artwork.backdropTrack,
                                      palette: artwork.palette,
                                      clockStyle: settings.clockStyle,
                                      opacity: settings.backdropOpacity,
                                      blurRadius: settings.backdropBlur,
                                      reduceMotion: settings.reduceMotion,
                                      isPaused: pausedPlayback,
                                      isPlaying: monitor.isPlaying,
                                      showClock: presence.locked)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                }
                // Redrawing every frame is only needed while lyrics or active playback visuals can be seen; otherwise the overlay costs nothing.
                let activePlayback = monitor.isPlaying && !isYielding && !presence.idle && !(presence.locked && presence.lockScreenHidden)
                let hasPlaybackVisual = OverlayRules.hasPlaybackVisual(
                    hasTrack: monitor.track != nil,
                    locked: presence.locked,
                    showWhenUnlocked: settings.showWhenUnlocked,
                    albumBackdrop: settings.albumBackdrop,
                    ambientFullscreen: settings.ambientFullscreen,
                    extraTrackBadge: settings.extraTrackBadge,
                    extraProgressBar: settings.extraProgressBar
                )
                let animate = activePlayback && (engine.lyrics != nil || hasPlaybackVisual)
                let adaptiveShadow = settings.extraAdaptiveContrast ? min(0.85, max(0.32, artwork.backdropLuminance * 0.95)) : 0.32
                TimelineView(.animation(paused: !animate)) { timeline in
                    let position = engine.position(at: timeline.date)
                    let clock = timeline.date.timeIntervalSinceReferenceDate
                    let cadence = SupersonicSpeed.cadenceProfile(in: engine.lyrics, at: position)
                    let phaseTime = engine.lyrics != nil
                        ? SupersonicSpeed.integratedPhaseTime(in: engine.lyrics, at: position)
                        : clock * SupersonicSpeed.minSpeedMultiplier
                    ZStack {
                        if settings.extraAdaptiveContrast && showFullscreenBackdrop && artwork.backdropLuminance > 0.58 {
                            Color.black.opacity(min(0.28, (artwork.backdropLuminance - 0.55) * 0.65))
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .allowsHitTesting(false)
                        }
                        if settings.supersonicEffect && monitor.isPlaying && !settings.reduceMotion && !presence.batterySaverActive {
                            SupersonicLinesView(
                                cadence: cadence,
                                phaseTime: phaseTime,
                                isPlaying: monitor.isPlaying,
                                originYRatio: showFullscreenBackdrop ? 0.38 : 0.42,
                                amountScale: settings.particleAmount
                            )
                            .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                        LyricStage(style: settings.style, lyrics: engine.lyrics, position: position,
                                   clock: clock, size: geometry.size, settings: settings,
                                   trackTitle: monitor.track?.title ?? "", trackArtist: monitor.track?.artist ?? "",
                                   artworkPalette: artwork.palette, offset: settings.lyricOffset(for: settings.style))
                            .shadow(color: settings.extraAdaptiveContrast ? .black.opacity(adaptiveShadow * 0.55) : .clear, radius: 10, y: 2)

                        // Instrumental interlude dots during long silent gaps / intros / outros
                        if settings.extraInterludeDots, monitor.isPlaying, let lyrics = engine.lyrics,
                           let gap = lyrics.timeUntilNextLine(at: position), gap > 2.5 {
                            InterludeDotsView(clock: clock, animated: !settings.reduceMotion && !presence.batterySaverActive)
                                .position(x: geometry.size.width * Layout.defaultCentre.x,
                                          y: geometry.size.height * Layout.defaultCentre.y)
                        }

                        // Next-line preview gently tucked below the main lyric band
                        if settings.extraNextLinePreview, let lyrics = engine.lyrics,
                           let nextLine = lyrics.nextLine(at: position), !nextLine.isEmpty,
                           lyrics.activeLine(at: position) != nil {
                            NextLinePreviewView(text: nextLine, shadowStrength: adaptiveShadow)
                                .position(x: geometry.size.width * Layout.defaultCentre.x,
                                          y: geometry.size.height * (Layout.defaultCentre.y + Layout.bandHeight * 0.48))
                        }

                        // Track badge & optional progress bar (anchored bottom-left, away from lock-screen toggle & notch)
                        if embedBadge, (settings.extraTrackBadge || settings.extraProgressBar), let track = monitor.track {
                            Group {
                                if settings.extraTrackBadge {
                                    TrackBadgeView(
                                        artwork: artwork.rawBackdrop ?? artwork.blurredBackdrop,
                                        blurredArtwork: artwork.blurredBackdrop,
                                        palette: artwork.palette,
                                        track: track,
                                        showProgress: settings.extraProgressBar,
                                        position: position,
                                        duration: track.duration,
                                        isPlaying: monitor.isPlaying,
                                        reduceMotion: settings.reduceMotion,
                                        clock: clock
                                    )
                                } else {
                                    ProgressBarView(position: position, duration: track.duration)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .modifier(GlassSurface(shape: Capsule(), tint: StudioPalette.glassTintDark))
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .padding(.leading, 28)
                            .padding(.bottom, 26)
                        }
                    }
                }

                // Quick track-change toast (independent of lyrics)
                if settings.extraTrackToast, let toastTrack = presence.toastTrack {
                    TrackToastView(artwork: artwork.rawBackdrop ?? artwork.blurredBackdrop, track: toastTrack)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .padding(.top, 52)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .ignoresSafeArea()
        // Fades away quickly when music stops, locked-screen button hides it, unlocked mode is off, or fullscreen app active.
        .opacity(OverlayRules.isContentHidden(
            locked: presence.locked,
            idle: presence.idle,
            lockScreenHidden: presence.lockScreenHidden,
            showWhenUnlocked: settings.showWhenUnlocked,
            ambientFullscreen: settings.ambientFullscreen,
            hideInFullscreen: settings.extraHideInFullscreen,
            fullscreenAppActive: presence.hiddenForFullscreen
        ) ? 0 : 1)
        .animation(.easeInOut(duration: 0.30), value: presence.idle)
        .animation(.easeInOut(duration: 0.25), value: presence.lockScreenHidden)
        .animation(.easeInOut(duration: 0.25), value: presence.hiddenForFullscreen)
        .animation(settings.reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.85), value: presence.toastTrack)
    }

    private var isYielding: Bool { display.map(presence.yielding.contains) ?? false }
}

/// Interactive bottom-left Now Playing card window with a draggable seek slider.
struct FloatingTrackBadgeWindowView: View {
    @ObservedObject var engine: LyricEngine
    @ObservedObject var monitor: NowPlayingMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var artwork: ArtworkColorSync
    @ObservedObject var presence: OverlayPresence

    var body: some View {
        let hidden = OverlayRules.isContentHidden(
            locked: presence.locked,
            idle: presence.idle,
            lockScreenHidden: presence.lockScreenHidden,
            showWhenUnlocked: settings.showWhenUnlocked,
            ambientFullscreen: settings.ambientFullscreen,
            hideInFullscreen: settings.extraHideInFullscreen,
            fullscreenAppActive: presence.hiddenForFullscreen
        )
        Group {
            if !hidden, (settings.extraTrackBadge || settings.extraProgressBar), let track = monitor.track {
                TimelineView(.animation(paused: !monitor.isPlaying || presence.idle)) { timeline in
                    let position = min(max(0, monitor.anchor.position(at: timeline.date)), max(0, track.duration))
                    let clock = timeline.date.timeIntervalSinceReferenceDate
                    if settings.extraTrackBadge {
                        TrackBadgeView(
                            artwork: artwork.rawBackdrop ?? artwork.blurredBackdrop,
                            blurredArtwork: artwork.blurredBackdrop,
                            palette: artwork.palette,
                            track: track,
                            showProgress: settings.extraProgressBar,
                            position: position,
                            duration: track.duration,
                            isPlaying: monitor.isPlaying,
                            reduceMotion: settings.reduceMotion,
                            clock: clock,
                            onSeek: { engine.seek(to: $0) }
                        )
                    } else {
                        ProgressBarView(
                            position: position,
                            duration: track.duration,
                            onSeek: { engine.seek(to: $0) }
                        )
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .modifier(GlassSurface(shape: Capsule(), tint: StudioPalette.glassTintDark, interactive: true))
                    }
                }
                .padding(.leading, 16)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: presence.idle)
        .animation(.easeInOut(duration: 0.25), value: presence.lockScreenHidden)
    }
}

/// The little picture that accompanies a word in the "Visual" styles.
struct WordIcon: View {
    let visual: WordVisual
    let size: CGFloat
    let color: Color
    /// Seconds since the word it belongs to started. Drives the entrance flourish without view state
    /// (the @State macro needs full Xcode, and this builds with the command-line tools alone).
    let age: Double

    var body: some View {
        let arrived = age > 0.03
        Group {
            switch visual {
            case .emoji(let character):
                Text(character)
                    .font(.system(size: size))
                    .rotationEffect(.degrees(arrived ? 0 : -14))
                    .animation(.spring(response: 0.3, dampingFraction: 0.25), value: arrived)
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(color)
                    .symbolEffect(.wiggle, options: .speed(1.5), value: arrived)
            }
        }
        .transition(.scale(scale: 0.2).combined(with: .opacity))
    }
}
