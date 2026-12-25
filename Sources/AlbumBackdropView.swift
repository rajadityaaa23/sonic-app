import CoreImage
import SwiftUI

/// Pure water-surface displacement, liquid-lens focus, and caustic highlight math.
/// Covered by SelfCheck.swift.
enum WaterBackdropMath {
    static func effectivePhase(clock: Double, isPlaying: Bool, reduceMotion: Bool, paused: Bool) -> Double {
        guard isPlaying, !reduceMotion, !paused else { return 0 }
        return clock
    }

    /// Multi-harmonic sinusoidal UV displacement in points/pixels for a normalized (u, v) point in [0, 1].
    static func waveOffset(u: Double, v: Double, time: Double, amplitude: Double) -> CGSize {
        let dx = sin(v * 7.4 + time * 0.85) * 0.52
            + cos((u + v) * 5.2 - time * 0.62) * 0.30
            + sin(u * 9.8 + time * 1.12) * 0.18
        let dy = cos(u * 6.8 - time * 0.78) * 0.50
            + sin((u - v) * 5.6 + time * 0.68) * 0.32
            + cos(v * 10.4 - time * 1.05) * 0.18
        return CGSize(width: dx * amplitude, height: dy * amplitude)
    }

    struct LensSpec {
        let centerU: Double
        let centerV: Double
        let radius: Double
        let strength: Double
        let seed: Double
    }

    /// Three organically drifting liquid-lens clear-focus zones matching the reference cover motion.
    static func lenses(at time: Double) -> [LensSpec] {
        [
            LensSpec(
                centerU: 0.44 + 0.24 * sin(time * 0.34 + 0.35),
                centerV: 0.63 + 0.18 * cos(time * 0.38 - 0.20),
                radius: 0.25 + 0.03 * sin(time * 0.52),
                strength: 0.78 + 0.22 * (0.5 + 0.5 * sin(time * 0.41)),
                seed: 0.0
            ),
            LensSpec(
                centerU: 0.26 + 0.22 * cos(time * 0.36 + 1.25),
                centerV: 0.28 + 0.20 * sin(time * 0.31 + 0.65),
                radius: 0.22 + 0.025 * cos(time * 0.47 + 1.0),
                strength: 0.66 + 0.34 * (0.5 + 0.5 * cos(time * 0.39 + 0.8)),
                seed: 2.1
            ),
            LensSpec(
                centerU: 0.73 + 0.16 * sin(time * 0.42 + 2.40),
                centerV: 0.72 + 0.15 * cos(time * 0.35 + 1.85),
                radius: 0.18 + 0.02 * sin(time * 0.55 + 2.0),
                strength: 0.56 + 0.40 * (0.5 + 0.5 * sin(time * 0.44 + 2.3)),
                seed: 4.3
            )
        ]
    }

    static func rippledRadius(for lens: LensSpec, angle: Double, time: Double) -> Double {
        let wave = 1.0
            + 0.16 * sin(angle * 3.0 + time * 0.85 + lens.seed)
            + 0.09 * cos(angle * 5.0 - time * 1.15 + lens.seed * 1.7)
            + 0.05 * sin(angle * 2.0 - time * 0.55)
        return lens.radius * wave
    }

    /// Clear-focus reveal factor [0, 1] at normalized (u, v) where sharp artwork shines through the blur.
    static func lensClearFactor(u: Double, v: Double, time: Double) -> Double {
        var complement = 1.0
        for lens in lenses(at: time) {
            let du = u - lens.centerU
            let dv = (v - lens.centerV) * 0.90
            let dist = hypot(du, dv)
            let angle = atan2(dv, du)
            let r = max(0.02, rippledRadius(for: lens, angle: angle, time: time))
            let t = min(max(1.0 - dist / (r * 1.32), 0.0), 1.0)
            let edge = min(max(t / 0.76, 0.0), 1.0)
            let smooth = edge * edge * (3.0 - 2.0 * edge) * lens.strength
            complement *= (1.0 - smooth)
        }
        return min(1.0, max(0.0, 1.0 - complement))
    }

    /// Caustic specular highlight intensity [0, 1] peaking along undulating lens boundaries and ripple crests.
    static func causticGlow(u: Double, v: Double, time: Double) -> Double {
        let clear = lensClearFactor(u: u, v: v, time: time)
        let rim = 4.0 * clear * (1.0 - clear)
        let crest = 0.5 + 0.5 * sin((u * 8.5 + v * 6.0) - time * 1.55)
        return min(1.0, max(0.0, rim * (0.45 + 0.55 * crest)))
    }
}

private final class WaterPhaseTracker {
    var lastActiveClock: Double?

    func resolve(clock: Double, isActive: Bool, reduceMotion: Bool) -> Double {
        if reduceMotion {
            lastActiveClock = nil
            return 0
        }
        if isActive {
            lastActiveClock = clock
            return clock
        }
        return lastActiveClock ?? 0
    }
}

/// Decoded downscaled RGBA8 pixel buffer (`<= 224px`) for fast per-pixel water compositing.
private struct WaterPixelBuffer {
    let width: Int
    let height: Int
    let rgba: [UInt8]
    let warmTint: (Float, Float, Float)

    init(width: Int, height: Int, rgba: [UInt8]) {
        self.width = width
        self.height = height
        self.rgba = rgba
        self.warmTint = Self.extractWarmTint(width: width, height: height, rgba: rgba)
    }

    @inline(__always)
    func sampleBilinear(fx: Float, fy: Float) -> (Float, Float, Float) {
        let maxX = max(0, width - 1)
        let maxY = max(0, height - 1)
        let cx = min(max(fx, 0), Float(maxX))
        let cy = min(max(fy, 0), Float(maxY))
        let x0 = Int(cx)
        let y0 = Int(cy)
        let x1 = min(x0 + 1, maxX)
        let y1 = min(y0 + 1, maxY)
        let wx = cx - Float(x0)
        let wy = cy - Float(y0)

        let i00 = (y0 * width + x0) * 4
        let i10 = (y0 * width + x1) * 4
        let i01 = (y1 * width + x0) * 4
        let i11 = (y1 * width + x1) * 4

        return rgba.withUnsafeBufferPointer { ptr in
            @inline(__always)
            func interp(_ ch: Int) -> Float {
                let p00 = Float(ptr[i00 + ch])
                let p10 = Float(ptr[i10 + ch])
                let p01 = Float(ptr[i01 + ch])
                let p11 = Float(ptr[i11 + ch])
                let top = p00 + (p10 - p00) * wx
                let bot = p01 + (p11 - p01) * wx
                return top + (bot - top) * wy
            }
            return (interp(0), interp(1), interp(2))
        }
    }

    private static func extractWarmTint(width: Int, height: Int, rgba: [UInt8]) -> (Float, Float, Float) {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else {
            return (210, 200, 110)
        }
        let stepX = max(1, width / 8)
        let stepY = max(1, height / 8)
        var sumR: Float = 0
        var sumG: Float = 0
        var sumB: Float = 0
        var count: Float = 0
        for y in stride(from: 0, to: height, by: stepY) {
            for x in stride(from: 0, to: width, by: stepX) {
                let idx = (y * width + x) * 4
                let r = Float(rgba[idx])
                let g = Float(rgba[idx + 1])
                let b = Float(rgba[idx + 2])
                let lum = (r + g + b) / 3.0
                let w = 0.5 + lum / 255.0
                sumR += r * w
                sumG += g * w
                sumB += b * w
                count += w
            }
        }
        guard count > 0 else { return (210, 200, 110) }
        return (
            min(max(sumR / count * 1.15, 40), 255),
            min(max(sumG / count * 1.12, 40), 255),
            min(max(sumB / count * 0.95, 30), 240)
        )
    }
}

private enum WaterCompositorCache {
    static let maxSourceDimension = 224
    private static let maxEntries = 8
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let ciContext = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])

    private final class Entry {
        weak var sharpImage: NSImage?
        weak var blurredImage: NSImage?
        let hadBlurredImage: Bool
        let sharp: WaterPixelBuffer
        let blurred: WaterPixelBuffer

        init(sharpImage: NSImage, blurredImage: NSImage?, sharp: WaterPixelBuffer, blurred: WaterPixelBuffer) {
            self.sharpImage = sharpImage
            self.blurredImage = blurredImage
            self.hadBlurredImage = (blurredImage != nil)
            self.sharp = sharp
            self.blurred = blurred
        }
    }

    private static let lock = NSLock()
    private static var entries: [Entry] = []

    static func buffers(for image: NSImage, blurredImage: NSImage?) -> (sharp: WaterPixelBuffer, blurred: WaterPixelBuffer)? {
        lock.lock()
        // Prune dead weak references and look for an exact identity hit.
        entries.removeAll { $0.sharpImage == nil || ($0.hadBlurredImage && $0.blurredImage == nil) }
        if let idx = entries.firstIndex(where: {
            $0.sharpImage === image
                && $0.hadBlurredImage == (blurredImage != nil)
                && ($0.blurredImage === blurredImage)
        }) {
            let hit = entries[idx]
            if idx != entries.count - 1 {
                entries.remove(at: idx)
                entries.append(hit)
            }
            lock.unlock()
            return (hit.sharp, hit.blurred)
        }
        lock.unlock()

        guard let (sharpCG, sharpBuf) = decodePixelBuffer(from: image, maxDimension: maxSourceDimension) else {
            return nil
        }
        let blurredBuf: WaterPixelBuffer
        if let blurredImage, let (_, bBuf) = decodePixelBuffer(from: blurredImage, maxDimension: maxSourceDimension) {
            blurredBuf = bBuf
        } else if let blurredCG = makeBlurredFallback(from: sharpCG),
                  let bBuf = rasterizeCGImage(blurredCG, maxDimension: maxSourceDimension) {
            blurredBuf = bBuf
        } else {
            blurredBuf = sharpBuf
        }

        lock.lock()
        entries.removeAll { $0.sharpImage == nil || ($0.hadBlurredImage && $0.blurredImage == nil) }
        if let existing = entries.first(where: {
            $0.sharpImage === image
                && $0.hadBlurredImage == (blurredImage != nil)
                && ($0.blurredImage === blurredImage)
        }) {
            lock.unlock()
            return (existing.sharp, existing.blurred)
        }
        if entries.count >= maxEntries {
            entries.removeFirst()
        }
        entries.append(Entry(sharpImage: image, blurredImage: blurredImage, sharp: sharpBuf, blurred: blurredBuf))
        lock.unlock()
        return (sharpBuf, blurredBuf)
    }

    private static func makeBlurredFallback(from image: CGImage) -> CGImage? {
        if let backdrop = ArtworkColorSync.makeBlurredBackdrop(from: image, maxDimension: maxSourceDimension, radius: 18.0) {
            return backdrop
        }
        return autoreleasepool {
            let input = CIImage(cgImage: image)
            let extent = input.extent
            let blurred = input.clampedToExtent()
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 18.0])
                .cropped(to: extent)
            return ciContext.createCGImage(blurred, from: extent)
        }
    }

    private static func decodePixelBuffer(from image: NSImage, maxDimension: Int) -> (CGImage, WaterPixelBuffer)? {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let buf = rasterizeCGImage(cg, maxDimension: maxDimension) {
            return (cg, buf)
        }
        let repSize = image.representations.first.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? image.size
        let srcW = max(1, repSize.width > 0 ? repSize.width : image.size.width)
        let srcH = max(1, repSize.height > 0 ? repSize.height : image.size.height)
        let scale = min(1.0, Double(maxDimension) / Double(max(srcW, srcH)))
        let w = max(1, Int((Double(srcW) * scale).rounded()))
        let h = max(1, Int((Double(srcH) * scale).rounded()))
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: sRGBColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            ctx.interpolationQuality = .high
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            image.draw(in: NSRect(x: 0, y: 0, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        guard ok,
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                               space: sRGBColorSpace,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            return nil
        }
        return (cg, WaterPixelBuffer(width: w, height: h, rgba: bytes))
    }

    private static func rasterizeCGImage(_ cg: CGImage, maxDimension: Int) -> WaterPixelBuffer? {
        let srcW = cg.width
        let srcH = cg.height
        guard srcW > 0, srcH > 0 else { return nil }
        let scale = min(1.0, Double(maxDimension) / Double(max(srcW, srcH)))
        let w = max(1, Int((Double(srcW) * scale).rounded()))
        let h = max(1, Int((Double(srcH) * scale).rounded()))
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: sRGBColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            ctx.interpolationQuality = .high
            ctx.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? WaterPixelBuffer(width: w, height: h, rgba: bytes) : nil
    }
}

/// Full-bleed album cover backdrop with per-pixel water-surface refraction, borderless
/// liquid-lens clear-focus zones, caustic meniscus highlights, and optional lock-screen clock.
struct AlbumBackdropView: View {
    let image: NSImage
    var blurredImage: NSImage? = nil
    let track: Track?
    let palette: [NSColor]?
    let clockStyle: LockClockStyle
    let opacity: Double
    let blurRadius: Double
    let reduceMotion: Bool
    var isPaused = false
    var isPlaying = true
    var showClock = true
    var overrideClock: Double? = nil

    @State private var phaseTracker = WaterPhaseTracker()

    private var trackID: String {
        track.map { "\($0.title)\u{0}\($0.artist)\u{0}\($0.duration)" } ?? ""
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let coverAlpha = min(max(opacity, 0), 1)
            let edgeBlur = max(14, blurRadius + 14)
            let blurMix = min(1.0, max(0.0, blurRadius / 5.0))

            ZStack {
                Color.black.opacity(coverAlpha * 0.96)

                // Per-pixel animated water-surface refraction + borderless liquid-lens clear zones + caustics.
                if coverAlpha > 0.001 {
                    let isActive = isPlaying && !isPaused
                    Group {
                        if let overrideClock {
                            let phase = phaseTracker.resolve(
                                clock: overrideClock,
                                isActive: isActive,
                                reduceMotion: reduceMotion
                            )
                            WaterSurfaceCanvas(
                                image: image,
                                blurredImage: blurredImage,
                                time: phase,
                                waveAmplitude: 0.018,
                                blurMix: blurMix,
                                maxRenderDim: 200,
                                reduceMotion: reduceMotion
                            )
                        } else {
                            TimelineView(.animation(paused: reduceMotion || isPaused || !isPlaying)) { timeline in
                                let t = phaseTracker.resolve(
                                    clock: timeline.date.timeIntervalSinceReferenceDate,
                                    isActive: isActive,
                                    reduceMotion: reduceMotion
                                )
                                WaterSurfaceCanvas(
                                    image: image,
                                    blurredImage: blurredImage,
                                    time: t,
                                    waveAmplitude: 0.018,
                                    blurMix: blurMix,
                                    maxRenderDim: 200,
                                    reduceMotion: reduceMotion
                                )
                            }
                        }
                    }
                    .opacity(coverAlpha)
                    .id(trackID)
                    .transition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: trackID)
                }

                // Extra soft blurred veil over the top notch strip and bottom area so chrome/clock stay legible.
                Color.clear
                    .overlay {
                        Image(nsImage: blurredImage ?? image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: edgeBlur, opaque: true)
                            .saturation(1.02)
                            .opacity(coverAlpha * 0.78)
                            .id(trackID)
                            .transition(.opacity)
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white.opacity(0.75), location: 0.08),
                                .init(color: .clear, location: 0.20),
                                .init(color: .clear, location: 0.76),
                                .init(color: .white.opacity(0.80), location: 0.88),
                                .init(color: .white, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipped()
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.65), value: trackID)

                // Soft dark atmospheric gradient keeps top notch and bottom area calm.
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.32 * coverAlpha), location: 0.0),
                        .init(color: .clear, location: 0.16),
                        .init(color: .clear, location: 0.72),
                        .init(color: .black.opacity(0.46 * coverAlpha), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Gentle edge vignette keeps white lyrics crisp without hiding the album cover.
                RadialGradient(
                    stops: [
                        .init(color: .clear, location: 0.44),
                        .init(color: .black.opacity(0.34 * coverAlpha), location: 1.0)
                    ],
                    center: .center,
                    startRadius: min(size.width, size.height) * 0.16,
                    endRadius: max(size.width, size.height) * 0.78
                )

                if showClock {
                    clockLayer(height: size.height)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func clockLayer(height: CGFloat) -> some View {
        let topPadding = max(42, height * 0.068)
        if isPaused {
            LockClockView(style: clockStyle, date: Date(), palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, topPadding)
        } else {
            let nextSecond = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate) + 1.01)
            TimelineView(.periodic(from: nextSecond, by: 1.0)) { timeline in
                LockClockView(style: clockStyle, date: timeline.date, palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, topPadding)
            }
        }
    }
}

/// Per-pixel RGBA8 water-surface compositor rendering sinusoidal UV wave refraction,
/// borderless 3-zone liquid-lens clear focus, meniscus caustics, and warm spotlight drift.
struct WaterSurfaceCanvas: View {
    private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    let image: NSImage
    var blurredImage: NSImage? = nil
    let time: Double
    var waveAmplitude: Double = 0.018
    var blurMix: Double = 1.0
    var maxRenderDim: Int = 200
    var reduceMotion: Bool = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if size.width > 1, size.height > 1, let frame = renderFrame(for: size) {
                Image(decorative: frame, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
            }
        }
        .allowsHitTesting(false)
    }

    private func renderFrame(for size: CGSize) -> CGImage? {
        guard let pair = WaterCompositorCache.buffers(for: image, blurredImage: blurredImage) else {
            return nil
        }

        let maxSide = max(Double(size.width), Double(size.height))
        let scale = Double(maxRenderDim) / max(1.0, maxSide)
        let outW = max(1, Int((Double(size.width) * scale).rounded()))
        let outH = max(1, Int((Double(size.height) * scale).rounded()))

        let sharp = pair.sharp
        let blurred = pair.blurred
        let (sCropX, sCropY, sCropW, sCropH) = coverCrop(srcW: sharp.width, srcH: sharp.height, dstW: outW, dstH: outH)
        let (bCropX, bCropY, bCropW, bCropH) = coverCrop(srcW: blurred.width, srcH: blurred.height, dstW: outW, dstH: outH)

        let effTime = reduceMotion ? 0.0 : time
        let baseAmp = reduceMotion ? 0.0 : waveAmplitude
        let blurBlend = Float(min(max(blurMix, 0.0), 1.0))

        let (orbR, orbG, orbB) = blurred.warmTint
        let orbCx = Float(0.44 + 0.14 * sin(effTime * 0.25))
        let orbCy = Float(0.38 + 0.10 * cos(effTime * 0.31 + 1.2))

        let invW = 1.0 / Double(outW)
        let invH = 1.0 / Double(outH)
        let byteCount = outW * outH * 4
        var outBytes = [UInt8](repeating: 255, count: byteCount)

        outBytes.withUnsafeMutableBufferPointer { dst in
            for y in 0..<outH {
                let v = (Double(y) + 0.5) * invH
                let vF = Float(v)
                let ody = (vF - orbCy) * 1.35

                for x in 0..<outW {
                    let u = (Double(x) + 0.5) * invW
                    let uF = Float(u)

                    let lens = WaterBackdropMath.lensClearFactor(u: u, v: v, time: effTime)
                    let amp = baseAmp * (1.0 + 0.45 * lens)
                    let wave = WaterBackdropMath.waveOffset(u: u, v: v, time: effTime, amplitude: amp)
                    let su = Float(min(max(u + wave.width, 0.0), 1.0))
                    let sv = Float(min(max(v + wave.height, 0.0), 1.0))

                    let (br, bg, bb) = blurred.sampleBilinear(fx: bCropX + su * bCropW, fy: bCropY + sv * bCropH)
                    var r: Float
                    var g: Float
                    var b: Float

                    let sharpFactor = (1.0 - blurBlend) + blurBlend * Float(lens) * 0.90
                    if sharpFactor > 0.004 {
                        let (sr, sg, sb) = sharp.sampleBilinear(fx: sCropX + su * sCropW, fy: sCropY + sv * sCropH)
                        r = br + (sr - br) * sharpFactor
                        g = bg + (sg - bg) * sharpFactor
                        b = bb + (sb - bb) * sharpFactor
                    } else {
                        r = br
                        g = bg
                        b = bb
                    }

                    // Gentle drifting warm spotlight inside the compositor (zero hard orb overlay).
                    let odx = (uF - orbCx) * 1.15
                    let orbDist = sqrt(odx * odx + ody * ody)
                    let orbFalloff = max(0.0, 1.0 - orbDist * 1.55)
                    let orbStrength = orbFalloff * orbFalloff * 0.22
                    r += (orbR - r) * orbStrength + orbR * orbStrength * 0.24
                    g += (orbG - g) * orbStrength + orbG * orbStrength * 0.22
                    b += (orbB - b) * orbStrength + orbB * orbStrength * 0.16

                    // Subtle luminous caustic sheen along the borderless liquid-lens meniscus.
                    if !reduceMotion && lens > 0.02 && lens < 0.98 {
                        let rimBase = 4.0 * lens * (1.0 - lens)
                        let rim = Float(rimBase * rimBase)
                        let s = sin(u * 10.0 - v * 7.2 + effTime * 1.45)
                        let shimmer = Float(s * s)
                        let caustic = rim * (0.35 + 0.65 * shimmer) * 20.0
                        r += caustic
                        g += caustic * 0.98
                        b += caustic * 0.80
                    }

                    let di = (y * outW + x) * 4
                    dst[di]     = UInt8(min(max(r, 0), 255))
                    dst[di + 1] = UInt8(min(max(g, 0), 255))
                    dst[di + 2] = UInt8(min(max(b, 0), 255))
                    dst[di + 3] = 255
                }
            }
        }

        guard let provider = CGDataProvider(data: Data(outBytes) as CFData) else { return nil }
        return CGImage(
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: outW * 4,
            space: Self.sRGBColorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private func coverCrop(srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> (Float, Float, Float, Float) {
        let sW = Float(max(1, srcW))
        let sH = Float(max(1, srcH))
        let srcAspect = sW / sH
        let dstAspect = Float(max(1, dstW)) / Float(max(1, dstH))
        if srcAspect > dstAspect {
            let cw = min(sW, sH * dstAspect)
            return ((sW - cw) * 0.5, 0, cw, sH)
        } else {
            let ch = min(sH, sW / dstAspect)
            return (0, (sH - ch) * 0.5, sW, ch)
        }
    }
}

/// Compact water-effect animated album cover view used in the unlocked Now-Playing card/badge
/// so active playback animates fluid waves, caustic highlights, and liquid-lens shimmer over the cover.
struct WaterAlbumArtView: View {
    let image: NSImage
    var blurredImage: NSImage? = nil
    var palette: [NSColor]? = nil
    let isPlaying: Bool
    let reduceMotion: Bool
    var cornerRadius: CGFloat = 10
    var overrideClock: Double? = nil

    @State private var phaseTracker = WaterPhaseTracker()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            Group {
                if let overrideClock {
                    let phase = phaseTracker.resolve(
                        clock: overrideClock,
                        isActive: isPlaying,
                        reduceMotion: reduceMotion
                    )
                    WaterSurfaceCanvas(
                        image: image,
                        blurredImage: blurredImage,
                        time: phase * 1.45,
                        waveAmplitude: 0.036,
                        blurMix: 1.0,
                        maxRenderDim: 96,
                        reduceMotion: reduceMotion
                    )
                } else {
                    TimelineView(.animation(paused: !isPlaying || reduceMotion)) { timeline in
                        let phase = phaseTracker.resolve(
                            clock: timeline.date.timeIntervalSinceReferenceDate,
                            isActive: isPlaying,
                            reduceMotion: reduceMotion
                        )
                        WaterSurfaceCanvas(
                            image: image,
                            blurredImage: blurredImage,
                            time: phase * 1.45,
                            waveAmplitude: 0.036,
                            blurMix: 1.0,
                            maxRenderDim: 96,
                            reduceMotion: reduceMotion
                        )
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.45), .white.opacity(0.14), .white.opacity(0.30)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
