import AppKit
import Combine
import CoreImage
import ImageIO

/// Pure colour maths, covered by SelfCheck.swift.
enum AccentExtractor {
    static let sampleSide = 40
    static let minSaturation: CGFloat = 0.25
    static let minBrightness: CGFloat = 0.3
    // Palette rules: enough distinct hues for a card, none of them muddy.
    static let paletteRange = 3...5
    static let minShareOfTopScore: CGFloat = 0.03
    static let minHueDistance: CGFloat = 0.06
    static let fillerHueSteps: [CGFloat] = [0.07, -0.07, 0.14]
    static let greyFallback: [CGFloat] = [0.84, 0.90, 0.80]

    private struct Bucket {
        var count = 0, red = 0, green = 0, blue = 0

        var color: NSColor {
            let total = CGFloat(count) * 255
            return NSColor(srgbRed: CGFloat(red) / total, green: CGFloat(green) / total, blue: CGFloat(blue) / total, alpha: 1)
        }

        /// Population × saturation × brightness, or nil for colours too grey or too dark to be an accent.
        var vividScore: CGFloat? {
            let candidate = color
            guard candidate.saturationComponent > minSaturation, candidate.brightnessComponent > minBrightness else { return nil }
            return CGFloat(count) * (candidate.saturationComponent + 0.2) * (candidate.brightnessComponent + 0.2)
        }
    }

    /// The image shrunk to 40×40 and sorted into 4,096 colour buckets (4 bits per channel).
    private static func buckets(of image: CGImage) -> [Bucket]? {
        let side = sampleSide
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let pixels = context.data?.bindMemory(to: UInt8.self, capacity: side * side * 4) else { return nil }
        let filled = (0..<side * side).reduce(into: [Int: Bucket]()) { buckets, pixel in
            let red = Int(pixels[pixel * 4]), green = Int(pixels[pixel * 4 + 1]), blue = Int(pixels[pixel * 4 + 2])
            let key = (red >> 4) << 8 | (green >> 4) << 4 | (blue >> 4)
            buckets[key, default: Bucket()].count += 1
            buckets[key]!.red += red
            buckets[key]!.green += green
            buckets[key]!.blue += blue
        }
        // Sorted by key so results never depend on dictionary order.
        return filled.sorted { $0.key < $1.key }.map(\.value)
    }

    /// The most prominent vivid colour, or the most common colour for grey artwork.
    static func accent(of image: CGImage) -> NSColor? {
        guard let buckets = buckets(of: image) else { return nil }
        let vivid = buckets.compactMap { bucket in bucket.vividScore.map { (bucket, $0) } }.max { $0.1 < $1.1 }?.0
        return (vivid ?? buckets.max { $0.count < $1.count })?.color
    }

    /// Three to five distinct, bright colours for tinting cards: the strongest vivid colours whose hues
    /// differ, padded with hue-shifted copies of the strongest, or light greys for colourless artwork.
    static func palette(of image: CGImage) -> [NSColor]? {
        guard let buckets = buckets(of: image) else { return nil }
        let ranked = buckets.compactMap { bucket in bucket.vividScore.map { (color: bucket.color, score: $0) } }
            .sorted { $0.score > $1.score }
        guard let top = ranked.first else { return greyFallback.map { NSColor(white: $0, alpha: 1) } }
        func hueDistance(_ first: NSColor, _ second: NSColor) -> CGFloat {
            let difference = abs(first.hueComponent - second.hueComponent)
            return min(difference, 1 - difference)
        }
        let distinct = ranked.reduce(into: [NSColor]()) { chosen, candidate in
            guard chosen.count < paletteRange.upperBound, candidate.score > top.score * minShareOfTopScore,
                  chosen.allSatisfy({ hueDistance($0, candidate.color) > minHueDistance }) else { return }
            chosen.append(candidate.color)
        }
        let fillers = fillerHueSteps.map { step -> NSColor in
            let hue = (top.color.hueComponent + step).truncatingRemainder(dividingBy: 1)
            return NSColor(hue: hue < 0 ? hue + 1 : hue, saturation: top.color.saturationComponent,
                           brightness: top.color.brightnessComponent, alpha: 1)
        }
        let padded = distinct + fillers.prefix(max(0, paletteRange.lowerBound - distinct.count))
        return padded.map { color in
            NSColor(hue: color.hueComponent, saturation: min(max(color.saturationComponent * 0.85, 0.40), 0.72),
                    brightness: max(color.brightnessComponent, 0.95), alpha: 1)
        }
    }
}

/// Reads the current track's album art. Recolours the lyrics from it while "Colours from the album cover" is on, and
/// keeps a small palette for the styles that tint their cards with the cover.
final class ArtworkColorSync: ObservableObject {
    @Published private(set) var palette: [NSColor]?
    @Published private(set) var blurredBackdrop: NSImage?
    @Published private(set) var rawBackdrop: NSImage?
    @Published private(set) var backdropTrack: Track?
    /// Approximate perceived luminance (0 = dark, 1 = bright) of the active cover for adaptive lyric contrast.
    @Published private(set) var backdropLuminance: Double = 0.25
    private let monitor: NowPlayingMonitor
    private let settings: AppSettings
    private var observers: Set<AnyCancellable> = []
    private var loadedTrack: Track?
    private var loadedBackdropTrack: Track?
    private var loadingTrack: Track?
    private var accent: NSColor?
    private struct CachedArtwork {
        let accent: NSColor?
        let palette: [NSColor]?
        let blurred: NSImage?
        let raw: NSImage?
        let luminance: Double
        let includedBackdrop: Bool
    }
    private var artworkCache: [Track: CachedArtwork] = [:]
    private var artworkOrder: [Track] = []
    private static let maxArtworkCache = 8
    private var prefetchingTrack: Track?

    private static let blurContextOptions: [CIContextOption: Any] = [.cacheIntermediates: false, .useSoftwareRenderer: true]
    private static let artworkSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }()
    static let backdropMaxDimension = 256
    static let backdropBlurRadius = 22.0
    static let softBackdropMaxDimension = 512
    static let softBackdropBlurRadius = 9.0

    init(monitor: NowPlayingMonitor, settings: AppSettings) {
        self.monitor = monitor
        self.settings = settings
        monitor.$track.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sync() }.store(in: &observers)
        monitor.$nextTrack.receive(on: DispatchQueue.main).sink { [weak self] upcoming in
            guard let upcoming else { return }
            self?.prefetch(track: upcoming.track, artwork: upcoming.artwork)
        }.store(in: &observers)
        Publishers.MergeMany([
            settings.$autoSyncColors.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            settings.$style.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            settings.$albumBackdrop.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            settings.$showWhenUnlocked.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            settings.$ambientFullscreen.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            settings.$extraTrackBadge.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            settings.$extraTrackToast.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
        ])
        .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.sync() }.store(in: &observers)
    }

    /// Artwork is only fetched when something will use it.
    private var isNeeded: Bool {
        settings.autoSyncColors
            || settings.style.usesArtworkPalette
            || settings.albumBackdrop
            || (settings.showWhenUnlocked && settings.ambientFullscreen)
            || settings.extraTrackBadge
            || settings.extraTrackToast
    }

    private var wantsBackdropImages: Bool {
        settings.albumBackdrop
            || (settings.showWhenUnlocked && settings.ambientFullscreen)
            || settings.extraTrackBadge
            || settings.extraTrackToast
    }

    private func sync() {
        guard let track = monitor.track else {
            palette = nil
            blurredBackdrop = nil
            rawBackdrop = nil
            backdropTrack = nil
            loadedTrack = nil
            loadedBackdropTrack = nil
            loadingTrack = nil
            return
        }
        let wantBackdrop = wantsBackdropImages
        // Instant frame-0 swap when the track's artwork is already cached/prefetched.
        if let cached = artworkCache[track], (!wantBackdrop || cached.includedBackdrop) {
            loadedTrack = track
            accent = cached.accent
            palette = cached.palette
            backdropLuminance = cached.luminance
            if wantBackdrop {
                loadedBackdropTrack = track
                rawBackdrop = cached.raw
                blurredBackdrop = cached.blurred ?? cached.raw
                backdropTrack = cached.raw != nil ? track : nil
            }
            applyAccent()
            return
        }
        // Keep the current track's cover cached when toggled off so the lock-screen button keeps showing it,
        // and keep the outgoing cover visible until the new track's cover finishes decoding (zero blank flash).
        if !wantBackdrop && backdropTrack != track {
            if blurredBackdrop != nil { blurredBackdrop = nil }
            if rawBackdrop != nil { rawBackdrop = nil }
            if backdropTrack != nil { backdropTrack = nil }
            loadedBackdropTrack = nil
        }
        let colorsReady = loadedTrack == track
        let backdropReady = !wantBackdrop || loadedBackdropTrack == track
        if colorsReady && backdropReady { return applyAccent() }
        guard isNeeded, loadingTrack != track, let player = monitor.player else { return }
        loadingTrack = track
        let probe = monitor.probe
        probe.queue.async { [weak self] in
            let artwork = probe.artwork(player: player)
            Task.detached(priority: .userInitiated) { [weak self] in
                let processed = await Self.processArtwork(artwork, wantBackdrop: wantBackdrop)
                await MainActor.run { [weak self] in
                    self?.finish(track, accent: processed.accent, palette: processed.palette,
                                 backdrop: processed.backdrop, rawBackdrop: processed.rawBackdrop,
                                 luminance: processed.luminance,
                                 includedBackdrop: wantBackdrop)
                }
            }
        }
    }

    /// Pre-decodes and blurs the upcoming track's album cover in the background so transitions have zero delay.
    func prefetch(track: Track, artwork: Artwork?) {
        guard isNeeded, let artwork else { return }
        let wantBackdrop = wantsBackdropImages
        if let cached = artworkCache[track], (!wantBackdrop || cached.includedBackdrop) { return }
        guard prefetchingTrack != track else { return }
        prefetchingTrack = track
        Task.detached(priority: .utility) { [weak self] in
            let processed = await Self.processArtwork(artwork, wantBackdrop: wantBackdrop)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.prefetchingTrack == track { self.prefetchingTrack = nil }
                let rawImage = processed.rawBackdrop.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
                let blurImage = processed.backdrop.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) } ?? rawImage
                self.remember(CachedArtwork(
                    accent: processed.accent,
                    palette: processed.palette,
                    blurred: blurImage,
                    raw: rawImage,
                    luminance: processed.luminance,
                    includedBackdrop: wantBackdrop
                ), for: track)
                log("album art: prefetched next track \(track.artist) — \(track.title)")
                if self.monitor.track == track {
                    self.sync()
                }
            }
        }
    }

    private func remember(_ entry: CachedArtwork, for track: Track) {
        artworkCache[track] = entry
        artworkOrder.removeAll { $0 == track }
        artworkOrder.append(track)
        while artworkOrder.count > Self.maxArtworkCache {
            let evicted = artworkOrder.removeFirst()
            artworkCache[evicted] = nil
        }
    }

    private func finish(_ track: Track, accent: NSColor?, palette: [NSColor]?,
                        backdrop: CGImage?, rawBackdrop: CGImage?, luminance: Double, includedBackdrop: Bool) {
        if loadingTrack == track { loadingTrack = nil }
        let rawImage = rawBackdrop.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        let blurImage = backdrop.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) } ?? rawImage
        remember(CachedArtwork(
            accent: accent,
            palette: palette,
            blurred: blurImage,
            raw: rawImage,
            luminance: luminance,
            includedBackdrop: includedBackdrop
        ), for: track)
        // Ignore a result that arrives after the track changed (already cached for instant replay).
        guard monitor.track == track else { return }
        loadedTrack = track
        self.accent = accent
        self.palette = palette
        self.backdropLuminance = luminance
        if includedBackdrop && wantsBackdropImages {
            loadedBackdropTrack = track
            if let rawImage {
                self.rawBackdrop = rawImage
                self.blurredBackdrop = blurImage
                backdropTrack = track
            } else {
                blurredBackdrop = nil
                self.rawBackdrop = nil
                backdropTrack = nil
            }
        }
        log(accent.map { "album art: accent \($0.hexString), \(palette?.count ?? 0) card colours" } ?? "album art: no usable artwork for current track")
        applyAccent()
        // If albumBackdrop / ambient / badge was turned on while a colours-only fetch was already in flight, run again for the backdrop.
        if wantsBackdropImages && loadedBackdropTrack != track { sync() }
    }

    private func applyAccent() {
        guard settings.autoSyncColors else { return }
        // A track without artwork goes back to the hand-picked colours instead of keeping the last track's.
        if let accent { settings.applyAccent(accent) } else { settings.clearAccent() }
    }

    /// The address comes from the player, so only the web is allowed: URLSession would also read `file:` URLs.
    static func isFetchable(_ url: URL) -> Bool { url.scheme?.lowercased() == "https" }

    /// Downscales to at most `maxDimension` on the longest side and applies a clamped Gaussian blur.
    static func makeBlurredBackdrop(from image: CGImage,
                                    maxDimension: Int = backdropMaxDimension,
                                    radius: Double = backdropBlurRadius) -> CGImage? {
        guard let scaled = downscale(image, maxDimension: maxDimension) else { return nil }
        return applyClampedBlur(to: scaled, radius: radius)
    }

    private static func applyClampedBlur(to image: CGImage, radius: Double) -> CGImage? {
        autoreleasepool {
            let input = CIImage(cgImage: image)
            let extent = input.extent
            let blurred = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                .cropped(to: extent)
            // Software CIContext avoids allocating a persistent Metal/GPU shader cache for rare one-off blurs.
            return CIContext(options: blurContextOptions).createCGImage(blurred, from: extent)
        }
    }

    private static func downscale(_ image: CGImage, maxDimension: Int) -> CGImage? {
        let sourceWidth = image.width, sourceHeight = image.height
        guard sourceWidth > 0, sourceHeight > 0 else { return nil }
        let longest = CGFloat(max(sourceWidth, sourceHeight))
        let scale = min(1, CGFloat(maxDimension) / longest)
        let width = max(1, Int((CGFloat(sourceWidth) * scale).rounded()))
        let height = max(1, Int((CGFloat(sourceHeight) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func averageLuminance(of image: CGImage) -> Double {
        let side = 12
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0.25 }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let pixels = context.data?.bindMemory(to: UInt8.self, capacity: side * side * 4) else { return 0.25 }
        var total = 0.0
        let count = Double(side * side)
        for i in 0..<(side * side) {
            let r = Double(pixels[i * 4]) / 255.0
            let g = Double(pixels[i * 4 + 1]) / 255.0
            let b = Double(pixels[i * 4 + 2]) / 255.0
            total += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        return total / count
    }

    private static func processArtwork(_ artwork: Artwork?, wantBackdrop: Bool) async -> (accent: NSColor?, palette: [NSColor]?, backdrop: CGImage?, rawBackdrop: CGImage?, luminance: Double) {
        // Decode directly to a compact thumbnail via ImageIO so large 2000–3000px covers never spike RAM.
        let decodeLimit = wantBackdrop ? softBackdropMaxDimension : 160
        let image = await image(from: artwork, maxDimension: decodeLimit)
        let accent = image.flatMap(AccentExtractor.accent(of:))
        let palette = image.flatMap(AccentExtractor.palette(of:))
        let luminance = image.map(averageLuminance(of:)) ?? 0.25
        let blurred = wantBackdrop ? image.flatMap { makeBlurredBackdrop(from: $0) } : nil
        return (accent, palette, blurred, wantBackdrop ? image : nil, luminance)
    }

    private static func image(from artwork: Artwork?, maxDimension: Int) async -> CGImage? {
        let data: Data?
        switch artwork {
        case .data(let bytes): data = bytes
        case .url(let url) where isFetchable(url): data = try? await artworkSession.data(from: url).0
        case .url(let url):
            log("album art: not fetching a \(url.scheme ?? "scheme-less") address")
            data = nil
        case nil: data = nil
        }
        guard let data else { return nil }
        return autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }
}
