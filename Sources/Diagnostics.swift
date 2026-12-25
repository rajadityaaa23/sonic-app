import AppKit
import SwiftUI

/// Command-line helpers for checking the app without playing music:
///   Sonic --lyrics "<artist>" "<title>" <seconds>     look a song up and report what was found
///   Sonic --render "<style name>" <output.png> [seconds]   draw one frame of a style with sample lyrics
enum Diagnostics {
    static let sampleLine = ["Paint", "the", "quiet", "harbour,", "every", "lamp", "still", "burning"]

    static func lookUp(artist: String, title: String, seconds: Double) {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            let lyrics = await LyricsProvider().lyrics(for: Track(title: title, artist: artist, duration: seconds))
            if let lyrics {
                print("\(lyrics.tier.rawValue): \(lyrics.words.count) words in \(lyrics.lines.count) lines")
                for line in lyrics.lines.prefix(3) {
                    print(String(format: "  %6.2fs  ", line[0].start) + line.map(\.text).joined(separator: " "))
                }
            } else {
                print("no lyrics found")
            }
            done.signal()
        }
        done.wait()
    }

    /// Sample lyrics: six lines starting at 1, 5, 9, 13, 15.5 and 30 s, words 0.4 s apart ("harbour," held longer).
    static let sampleLyrics: TimedLyrics = {
        func line(_ texts: [String], from start: Double, number: Int) -> [TimedWord] {
            texts.enumerated().map { index, text in
                let wordStart = start + Double(index) * 0.4
                return TimedWord(text: text, start: wordStart, end: wordStart + (text.hasSuffix(",") ? 0.9 : 0.35), line: number)
            }
        }
        // Lines 0-1 run back to back; then come a short pause, a quick pair, and a long instrumental gap,
        // so styles that keep history (threads, stacks, maps) have something to show.
        let script: [(start: Double, words: [String])] = [
            (1, sampleLine),
            (5, ["while", "the", "tide", "forgets", "its", "name"]),
            (9, ["Wake", "me", "when", "the", "trains", "begin", "to", "sing"]),
            (13, ["we", "will", "walk", "the", "rooftops"]),
            (15.5, ["silver", "in", "the", "rain"]),
            (30, ["Hum", "it", "low", "so", "the", "city", "can", "rest"]),
        ]
        return TimedLyrics(tier: .wordLevel, words: script.enumerated().flatMap { number, entry in
            line(entry.words, from: entry.start, number: number)
        })
    }()

    static let defaultRenderPosition = 3.6
    static let mapTimeout = 40.0, mapPoll = 0.05

    enum SceneMode: String {
        case nowplaying
        case ambient
    }

    /// Deterministic timed lyrics containing both slow-held lines and rapid-cadence bursts
    /// so `--render-scene` captures demonstrate particle speed coupling, water animation, and lyric flow.
    static let sceneLyrics: TimedLyrics = {
        let script: [(text: String, start: Double, end: Double, line: Int)] = [
            // Slow opening line (~1.8 WPS)
            ("faraq", 0.05, 0.50, 0),
            ("Samjha", 0.55, 0.98, 0),
            ("to", 1.00, 1.18, 1),
            // Fast burst (~6.2 WPS)
            ("saras", 1.18, 1.33, 1),
            ("Varna", 1.33, 1.48, 1),
            ("Pitai", 1.48, 1.63, 1),
            ("ke", 1.63, 1.76, 1),
            ("baad", 1.76, 1.91, 2),
            ("hum", 1.91, 2.05, 2),
            ("ready", 2.05, 2.22, 2),
            ("rakhe", 2.22, 2.40, 2),
            ("baraf", 2.40, 2.82, 2),
            ("Tera", 2.82, 3.05, 3),
            ("jalta", 3.05, 3.22, 3),
            ("ni", 3.22, 3.36, 3),
            ("bulb", 3.36, 3.72, 3),
        ]
        return TimedLyrics(tier: .wordLevel, words: script.map {
            TimedWord(text: $0.text, start: $0.start, end: $0.end, line: $0.line)
        })
    }()

    /// Generates a deterministic vibrant emerald-green / golden-yellow illustrated cover
    /// with crisp details so water refraction & liquid-lens clear windows are unmistakably visible.
    static func makeSceneArtwork(size: Int = 512) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = CGFloat(size)
            NSColor(srgbRed: 0.04, green: 0.16, blue: 0.10, alpha: 1).setFill()
            rect.fill()

            let grad = NSGradient(colors: [
                NSColor(srgbRed: 0.05, green: 0.28, blue: 0.14, alpha: 1),
                NSColor(srgbRed: 0.34, green: 0.46, blue: 0.12, alpha: 1),
                NSColor(srgbRed: 0.72, green: 0.62, blue: 0.16, alpha: 1),
                NSColor(srgbRed: 0.06, green: 0.24, blue: 0.14, alpha: 1),
            ])
            grad?.draw(in: rect, angle: 35)

            // Geometric architectural shapes & bold golden brushstrokes
            NSColor(srgbRed: 0.04, green: 0.12, blue: 0.09, alpha: 0.78).setFill()
            NSBezierPath(rect: NSRect(x: s * 0.66, y: s * 0.10, width: s * 0.28, height: s * 0.76)).fill()
            NSColor(srgbRed: 0.14, green: 0.58, blue: 0.28, alpha: 0.65).setFill()
            NSBezierPath(ovalIn: NSRect(x: s * 0.10, y: s * 0.14, width: s * 0.34, height: s * 0.46)).fill()

            // Crisp diagonal yellow strokes & lettering details that shine sharply through water lenses
            let strokeColor = NSColor(srgbRed: 0.94, green: 0.80, blue: 0.24, alpha: 0.88)
            strokeColor.setStroke()
            for idx in 0..<4 {
                let p = NSBezierPath()
                p.lineWidth = s * 0.024
                p.lineCapStyle = .round
                let base = CGFloat(idx) * s * 0.15 + s * 0.16
                p.move(to: NSPoint(x: base, y: s * 0.16))
                p.line(to: NSPoint(x: base + s * 0.08, y: s * 0.76))
                p.stroke()
            }

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: s * 0.10, weight: .black),
                .foregroundColor: NSColor(srgbRed: 0.98, green: 0.90, blue: 0.42, alpha: 0.92),
            ]
            NSString(string: "PRATHAMESH").draw(at: NSPoint(x: s * 0.14, y: s * 0.22), withAttributes: titleAttrs)
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: s * 0.055, weight: .bold),
                .foregroundColor: NSColor.white.withAlphaComponent(0.85),
            ]
            NSString(string: "CYRUS · WATER MIX").draw(at: NSPoint(x: s * 0.18, y: s * 0.74), withAttributes: subAttrs)
            return true
        }
        return image
    }

    @MainActor
    static func renderScene(mode: SceneMode, to path: String, position: Double, size: CGSize = CGSize(width: 1440, height: 900)) -> Bool {
        let settings = AppSettings.shared
        let lyrics = sceneLyrics
        let artworkImage = makeSceneArtwork()
        let blurredImage = artworkImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
            .flatMap { ArtworkColorSync.makeBlurredBackdrop(from: $0) }
            .map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        let palette: [NSColor] = [
            NSColor(srgbRed: 0.30, green: 0.75, blue: 0.28, alpha: 1),
            NSColor(srgbRed: 0.90, green: 0.80, blue: 0.24, alpha: 1),
            NSColor(srgbRed: 0.12, green: 0.42, blue: 0.22, alpha: 1),
        ]
        let track = Track(title: "Cyrus (Water Mix)", artist: "Prathamesh", duration: 195)
        let cadence = SupersonicSpeed.cadenceProfile(in: lyrics, at: position)
        let phaseTime = SupersonicSpeed.integratedPhaseTime(in: lyrics, at: position)

        let view = ZStack {
            if mode == .ambient {
                AlbumBackdropView(
                    image: artworkImage,
                    blurredImage: blurredImage,
                    track: track,
                    palette: palette,
                    clockStyle: settings.clockStyle,
                    opacity: max(0.75, settings.backdropOpacity),
                    blurRadius: max(5.0, settings.backdropBlur),
                    reduceMotion: false,
                    isPaused: false,
                    isPlaying: true,
                    showClock: false,
                    overrideClock: position
                )
                .frame(width: size.width, height: size.height)
                .clipped()
            } else {
                // Realistic dark desktop wallpaper behind Now-Playing overlay
                LinearGradient(
                    colors: [
                        Color(red: 0.07, green: 0.11, blue: 0.14),
                        Color(red: 0.05, green: 0.08, blue: 0.10),
                        Color(red: 0.03, green: 0.05, blue: 0.07)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color(red: 0.18, green: 0.34, blue: 0.22).opacity(0.45), .clear],
                    center: .center,
                    startRadius: 40,
                    endRadius: size.width * 0.55
                )
            }

            SupersonicLinesView(
                cadence: cadence,
                phaseTime: phaseTime,
                isPlaying: true,
                originYRatio: mode == .ambient ? 0.38 : 0.42,
                amountScale: settings.particleAmount
            )
            .frame(width: size.width, height: size.height)

            LyricStage(
                style: .aeroplane,
                lyrics: lyrics,
                position: position,
                clock: position,
                size: size,
                settings: settings,
                trackTitle: track.title,
                trackArtist: track.artist,
                artworkPalette: palette
            )

            if mode == .nowplaying {
                TrackBadgeView(
                    artwork: artworkImage,
                    blurredArtwork: blurredImage,
                    palette: palette,
                    track: track,
                    showProgress: true,
                    position: position,
                    duration: track.duration,
                    isPlaying: true,
                    reduceMotion: false,
                    clock: position
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, 36)
                .padding(.bottom, 34)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.flatGlass, true)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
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

    /// The map's roads and pictures arrive asynchronously: turn the main run loop until this frame has them.
    @MainActor
    private static func waitForMap(_ context: StyleContext) -> Bool {
        let deadline = Date().addingTimeInterval(mapTimeout)
        while !MapStyle.isReady(context) {
            guard Date() < deadline else { return false }
            RunLoop.main.run(until: Date().addingTimeInterval(mapPoll))
        }
        return true
    }

    @MainActor
    static func render(style: LyricStyle, to path: String, position: Double, size: CGSize = CGSize(width: 1440, height: 900)) -> Bool {
        let lyrics = sampleLyrics
        guard let line = lyrics.line(at: position, alwaysDrawn: style.drawsWholeSong || style.keepsCardBetweenLines || style == .aeroplane) else {
            print("nothing is on screen at \(position)s (the overlay is blank between lines)")
            return false
        }
        let settings = AppSettings.shared
        let context = StyleContext(line: line, lyrics: lyrics, position: position, clock: position, canvas: size,
                                   band: size.height * Layout.bandHeight, settings: settings, scale: style.scale(with: settings))
        let mapArrived = style != .map || waitForMap(context)
        if !mapArrived { print("map roads and pictures did not arrive within \(Int(mapTimeout)) s; drawing what there is") }
        // Drawn through the overlay's own stage, so size, footprint and a moved position come out as on screen.
        let view = ZStack {
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.05)], startPoint: .top, endPoint: .bottom)
            LyricStage(style: style, lyrics: lyrics, position: position, clock: position, size: size, settings: settings,
                       offset: settings.lyricOffset(for: style))
        }
        .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return false }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            return mapArrived
        } catch {
            print("could not write \(path): \(error.localizedDescription)")
            return false
        }
    }
}

/// The view for one style. Shared by the live overlay and the diagnostic renderer.
@ViewBuilder
func styleView(_ style: LyricStyle, _ context: StyleContext) -> some View {
    switch style {
    case .ship: WordStackStyle(context: context, kind: .ship)
    case .visual: WordStackStyle(context: context, kind: .visual)
    case .fisheye: WordStackStyle(context: context, kind: .fisheye(icons: false))
    case .fisheyeVisual: WordStackStyle(context: context, kind: .fisheye(icons: true))
    case .aeroplane: AeroplaneStyle(context: context)
    case .codestyle: CodeStyle(context: context, icons: false)
    case .codestyleVisual: CodeStyle(context: context, icons: true)
    case .branches: BranchesStyle(context: context)
    case .web: WebStyle(context: context)
    case .constellation: ConstellationStyle(context: context)
    case .messages: MessagesStyle(context: context)
    case .money: MoneyStyle(context: context)
    case .notifications: NotificationsStyle(context: context)
    case .map: MapStyle(context: context)
    case .stretch: StretchStyle(context: context)
    case .ransomNote: RansomNoteStyle(context: context)
    case .ink: InkStyle(context: context)
    case .liquid: LiquidStyle(context: context)
    case .departureBoard: DepartureBoardStyle(context: context)
    case .score: ScoreStyle(context: context)
    case .highlighter: HighlighterStyle(context: context)
    case .receipt: ReceiptStyle(context: context)
    case .calendar: CalendarStyle(context: context)
    case .voiceMemo: VoiceMemoStyle(context: context)
    }
}
