import SwiftUI

/// Aeroplane: lyrics emerge smoothly from deep in the background and glide forward toward the
/// viewer in sync with the music, with gentle left/right sway and small matching emojis.
struct AeroplaneStyle: View {
    private enum Metrics {
        static let activeRows = 3             // 1 active at the front + up to 2 upcoming emerging from the back
        static let capHeight = 0.132          // of screen height for the active word at the front
        static let emphasisRange = 0.84...1.26
        static let maxWordWidth = 0.60        // of screen width
        static let emojiScale = 0.52
        static let emojiSpacing = 0.18
        static let stackSpacing = -0.012      // of screen height (tight forward-depth stack)
        // Reversed depth: index 0 = closest front (active), index 1..2 = farther back (upcoming).
        static let depthScales: [CGFloat] = [1.0, 0.56, 0.34]
        static let depthOpacities: [Double] = [1.0, 0.62, 0.32]
        static let depthBlurs: [CGFloat] = [0, 1.2, 2.8]
        static let springResponse = 0.36
        static let springDamping = 0.84
        // Organic left/right offset + subtle banking tilt.
        static let wordShift = 0.052
        static let wordTiltDegrees = 2.6
        // Smooth music-synced lateral glide driven by song position.
        static let glideWidth = 0.024
        static let glideSpeed = 1.10
        static let glideRollDegrees = 2.4
        static let glideYawDegrees = 6.2
        static let glidePitchDegrees = 2.0
        static let beatPulseScale = 0.032
        static let beatPulseWindow = 0.38
    }

    private enum Salt {
        static let side: UInt64 = 0xAE01, shift: UInt64 = 0xAE02, tilt: UInt64 = 0xAE03
    }

    /// Hand-picked compact emojis for common lyric words so Aeroplane shows warm little accents.
    private static let lyricEmojis: [String: String] = [
        "love": "❤️", "heart": "❤️", "broken": "💔", "pain": "🩹", "hurt": "💔",
        "fire": "🔥", "burn": "🔥", "flame": "🔥", "sun": "☀️", "sunny": "☀️", "morning": "🌅",
        "moon": "🌙", "night": "🌙", "star": "✨", "stars": "✨", "shine": "✨", "gold": "✨",
        "rain": "🌧️", "raining": "🌧️", "cloud": "☁️", "clouds": "☁️", "storm": "⛈️",
        "snow": "❄️", "wind": "💨", "sky": "🌌", "window": "🪟",
        "ocean": "🌊", "sea": "🌊", "wave": "🌊", "waves": "🌊", "water": "💧",
        "tear": "💧", "tears": "💧", "cry": "😢", "crying": "😢",
        "eye": "👁️", "eyes": "👁️", "see": "👁️", "look": "👀",
        "fly": "✈️", "flying": "✈️", "plane": "✈️", "aeroplane": "✈️", "airplane": "✈️",
        "home": "🏠", "house": "🏠", "door": "🚪", "bed": "🛏️", "sleep": "😴", "dream": "💭",
        "car": "🚗", "drive": "🚗", "driving": "🚗", "road": "🛣️", "city": "🌆",
        "music": "🎵", "song": "🎶", "sing": "🎤", "dance": "💃", "party": "🎉",
        "time": "⏰", "clock": "🕰️", "wait": "⏳", "money": "💸", "cash": "💵", "crown": "👑",
        "king": "👑", "queen": "👑", "world": "🌍", "earth": "🌍",
        "light": "💡", "lightning": "⚡", "thunder": "⚡", "phone": "📱", "call": "📞",
        "smile": "😊", "happy": "😊", "laugh": "😄", "sad": "🥺", "alone": "🥺", "lonely": "🥀",
        "kiss": "💋", "rose": "🌹", "flower": "🌸", "butterfly": "🦋", "rainbow": "🌈",
        "angel": "👼", "devil": "😈", "ghost": "👻", "magic": "🪄", "rocket": "🚀",
        "coffee": "☕", "wine": "🍷", "drink": "🥂", "diamond": "💎", "ring": "💍",
        "up": "↑", "down": "↓", "why": "❓"
    ]

    private struct DepthWord: Identifiable {
        let id: Int                           // Stable word position in line
        let word: TimedWord
        let depth: Int                        // 0 = active front, 1 = next behind, 2 = deep back
    }

    let context: StyleContext

    var body: some View {
        let reduceMotion = context.settings.reduceMotion
        let lineWords = context.line.words
        let activeIndex = max(0, min(context.line.shown - 1, lineWords.count - 1))
        let windowEnd = min(lineWords.count, activeIndex + Metrics.activeRows)

        // Build reversed depth order: deepest upcoming word rendered at the top/back,
        // active word rendered last at the front/bottom so it glides forward into view.
        let visibleIndices = Array(activeIndex..<windowEnd).reversed()
        let entries = visibleIndices.map { index in
            DepthWord(id: index, word: lineWords[index], depth: index - activeIndex)
        }
        let sizes = fontSizes(for: entries)

        // Smooth music-synced left/right drift: moves with song time and holds steady when paused.
        let songTime = context.position
        let activeWord = lineWords.indices.contains(activeIndex) ? lineWords[activeIndex] : nil
        let activeAge = activeWord.map { max(0, songTime - $0.start) } ?? 1
        let pulseProgress = min(1, activeAge / Metrics.beatPulseWindow)
        let beatPulse = reduceMotion ? 0 : (1 - pulseProgress) * (1 - pulseProgress) * Metrics.beatPulseScale
        let glideX = reduceMotion ? 0 : sin(songTime * Metrics.glideSpeed) * context.canvas.width * Metrics.glideWidth
        let glideY = reduceMotion ? 0 : cos(songTime * Metrics.glideSpeed * 0.5) * context.canvas.height * 0.008
        let roll = reduceMotion ? 0 : sin(songTime * Metrics.glideSpeed * 0.85) * Metrics.glideRollDegrees
        let yaw = reduceMotion ? 0 : sin(songTime * Metrics.glideSpeed * 0.72) * Metrics.glideYawDegrees
        let pitch = reduceMotion ? 0 : cos(songTime * Metrics.glideSpeed * 0.64) * Metrics.glidePitchDegrees

        VStack(alignment: .center, spacing: Metrics.stackSpacing * context.canvas.height) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                row(entry, size: sizes[index], reduceMotion: reduceMotion)
                    .zIndex(Double(Metrics.activeRows - entry.depth))
                    .transition(backToFrontTransition(seed: entry.word.start, reduceMotion: reduceMotion))
            }
        }
        .id(context.line.index)
        .scaleEffect(1 + CGFloat(beatPulse))
        .rotationEffect(.degrees(roll))
        .rotation3DEffect(.degrees(yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.52)
        .rotation3DEffect(.degrees(pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.52)
        .offset(x: glideX, y: glideY)
        .animation(
            reduceMotion ? nil : .spring(response: Metrics.springResponse, dampingFraction: Metrics.springDamping),
            value: context.line.shown
        )
    }

    private func row(_ entry: DepthWord, size: CGFloat, reduceMotion: Bool) -> some View {
        let isFront = entry.depth == 0
        let side = seededUnit(entry.word.start, salt: Salt.side)
        let shiftUnit = seededUnit(entry.word.start, salt: Salt.shift) * 2 - 1
        let tiltUnit = seededUnit(entry.word.start, salt: Salt.tilt) * 2 - 1
        let waveSign: Double = (entry.id % 2 == 0) ? 1 : -1
        let horizontalShift = reduceMotion
            ? 0
            : (shiftUnit * 0.62 + waveSign * 0.38) * context.canvas.width * Metrics.wordShift * (isFront ? 0.45 : 1.0)
        let tilt = reduceMotion ? 0 : tiltUnit * Metrics.wordTiltDegrees
        let opacity = Metrics.depthOpacities[min(entry.depth, Metrics.depthOpacities.count - 1)]
        let blur = Metrics.depthBlurs[min(entry.depth, Metrics.depthBlurs.count - 1)]

        let badge = matchingBadge(for: entry.word.text, size: size, age: context.position - entry.word.start)

        return HStack(spacing: size * Metrics.emojiSpacing) {
            if side < 0.35 { badge }
            Text(entry.word.text)
                .font(context.font(size))
                .foregroundStyle(.white)
            if side >= 0.35 { badge }
        }
        .lineLimit(1)
        .fixedSize()
        .shadow(color: .black.opacity(isFront ? 0.52 : 0.26),
                radius: isFront ? 22 : 10,
                y: isFront ? 5 : 2)
        .rotationEffect(.degrees(tilt))
        .offset(x: horizontalShift)
        .blur(radius: blur)
        .opacity(opacity)
    }

    /// Back-to-front transition: new words enter tiny from deep in the background,
    /// then glide forward and expand past the viewer as they finish.
    private func backToFrontTransition(seed: Double, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let drift = (seededUnit(seed, salt: Salt.shift) * 2 - 1) * context.canvas.width * 0.04
        let insertion = AnyTransition.scale(scale: 0.28)
            .combined(with: .opacity)
            .combined(with: .offset(x: drift, y: -context.band * 0.06))
        let removal = AnyTransition.scale(scale: 1.48)
            .combined(with: .opacity)
            .combined(with: .offset(x: -drift * 1.3, y: context.band * 0.14))
        return .asymmetric(insertion: insertion, removal: removal)
    }

    @ViewBuilder
    private func matchingBadge(for rawWord: String, size: CGFloat, age: Double) -> some View {
        let key = rawWord.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if let emoji = Self.lyricEmojis[key] {
            Text(emoji)
                .font(.system(size: size * Metrics.emojiScale))
                .opacity(age >= 0 ? 1 : 0.85)
        } else if let visual = WordVisuals.shared.visual(for: rawWord) {
            WordIcon(visual: visual, size: size * Metrics.emojiScale, color: .white, age: max(0, age))
        }
    }

    // MARK: Exact font measurement (no jumps or clipping across all Sonic fonts)

    private func fontSizes(for entries: [DepthWord]) -> [CGFloat] {
        guard !entries.isEmpty else { return [] }
        let settings = context.settings
        let reference = settings.font.font(size: 100)
        let capRatio = max(1, reference.capHeight) / 100
        let durations = context.line.words.map { max(0.01, $0.end - $0.start) }
        let mean = durations.reduce(0, +) / Double(max(1, durations.count))

        return entries.map { entry in
            let scale = Metrics.depthScales[min(entry.depth, Metrics.depthScales.count - 1)]
            let emphasis = min(max(sqrt(max(0.01, entry.word.end - entry.word.start) / mean),
                                   Metrics.emphasisRange.lowerBound), Metrics.emphasisRange.upperBound)
            let desiredCap = context.canvas.height * Metrics.capHeight * context.scale * scale * emphasis
            let maxWidth = context.canvas.width * Metrics.maxWordWidth * (entry.depth == 0 ? 1.0 : 0.85)
            let widthAt100 = (entry.word.text as NSString).size(withAttributes: [.font: reference]).width
            let fitted = widthAt100 > 0
                ? min(desiredCap / capRatio, maxWidth * 100 / widthAt100)
                : desiredCap / capRatio
            return max(14, fitted)
        }
    }
}
