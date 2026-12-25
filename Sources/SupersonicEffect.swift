import SwiftUI

/// Pure lyric-speed analyzer that drives the radial warp-dust particle effect.
enum SupersonicSpeed {
    /// Rolling half-window (seconds on each side of `position`) used to measure singing density.
    static let windowHalfSeconds = 1.6
    /// Below this rate (words per second), intensity stays at 0 (calm ambient drift).
    static let startWPS = 3.0
    /// At or above this rate (words per second), intensity reaches 1.0 (full warp burst).
    static let fullWPS = 5.6

    static let minSpeedMultiplier = 0.28
    static let maxSpeedMultiplier = 2.65
    private static let phaseStepSeconds = 0.1

    struct CadenceProfile: Equatable {
        let wps: Double
        let intensity: Double
        let speedMultiplier: Double
        let densityRatio: Double
        let streakFactor: Double

        static let idle = CadenceProfile(
            wps: 0,
            intensity: 0,
            speedMultiplier: minSpeedMultiplier,
            densityRatio: 0,
            streakFactor: 0
        )
    }

    static func wordsPerSecond(in lyrics: TimedLyrics?, at position: Double) -> Double {
        guard let lyrics, !lyrics.words.isEmpty else { return 0 }
        let start = position - windowHalfSeconds
        let end = position + windowHalfSeconds
        let count = lyrics.words.reduce(0) { total, word in
            total + ((word.start >= start && word.start <= end) ? 1 : 0)
        }
        return Double(count) / (windowHalfSeconds * 2.0)
    }

    /// Returns a smooth 0.0...1.0 intensity representing how fast the lyrics are moving.
    static func intensity(in lyrics: TimedLyrics?, at position: Double) -> Double {
        let wps = wordsPerSecond(in: lyrics, at: position)
        let raw = min(max((wps - startWPS) / (fullWPS - startWPS), 0), 1)
        // Smoothstep eases in and out cleanly with zero abrupt flicker.
        return raw * raw * (3 - 2 * raw)
    }

    /// Computes a full cadence profile (speed multiplier, density, and streak length factor)
    /// blending rolling WPS with instantaneous inter-word onset cadence.
    static func cadenceProfile(in lyrics: TimedLyrics?, at position: Double) -> CadenceProfile {
        guard let lyrics, !lyrics.words.isEmpty else { return .idle }
        let wps = wordsPerSecond(in: lyrics, at: position)
        let intensity = intensity(in: lyrics, at: position)
        let localRate = instantaneousWordRate(in: lyrics.words, at: position)
        return profile(wps: wps, intensity: intensity, localRate: localRate)
    }

    /// Continuous, jump-free monotonic phase integral over [0, position].
    /// Evaluates piecewise-constant speedMultiplier buckets at 0.1s resolution in O(buckets + words).
    static func integratedPhaseTime(in lyrics: TimedLyrics?, at position: Double) -> Double {
        guard let lyrics, !lyrics.words.isEmpty, position > 0 else {
            return position * minSpeedMultiplier
        }
        let sortedStarts = lyrics.words.map(\.start).sorted()
        let dt = phaseStepSeconds
        let fullBuckets = Int(floor(position / dt))
        let remainder = position - Double(fullBuckets) * dt

        var lo = 0
        var hi = 0
        var localCursor = 0
        let n = sortedStarts.count
        var phase = 0.0

        func speedAt(_ t: Double) -> Double {
            let winStart = t - windowHalfSeconds
            let winEnd = t + windowHalfSeconds
            while lo < n && sortedStarts[lo] < winStart { lo += 1 }
            while hi < n && sortedStarts[hi] <= winEnd { hi += 1 }
            let wps = Double(max(0, hi - lo)) / (windowHalfSeconds * 2.0)

            while localCursor + 1 < n && sortedStarts[localCursor + 1] <= t { localCursor += 1 }
            let localRate = localRateFromSorted(sortedStarts, near: localCursor, at: t)
            let effWPS = wps * 0.65 + localRate * 0.35
            let norm = smoothstep((effWPS - 1.2) / (6.2 - 1.2))
            return minSpeedMultiplier + (maxSpeedMultiplier - minSpeedMultiplier) * pow(norm, 0.95)
        }

        if fullBuckets > 0 {
            for b in 0..<fullBuckets {
                let sampleT = (Double(b) + 0.5) * dt
                phase += dt * speedAt(sampleT)
            }
        }
        if remainder > 0 {
            let tailT = (Double(fullBuckets) + 0.5) * dt
            phase += remainder * speedAt(tailT)
        }
        return phase
    }

    private static func profile(wps: Double, intensity: Double, localRate: Double) -> CadenceProfile {
        let effectiveWPS = wps * 0.65 + localRate * 0.35
        let norm = smoothstep((effectiveWPS - 1.2) / (6.2 - 1.2))
        let speedMultiplier = minSpeedMultiplier + (maxSpeedMultiplier - minSpeedMultiplier) * pow(norm, 0.95)
        let densityRatio = 0.26 + 0.74 * norm
        let streakFactor = 0.12 + 0.88 * pow(norm, 1.05)
        return CadenceProfile(
            wps: wps,
            intensity: intensity,
            speedMultiplier: speedMultiplier,
            densityRatio: densityRatio,
            streakFactor: streakFactor
        )
    }

    private static func instantaneousWordRate(in words: [TimedWord], at position: Double) -> Double {
        guard words.count >= 2 else {
            return words.first.map { abs(position - $0.start) < 0.8 ? 1.5 : 0.0 } ?? 0.0
        }
        // Scan for nearest onset pair around `position`.
        var bestIdx = 0
        var bestDist = abs(words[0].start - position)
        for i in 1..<words.count {
            let d = abs(words[i].start - position)
            if d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        let gap: Double
        if bestIdx > 0 && (bestIdx + 1 >= words.count || position <= words[bestIdx].start) {
            gap = max(0.13, words[bestIdx].start - words[bestIdx - 1].start)
        } else if bestIdx + 1 < words.count {
            gap = max(0.13, words[bestIdx + 1].start - words[bestIdx].start)
        } else {
            gap = 0.8
        }
        let proximity = max(0.0, 1.0 - bestDist / 1.1)
        return min(8.5, 1.0 / gap) * proximity
    }

    private static func localRateFromSorted(_ starts: [Double], near cursor: Int, at t: Double) -> Double {
        let n = starts.count
        guard n >= 2 else {
            return n == 1 && abs(t - starts[0]) < 0.8 ? 1.5 : 0.0
        }
        let left = max(0, min(cursor, n - 1))
        let right = min(n - 1, left + 1)
        let dLeft = abs(t - starts[left])
        let dRight = abs(starts[right] - t)
        let nearestDist = min(dLeft, dRight)
        let gap: Double
        if left < right {
            gap = max(0.13, starts[right] - starts[left])
        } else if left > 0 {
            gap = max(0.13, starts[left] - starts[left - 1])
        } else {
            gap = 0.8
        }
        let proximity = max(0.0, 1.0 - nearestDist / 1.1)
        return min(8.5, 1.0 / gap) * proximity
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Cinematic star-dust / warp particles streaming outward from behind the lyrics
/// in sync with singing cadence.
struct SupersonicLinesView: View {
    /// Base maximum particle count at `amountScale == 1.0` and full singing cadence (`densityRatio == 1.0`).
    static let baseMaxCount = 48

    let cadence: SupersonicSpeed.CadenceProfile
    let phaseTime: Double
    var isPlaying: Bool = true
    var originYRatio: Double = 0.38
    var amountScale: Double = 1.0

    init(
        cadence: SupersonicSpeed.CadenceProfile,
        phaseTime: Double,
        isPlaying: Bool = true,
        originYRatio: Double = 0.38,
        amountScale: Double = 1.0
    ) {
        self.cadence = cadence
        self.phaseTime = phaseTime
        self.isPlaying = isPlaying
        self.originYRatio = originYRatio
        self.amountScale = amountScale
    }

    init(intensity: Double, clock: Double, amountScale: Double = 1.0) {
        let clamped = min(max(intensity, 0), 1)
        self.cadence = SupersonicSpeed.CadenceProfile(
            wps: clamped * SupersonicSpeed.fullWPS,
            intensity: clamped,
            speedMultiplier: SupersonicSpeed.minSpeedMultiplier + clamped * (SupersonicSpeed.maxSpeedMultiplier - SupersonicSpeed.minSpeedMultiplier),
            densityRatio: clamped,
            streakFactor: clamped
        )
        self.phaseTime = clock * 0.6
        self.isPlaying = true
        self.originYRatio = 0.38
        self.amountScale = amountScale
    }

    static func maxParticleCount(amountScale: Double) -> Int {
        guard amountScale.isFinite else { return baseMaxCount }
        let clamped = min(max(amountScale, 0), 2.5)
        return max(0, Int((Double(baseMaxCount) * clamped).rounded()))
    }

    static func effectiveParticleCount(densityRatio: Double, amountScale: Double) -> Double {
        guard densityRatio.isFinite else { return 0 }
        let density = min(max(densityRatio, 0), 1)
        return density * Double(maxParticleCount(amountScale: amountScale))
    }

    var body: some View {
        let density = cadence.densityRatio.isFinite ? min(max(cadence.densityRatio, 0), 1) : 0
        let totalCount = Self.maxParticleCount(amountScale: amountScale)
        if density > 0.01 && totalCount > 0 {
            Canvas { graphics, size in
                let center = CGPoint(x: size.width * 0.50, y: size.height * originYRatio)
                let maxR = hypot(size.width, size.height) * 0.60
                let streakFactor = cadence.streakFactor.isFinite ? min(max(cadence.streakFactor, 0), 1) : 0
                let targetActive = Self.effectiveParticleCount(densityRatio: density, amountScale: amountScale)

                for i in 0..<totalCount {
                    // Smooth per-particle fade-in as density ramps automatically with lyric speed,
                    // scaled by the user's particle amount setting.
                    let presence = min(1, max(0, (targetActive - Double(i)) / 4.0))
                    guard presence > 0.01 else { continue }

                    let seed = Double(i) * 2.3999632 // golden-angle spread around the whole frame
                    let wobble = sin(phaseTime * 0.22 + Double(i) * 1.13) * 0.028
                    let angle = seed + wobble
                    let phase = Self.positiveUnit(Double(i) * 0.3719)
                    let baseSpeed = 0.26 + Double(i % 5) * 0.045
                    let progress = Self.particleProgress(clock: phaseTime, phase: phase, speed: baseSpeed)

                    // Exponential perspective acceleration from vanishing point toward screen edges.
                    let p2 = progress * progress
                    let radius = maxR * CGFloat(0.12 + p2 * 0.94)
                    let rawLen: Double = 4.5 + streakFactor * 54.0 * (0.20 + 0.80 * p2)
                    let streakLen = max(CGFloat(3.0), CGFloat(rawLen))
                    let innerR = max(0, radius - streakLen)

                    let dx = CGFloat(cos(angle))
                    let dy = CGFloat(sin(angle))
                    let tail = CGPoint(x: center.x + dx * innerR, y: center.y + dy * innerR)
                    let head = CGPoint(x: center.x + dx * radius, y: center.y + dy * radius)

                    let lifeFade = sin(progress * .pi)
                    let sizeRand = 0.72 + 0.48 * abs(sin(Double(i) * 4.17))
                    let visibility = 0.45 + 0.55 * streakFactor
                    let alpha = min(1.0, visibility * presence * lifeFade * (0.62 + 0.38 * sizeRand))
                    guard alpha > 0.02 else { continue }

                    let warmGold = Color(red: 1.0, green: 0.95, blue: 0.72)
                    let brightCore = Color(red: 1.0, green: 0.99, blue: 0.94)

                    var streak = Path()
                    streak.move(to: tail)
                    streak.addLine(to: head)

                    graphics.stroke(
                        streak,
                        with: .linearGradient(
                            Gradient(colors: [.clear, warmGold.opacity(alpha * 0.75), brightCore.opacity(alpha)]),
                            startPoint: tail,
                            endPoint: head
                        ),
                        style: StrokeStyle(lineWidth: CGFloat((1.2 + streakFactor * 1.65) * sizeRand), lineCap: .round)
                    )

                    let dotR = CGFloat((1.1 + streakFactor * 1.15) * sizeRand)
                    graphics.fill(
                        Path(ellipseIn: CGRect(x: head.x - dotR, y: head.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(brightCore.opacity(min(1, alpha * 1.2)))
                    )
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    static func positiveUnit(_ value: Double) -> Double {
        let remainder = value.truncatingRemainder(dividingBy: 1.0)
        return remainder < 0 ? remainder + 1.0 : remainder
    }

    static func particleProgress(clock: Double, phase: Double, speed: Double) -> Double {
        positiveUnit(clock * speed + phase)
    }
}
