import SwiftUI

/// Pure, stateless continuous Z-depth lyric interpolation and layout model for `AeroplaneStyle`.
/// Covered by SelfCheck.swift.
enum AeroplaneFlowModel {
    static let maxVisibleWords = 4
    static let minDepth = -1.28
    static let maxDepth = 3.05

    struct FlowWordState: Identifiable, Equatable {
        let id: Int
        let word: TimedWord
        let depthOffset: Double
        var scale: CGFloat
        var y: CGFloat
        let xOffset: CGFloat
        let opacity: Double
        let blurRadius: CGFloat
        let radialStreakStrength: Double
        var fontSize: CGFloat
    }

    private static func isSortedByStart(_ words: [TimedWord]) -> Bool {
        guard words.count > 1 else { return true }
        for idx in 1..<words.count where words[idx].start < words[idx - 1].start {
            return false
        }
        return true
    }

    private static func chronologicalWords(_ words: [TimedWord]) -> [TimedWord] {
        isSortedByStart(words) ? words : words.sorted { $0.start < $1.start }
    }

    /// Monotonically increasing continuous word cursor across the full `words` array,
    /// interpolating smoothly across words and across line boundaries with zero snapping.
    static func continuousCursor(in words: [TimedWord], at position: Double) -> Double {
        guard !words.isEmpty else { return 0 }
        return continuousCursorSorted(in: chronologicalWords(words), at: position)
    }

    private static func continuousCursorSorted(in words: [TimedWord], at position: Double) -> Double {
        guard !words.isEmpty else { return 0 }
        let n = words.count

        if position < words[0].start {
            let dt = words[0].start - position
            let lead = min(1.2, dt / 0.55)
            return -lead - dt * 0.001
        }

        let lastIdx = n - 1
        let lastWord = words[lastIdx]
        if position >= lastWord.start {
            let wordEnd = max(lastWord.start + 0.05, lastWord.end)
            let span = wordEnd - lastWord.start
            let dt = position - lastWord.start
            if position <= wordEnd {
                let u = min(max(dt / span, 0), 1)
                return Double(lastIdx) + 0.65 * easeCurve(u)
            } else {
                let post = position - wordEnd
                return Double(lastIdx) + 0.65 + min(0.70, post / 0.48) + post * 0.001
            }
        }

        // Binary search for the largest index i with words[i].start <= position
        var lo = 0
        var hi = lastIdx
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if words[mid].start <= position {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        let i = lo
        let current = words[i]
        let nextStart = max(current.start + 0.05, words[i + 1].start)
        let span = nextStart - current.start
        let wordEnd = max(current.start + 0.04, min(nextStart, current.end))
        let silenceGap = nextStart - wordEnd

        // Long interlude/line gap: finish exiting word cleanly, drift gently during gap, glide next word in.
        if silenceGap > 1.25 {
            let exitEnd = min(nextStart - 0.35, wordEnd + 0.45)
            let enterStart = max(exitEnd, nextStart - 0.38)
            if position <= exitEnd {
                let u = min(max((position - current.start) / max(0.05, exitEnd - current.start), 0), 1)
                return Double(i) + 0.90 * easeCurve(u)
            } else if position <= enterStart {
                let u = min(max((position - exitEnd) / max(0.01, enterStart - exitEnd), 0), 1)
                return Double(i) + 0.90 + 0.04 * u
            } else {
                let u = min(max((position - enterStart) / max(0.05, nextStart - enterStart), 0), 1)
                return Double(i) + 0.94 + 0.06 * smoothstep(u)
            }
        }

        let u = min(max((position - current.start) / span, 0), 1)
        return Double(i) + easeCurve(u)
    }

    /// Computes up to 4 simultaneously visible words sorted back-to-front by Z-depth.
    static func wordStates(
        in lyrics: TimedLyrics,
        at position: Double,
        canvas: CGSize,
        band: CGFloat,
        scale: Double,
        font: NSFont? = nil,
        reduceMotion: Bool = false,
        flowDirection: LyricFlowDirection = .backwardToForward,
        hasBadge: ((String) -> Bool)? = nil
    ) -> [FlowWordState] {
        let words = chronologicalWords(lyrics.words)
        guard !words.isEmpty, canvas.width > 1, band > 1 else { return [] }

        let cursor = continuousCursorSorted(in: words, at: position)
        let activeY = band * 0.48
        let referenceFont = font ?? NSFont.systemFont(ofSize: 100, weight: .bold)
        let capRatio = max(1.0, referenceFont.capHeight) / 100.0
        let durations = words.map { max(0.05, $0.end - $0.start) }
        let meanDuration = durations.reduce(0, +) / Double(max(1, durations.count))

        var candidates: [(index: Int, depth: Double)] = []
        let minIndex: Int
        let maxIndex: Int
        if flowDirection == .forwardToBackward {
            minIndex = max(0, Int(floor(cursor - maxDepth)) - 1)
            maxIndex = min(words.count - 1, Int(ceil(cursor - minDepth)) + 1)
        } else {
            minIndex = max(0, Int(floor(cursor + minDepth)) - 1)
            maxIndex = min(words.count - 1, Int(ceil(cursor + maxDepth)) + 1)
        }
        if minIndex <= maxIndex {
            for idx in minIndex...maxIndex {
                let rawDepth = Double(idx) - cursor
                let d = flowDirection == .forwardToBackward ? -rawDepth : rawDepth
                if d >= minDepth && d <= maxDepth {
                    candidates.append((idx, d))
                }
            }
        }

        // Keep at most maxVisibleWords prioritized by proximity to focal plane (d = 0)
        if candidates.count > maxVisibleWords {
            candidates.sort { abs($0.depth) < abs($1.depth) }
            candidates = Array(candidates.prefix(maxVisibleWords))
        }

        // Render back-to-front (largest depth first, outgoing/foreground last)
        candidates.sort { $0.depth > $1.depth }

        var states = candidates.map { item -> FlowWordState in
            let word = words[item.index]
            let d = item.depth

            let depthScale: Double
            let y: CGFloat
            let opacity: Double
            let blur: CGFloat
            let streak: Double

            if d >= 0 {
                // Upcoming & active foreground words emerging smoothly from horizon
                depthScale = max(0.18, 1.0 / (1.0 + 0.78 * d))
                let horizonLift = 1.0 - exp(-0.98 * d)
                y = activeY - band * CGFloat(0.42 * horizonLift)
                opacity = max(0.0, min(1.0, 1.0 - 0.25 * d))
                let nearFocus = max(0.0, d - 0.22)
                blur = CGFloat(1.30 * nearFocus)
                streak = 0.0
            } else {
                // Outgoing words accelerate forward & downward cleanly inside safe band with radial zoom-motion blur
                let exitT = min(1.0, max(0.0, -d / abs(minDepth))) // 0 ... 1.0
                depthScale = 1.0 + 0.78 * pow(exitT, 1.25)
                y = activeY + band * CGFloat(0.28 * pow(exitT, 1.25))
                let fade = max(0.0, 1.0 - exitT)
                opacity = pow(fade, 0.90)
                let exitBlurStart = max(0.0, exitT - 0.08)
                blur = CGFloat(min(5.0, 5.6 * pow(exitBlurStart, 1.10)))
                streak = min(1.0, max(0.0, (exitT - 0.04) * 1.65))
            }

            let wordDur = max(0.05, word.end - word.start)
            let emphasis = min(max(sqrt(wordDur / meanDuration), 0.90), 1.18)
            let desiredCap = canvas.height * 0.118 * scale * depthScale * emphasis
            let maxWidthFactor = d < 0 ? 0.82 : (d < 0.35 ? 0.74 : 0.62)
            let maxWidth = canvas.width * maxWidthFactor
            let badgeWidthAt100: CGFloat = (d >= 0 && (hasBadge?(word.text) ?? false)) ? 85.0 : 0.0
            let widthAt100 = max(1.0, (word.text as NSString).size(withAttributes: [.font: referenceFont]).width + badgeWidthAt100)
            let fittedSize = min(desiredCap / capRatio, maxWidth * 100.0 / widthAt100)
            let fontSize = max(12.0, fittedSize)

            // Subtle organic horizontal sway per word that centers cleanly as word reaches foreground
            let shiftUnit = seededUnit(word.start, salt: 0xAE02) * 2.0 - 1.0
            let waveSign: Double = (item.index % 2 == 0) ? 1.0 : -1.0
            let swayAttenuation = d >= 0 ? (0.35 + 0.65 * min(1.0, d)) : 0.25
            let xOffset = reduceMotion
                ? 0
                : CGFloat((shiftUnit * 0.55 + waveSign * 0.45) * canvas.width * 0.032 * swayAttenuation)

            return FlowWordState(
                id: item.index,
                word: word,
                depthOffset: d,
                scale: CGFloat(depthScale),
                y: y,
                xOffset: xOffset,
                opacity: opacity,
                blurRadius: blur,
                radialStreakStrength: streak,
                fontSize: fontSize
            )
        }

        // Post-layout vertical spacing pass over upcoming/active words (d >= 0, sorted ascending by d)
        let fgIndices = states.indices
            .filter { states[$0].depthOffset >= 0 }
            .sorted { states[$0].depthOffset < states[$1].depthOffset }
        if !fgIndices.isEmpty {
            let minGap = max(8.0, band * 0.024)
            let topMargin = max(4.0, band * 0.015)

            // If the frontmost d >= 0 word is still upcoming (d >= 0.45), ensure it clears the exiting foreground word.
            if let nearestExit = states.filter({ $0.depthOffset < 0 }).max(by: { $0.depthOffset < $1.depthOffset }) {
                let anchorIdx = fgIndices[0]
                if states[anchorIdx].depthOffset >= 0.45 {
                    let requiredY = nearestExit.y - (nearestExit.fontSize * 0.48 + states[anchorIdx].fontSize * 0.54 + minGap)
                    if states[anchorIdx].y > requiredY {
                        states[anchorIdx].y = requiredY
                    }
                }
            }

            if fgIndices.count > 1 {
                let anchorIdx = fgIndices[0]
                let availForUpcoming = (states[anchorIdx].y - states[anchorIdx].fontSize * 0.48 - topMargin)
                    - CGFloat(fgIndices.count - 1) * minGap
                let neededForUpcoming = fgIndices.dropFirst().reduce(CGFloat(0)) { $0 + states[$1].fontSize * 0.96 }
                if neededForUpcoming > 0 && neededForUpcoming > availForUpcoming {
                    if availForUpcoming >= CGFloat(fgIndices.count - 1) * 12.0 * 0.96 {
                        let shrink = max(0.50, availForUpcoming / neededForUpcoming)
                        for idx in fgIndices.dropFirst() {
                            let oldSize = states[idx].fontSize
                            let newSize = max(12.0, oldSize * shrink)
                            states[idx].scale = max(0.18, states[idx].scale * (newSize / oldSize))
                            states[idx].fontSize = newSize
                        }
                    } else {
                        let totalNeeded = states[anchorIdx].fontSize * 0.48 + neededForUpcoming
                        let totalAvail = max(CGFloat(fgIndices.count) * 12.0 * 0.96,
                                             states[anchorIdx].y - topMargin - CGFloat(fgIndices.count - 1) * minGap)
                        let shrink = min(1.0, max(0.45, totalAvail / max(1.0, totalNeeded)))
                        for idx in fgIndices {
                            let oldSize = states[idx].fontSize
                            let newSize = max(12.0, oldSize * shrink)
                            states[idx].scale = max(0.18, states[idx].scale * (newSize / oldSize))
                            states[idx].fontSize = newSize
                        }
                    }
                }

                for k in 1..<fgIndices.count {
                    let prev = states[fgIndices[k - 1]]
                    let curIdx = fgIndices[k]
                    let requiredY = prev.y - (prev.fontSize * 0.48 + states[curIdx].fontSize * 0.48 + minGap)
                    if states[curIdx].y > requiredY {
                        states[curIdx].y = requiredY
                    }
                }
            }
        }

        return states
    }

    /// Strictly increasing curve with crisp hold on the sung word (u <= 0.45) then fluid transition.
    private static func easeCurve(_ u: Double) -> Double {
        let clamped = min(max(u, 0), 1)
        let ramp = smoothstep(min(max((clamped - 0.32) / 0.68, 0), 1))
        return 0.12 * clamped + 0.88 * ramp
    }

    private static func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Aeroplane: lyrics emerge smoothly from deep in the background and glide forward toward the
/// viewer in continuous Z-depth, with radial zoom-motion blur on exit and compact matching badges.
struct AeroplaneStyle: View {
    private enum Metrics {
        static let emojiScale = 0.50
        static let emojiSpacing = 0.18
        static let glideWidth = 0.018
        static let glideSpeed = 0.95
        static let glideRollDegrees = 1.6
        static let glideYawDegrees = 4.2
        static let glidePitchDegrees = 1.4
        static let beatPulseScale = 0.025
        static let beatPulseWindow = 0.36
    }

    private enum Salt {
        static let side: UInt64 = 0xAE01, tilt: UInt64 = 0xAE03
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

    let context: StyleContext

    var body: some View {
        let reduceMotion = context.settings.reduceMotion
        let referenceFont = context.settings.font.font(size: 100)
        let states = AeroplaneFlowModel.wordStates(
            in: context.lyrics,
            at: context.position,
            canvas: context.canvas,
            band: context.band,
            scale: context.scale,
            font: referenceFont,
            reduceMotion: reduceMotion,
            flowDirection: context.settings.lyricFlowDirection,
            hasBadge: { Self.hasBadge(for: $0) }
        )

        let songTime = context.position
        let activeState = states.min(by: { abs($0.depthOffset) < abs($1.depthOffset) })
        let activeAge = activeState.map { max(0, songTime - $0.word.start) } ?? 1
        let pulseProgress = min(1, activeAge / Metrics.beatPulseWindow)
        let beatPulse = reduceMotion ? 0 : (1 - pulseProgress) * (1 - pulseProgress) * Metrics.beatPulseScale
        let glideX = reduceMotion ? 0 : sin(songTime * Metrics.glideSpeed) * context.canvas.width * Metrics.glideWidth
        let glideY = reduceMotion ? 0 : cos(songTime * Metrics.glideSpeed * 0.5) * context.canvas.height * 0.006
        let roll = reduceMotion ? 0 : sin(songTime * Metrics.glideSpeed * 0.85) * Metrics.glideRollDegrees
        let yaw = reduceMotion ? 0 : sin(songTime * Metrics.glideSpeed * 0.72) * Metrics.glideYawDegrees
        let pitch = reduceMotion ? 0 : cos(songTime * Metrics.glideSpeed * 0.64) * Metrics.glidePitchDegrees

        let vanishingPoint = CGPoint(x: context.canvas.width * 0.50, y: context.band * 0.14)

        ZStack {
            ForEach(states) { state in
                wordLayer(state, vanishingPoint: vanishingPoint, reduceMotion: reduceMotion)
            }
        }
        .frame(width: context.canvas.width, height: context.band)
        .scaleEffect(1 + CGFloat(beatPulse))
        .rotationEffect(.degrees(roll))
        .rotation3DEffect(.degrees(yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.52)
        .rotation3DEffect(.degrees(pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.52)
        .offset(x: glideX, y: glideY)
    }

    @ViewBuilder
    private func wordLayer(_ state: AeroplaneFlowModel.FlowWordState, vanishingPoint: CGPoint, reduceMotion: Bool) -> some View {
        let isForeground = abs(state.depthOffset) <= 0.25
        let isExiting = state.depthOffset < 0
        let side = seededUnit(state.word.start, salt: Salt.side)
        let tiltUnit = seededUnit(state.word.start, salt: Salt.tilt) * 2 - 1
        let tilt = reduceMotion ? 0 : tiltUnit * (isExiting ? 1.2 : 2.1)
        let wordCenter = CGPoint(x: context.canvas.width * 0.50 + state.xOffset, y: state.y)
        let textColor = isForeground
            ? Color.white
            : (isExiting ? Color(red: 1.0, green: 0.992, blue: 0.949) : Color.white.opacity(0.95))

        ZStack {
            // Radial zoom-motion blur ghost streaks radiating from the vanishing point for exiting words
            if isExiting && state.radialStreakStrength > 0.03 && !reduceMotion {
                let rayX = wordCenter.x - vanishingPoint.x
                let rayY = wordCenter.y - vanishingPoint.y
                let stepCount = 10
                ForEach(0..<stepCount, id: \.self) { step in
                    let frac = (Double(step) / Double(stepCount - 1)) - 0.30 // -0.30 ... +0.70 along ray
                    let streakOffset = CGSize(
                        width: rayX * CGFloat(frac * 0.28 * state.radialStreakStrength),
                        height: rayY * CGFloat(frac * 0.28 * state.radialStreakStrength)
                    )
                    let ghostScale = 1.0 + CGFloat(frac * 0.20 * state.radialStreakStrength)
                    let ghostAlpha = state.opacity * 0.36 * state.radialStreakStrength * (1.0 - abs(frac) * 0.30)

                    Text(state.word.text)
                        .font(context.font(state.fontSize))
                        .foregroundStyle(textColor)
                        .lineLimit(1)
                        .fixedSize()
                        .scaleEffect(ghostScale)
                        .offset(streakOffset)
                        .shadow(color: .black.opacity(0.42), radius: 8, y: 2)
                        .blur(radius: min(4.5, state.blurRadius * 0.70 + 1.5))
                        .opacity(ghostAlpha)
                }
            }

            HStack(spacing: state.fontSize * Metrics.emojiSpacing) {
                if side < 0.35 && !isExiting {
                    matchingBadge(for: state.word.text, size: state.fontSize, age: context.position - state.word.start)
                }
                Text(state.word.text)
                    .font(context.font(state.fontSize))
                    .foregroundStyle(textColor)
                if side >= 0.35 && !isExiting {
                    matchingBadge(for: state.word.text, size: state.fontSize, age: context.position - state.word.start)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .shadow(color: .black.opacity(isExiting ? 0.65 : (isForeground ? 0.55 : 0.30)),
                    radius: isForeground ? 20 : (isExiting ? 14 : 10),
                    y: isForeground ? 5 : (isExiting ? 3 : 2))
            .blur(radius: state.blurRadius)
            .opacity(state.opacity)
        }
        .rotationEffect(.degrees(tilt))
        .position(wordCenter)
    }

    private static func hasBadge(for rawWord: String) -> Bool {
        let key = rawWord.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return lyricEmojis[key] != nil || WordVisuals.shared.visual(for: rawWord) != nil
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
}
