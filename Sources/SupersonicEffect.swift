import SwiftUI

/// Pure lyric-speed analyzer that drives the radial warp-dust particle effect.
enum SupersonicSpeed {
    /// Rolling half-window (seconds on each side of `position`) used to measure singing density.
    static let windowHalfSeconds = 1.6
    /// Below this rate (words per second), particles stay subtle/calm.
    static let startWPS = 3.0
    /// At or above this rate (words per second), particles reach full cinematic warp intensity.
    static let fullWPS = 5.6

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
}

/// Cinematic star-dust / warp particles streaming softly outward from behind the lyrics
/// during fast verses.
struct SupersonicLinesView: View {
    let intensity: Double
    let clock: Double

    var body: some View {
        let clamped = min(max(intensity, 0), 1)
        // Only render warp-dust specks once lyric density crosses startWPS, scaling smoothly with intensity.
        if clamped > 0.01 {
            Canvas { graphics, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.48)
                let maxR = hypot(size.width, size.height) * 0.58
                let totalCount = 38

                for i in 0..<totalCount {
                    // Fade particles in smoothly by index instead of popping at integer thresholds.
                    let presence = min(1, max(0, (clamped * Double(totalCount) - Double(i)) / 4.0))
                    guard presence > 0.01 else { continue }

                    let seed = Double(i) * 2.3999632 // golden-angle spread around the whole frame
                    let wobble = sin(clock * 0.15 + Double(i) * 1.13) * 0.03
                    let angle = seed + wobble
                    let phase = Self.positiveUnit(Double(i) * 0.3719)
                    // Keep particle speed independent of intensity: multiplying a varying speed by wall-clock
                    // time (~8e8 s) jumps particles randomly across the frame whenever intensity ramps.
                    let speed = 0.34 + Double(i % 5) * 0.06
                    let progress = Self.particleProgress(clock: clock, phase: phase, speed: speed)

                    // Exponential perspective acceleration so specks drift gently near center & streak fast toward edges.
                    let radius = maxR * CGFloat(0.14 + progress * progress * 0.92)
                    let streakLen = max(2.2, CGFloat(3.5 + clamped * 26.0 * (progress * progress)))
                    let innerR = max(0, radius - streakLen)

                    let dx = CGFloat(cos(angle))
                    let dy = CGFloat(sin(angle))
                    let tail = CGPoint(x: center.x + dx * innerR, y: center.y + dy * innerR)
                    let head = CGPoint(x: center.x + dx * radius, y: center.y + dy * radius)

                    let lifeFade = sin(progress * .pi)
                    let sizeRand = 0.65 + 0.55 * abs(sin(Double(i) * 4.17))
                    let alpha = clamped * presence * lifeFade * (0.48 + 0.42 * sizeRand)
                    guard alpha > 0.02 else { continue }

                    var streak = Path()
                    streak.move(to: tail)
                    streak.addLine(to: head)

                    graphics.stroke(
                        streak,
                        with: .linearGradient(
                            Gradient(colors: [.clear, .white.opacity(alpha * 0.65), .white.opacity(alpha)]),
                            startPoint: tail,
                            endPoint: head
                        ),
                        style: StrokeStyle(lineWidth: CGFloat((1.0 + clamped * 1.2) * sizeRand), lineCap: .round)
                    )

                    // Tiny crisp bright tip gives the sparkling dust-particle look instead of flat lines.
                    let dotR = CGFloat((0.9 + clamped * 0.9) * sizeRand)
                    graphics.fill(
                        Path(ellipseIn: CGRect(x: head.x - dotR, y: head.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(.white.opacity(min(1, alpha * 1.15)))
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
