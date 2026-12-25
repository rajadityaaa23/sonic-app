import SwiftUI

/// Vector renderer for Apple's transparent double-line tubular Liquid Glass lock-screen clock.
/// Draws every digit `0–9` and the open-arc colon `:` as true parallel hollow glass tubes so the
/// album cover shows right through the interior of each stroke.
struct LiquidTubularClockView: View {
    let date: Date
    var compact = false

    var body: some View {
        let timeString = LockClockFormat.timeString(date)
        let dateString = LockClockFormat.shortDate.string(from: date)
        let digitHeight: CGFloat = compact ? 20 : 108
        let aspect: CGFloat = 0.56
        let digitWidth = digitHeight * aspect
        let colonWidth = digitHeight * 0.28
        let spacing = digitHeight * 0.14

        let totalWidth = timeString.reduce(CGFloat(0)) { sum, ch in
            sum + (ch == ":" ? colonWidth : digitWidth)
        } + spacing * CGFloat(max(0, timeString.count - 1))

        VStack(spacing: compact ? 0 : 8) {
            if !compact {
                Text(dateString)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 2)
            }

            Canvas { graphics, size in
                let tubeWidth = max(compact ? 1.5 : 8.2, digitHeight * 0.076)
                let railGap = tubeWidth * 0.62
                let outerStroke = max(0.55, tubeWidth * 0.16)

                var cursorX = (size.width - totalWidth) * 0.5
                let topY = (size.height - digitHeight) * 0.5

                var skeleton = Path()
                for char in timeString {
                    let isColon = char == ":"
                    let charW = isColon ? colonWidth : digitWidth
                    let rect = CGRect(x: cursorX, y: topY, width: charW, height: digitHeight)
                    skeleton.addPath(Self.glyphPath(for: char, in: rect))
                    cursorX += charW + spacing
                }

                // 1. Subtle grounding shadow so glass floats naturally over bright or dark covers.
                graphics.drawLayer { layer in
                    layer.addFilter(.shadow(color: .black.opacity(0.32), radius: compact ? 1.5 : 10, x: 0, y: compact ? 1 : 4))
                    layer.stroke(
                        skeleton,
                        with: .color(.white.opacity(0.14)),
                        style: StrokeStyle(lineWidth: tubeWidth, lineCap: .round, lineJoin: .round)
                    )
                }

                // 2. Frosted transparent outer glass sheen (album cover shines cleanly through).
                graphics.stroke(
                    skeleton,
                    with: .linearGradient(
                        Gradient(colors: [
                            .white.opacity(0.26),
                            .white.opacity(0.08),
                            .white.opacity(0.20)
                        ]),
                        startPoint: CGPoint(x: 0, y: topY),
                        endPoint: CGPoint(x: 0, y: topY + digitHeight)
                    ),
                    style: StrokeStyle(lineWidth: tubeWidth, lineCap: .round, lineJoin: .round)
                )

                // 3. Twin-rail hollow glass tube rims (stroked outer edge with clear interior).
                let outerOutline = skeleton.strokedPath(StrokeStyle(lineWidth: tubeWidth, lineCap: .round, lineJoin: .round))
                let innerOutline = skeleton.strokedPath(StrokeStyle(lineWidth: max(0.4, railGap), lineCap: .round, lineJoin: .round))

                graphics.stroke(
                    outerOutline,
                    with: .linearGradient(
                        Gradient(colors: [
                            .white.opacity(0.95),
                            .white.opacity(0.55),
                            .white.opacity(0.84)
                        ]),
                        startPoint: CGPoint(x: 0, y: topY),
                        endPoint: CGPoint(x: size.width * 0.25, y: topY + digitHeight)
                    ),
                    style: StrokeStyle(lineWidth: outerStroke, lineCap: .round, lineJoin: .round)
                )

                if !compact {
                    // Inner tubular glass refraction rail for the crisp double-line outline look.
                    graphics.stroke(
                        innerOutline,
                        with: .linearGradient(
                            Gradient(colors: [
                                .white.opacity(0.58),
                                .white.opacity(0.18),
                                .white.opacity(0.46)
                            ]),
                            startPoint: CGPoint(x: 0, y: topY),
                            endPoint: CGPoint(x: 0, y: topY + digitHeight)
                        ),
                        style: StrokeStyle(lineWidth: outerStroke * 0.72, lineCap: .round, lineJoin: .round)
                    )

                    // 4. Tiny upper-left specular glass glint catching Retina light.
                    graphics.drawLayer { glint in
                        glint.translateBy(x: -tubeWidth * 0.16, y: -tubeWidth * 0.18)
                        glint.stroke(
                            outerOutline,
                            with: .linearGradient(
                                Gradient(colors: [.white.opacity(0.65), .clear]),
                                startPoint: CGPoint(x: 0, y: topY),
                                endPoint: CGPoint(x: 0, y: topY + digitHeight * 0.45)
                            ),
                            style: StrokeStyle(lineWidth: outerStroke * 0.55, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
            }
            .frame(width: totalWidth + (compact ? 10 : 32), height: digitHeight + (compact ? 6 : 24))
        }
    }

    // MARK: Coherent double-pipe geometric glyphs (0–9 and open-arc colon)

    private static func glyphPath(for char: Character, in r: CGRect) -> Path {
        var p = Path()
        let x0 = r.minX, x1 = r.maxX, xm = r.midX
        let y0 = r.minY, y1 = r.maxY, ym = r.midY
        let w = r.width, h = r.height
        let rad = min(w, h) * 0.46

        switch char {
        case "0":
            p.addRoundedRect(in: r, cornerSize: CGSize(width: rad, height: rad))

        case "1":
            // Diagonal top-left flag + crisp tall vertical stem.
            p.move(to: CGPoint(x: x0 + w * 0.10, y: y0 + h * 0.22))
            p.addLine(to: CGPoint(x: xm + w * 0.08, y: y0))
            p.move(to: CGPoint(x: xm + w * 0.08, y: y0))
            p.addLine(to: CGPoint(x: xm + w * 0.08, y: y1))

        case "2":
            // Sweeping rounded arch dropping diagonally straight down-left to flat base.
            p.move(to: CGPoint(x: x0 + w * 0.06, y: y0 + h * 0.26))
            p.addQuadCurve(to: CGPoint(x: xm, y: y0), control: CGPoint(x: x0 + w * 0.16, y: y0))
            p.addQuadCurve(to: CGPoint(x: x1 - w * 0.04, y: y0 + h * 0.24), control: CGPoint(x: x1 - w * 0.06, y: y0))
            p.addQuadCurve(to: CGPoint(x: x1 - w * 0.14, y: y0 + h * 0.45), control: CGPoint(x: x1, y: y0 + h * 0.36))
            p.addLine(to: CGPoint(x: x0 + w * 0.06, y: y1))
            p.addLine(to: CGPoint(x: x1, y: y1))

        case "3":
            p.move(to: CGPoint(x: x0 + w * 0.08, y: y0 + h * 0.18))
            p.addQuadCurve(to: CGPoint(x: xm, y: y0), control: CGPoint(x: x0 + w * 0.18, y: y0))
            p.addQuadCurve(to: CGPoint(x: x1 - w * 0.04, y: y0 + h * 0.24), control: CGPoint(x: x1, y: y0))
            p.addQuadCurve(to: CGPoint(x: xm - w * 0.04, y: ym), control: CGPoint(x: x1, y: ym))
            p.addQuadCurve(to: CGPoint(x: x1, y: y0 + h * 0.76), control: CGPoint(x: x1, y: ym))
            p.addQuadCurve(to: CGPoint(x: xm, y: y1), control: CGPoint(x: x1, y: y1))
            p.addQuadCurve(to: CGPoint(x: x0 + w * 0.06, y: y1 - h * 0.18), control: CGPoint(x: x0 + w * 0.14, y: y1))

        case "4":
            // Tall diagonal slash + extended horizontal crossbar past vertical stem.
            p.move(to: CGPoint(x: x1 - w * 0.24, y: y0))
            p.addLine(to: CGPoint(x: x0 + w * 0.02, y: y0 + h * 0.68))
            p.addLine(to: CGPoint(x: x1 + w * 0.04, y: y0 + h * 0.68))
            p.move(to: CGPoint(x: x1 - w * 0.24, y: y0))
            p.addLine(to: CGPoint(x: x1 - w * 0.24, y: y1))

        case "5":
            p.move(to: CGPoint(x: x1 - w * 0.06, y: y0))
            p.addLine(to: CGPoint(x: x0 + w * 0.12, y: y0))
            p.addLine(to: CGPoint(x: x0 + w * 0.08, y: y0 + h * 0.44))
            p.addQuadCurve(to: CGPoint(x: xm + w * 0.04, y: y0 + h * 0.39), control: CGPoint(x: x0 + w * 0.24, y: y0 + h * 0.38))
            p.addQuadCurve(to: CGPoint(x: x1, y: y0 + h * 0.70), control: CGPoint(x: x1, y: y0 + h * 0.40))
            p.addQuadCurve(to: CGPoint(x: xm, y: y1), control: CGPoint(x: x1, y: y1))
            p.addQuadCurve(to: CGPoint(x: x0 + w * 0.06, y: y1 - h * 0.16), control: CGPoint(x: x0 + w * 0.14, y: y1))

        case "6":
            p.move(to: CGPoint(x: x1 - w * 0.14, y: y0 + h * 0.10))
            p.addQuadCurve(to: CGPoint(x: xm, y: y0), control: CGPoint(x: x1 - w * 0.28, y: y0))
            p.addQuadCurve(to: CGPoint(x: x0 + w * 0.02, y: ym), control: CGPoint(x: x0, y: y0))
            p.addLine(to: CGPoint(x: x0 + w * 0.02, y: y1 - h * 0.26))
            p.addQuadCurve(to: CGPoint(x: xm, y: y1), control: CGPoint(x: x0 + w * 0.02, y: y1))
            p.addQuadCurve(to: CGPoint(x: x1, y: y1 - h * 0.28), control: CGPoint(x: x1, y: y1))
            p.addQuadCurve(to: CGPoint(x: xm, y: y0 + h * 0.44), control: CGPoint(x: x1, y: y0 + h * 0.44))
            p.addQuadCurve(to: CGPoint(x: x0 + w * 0.02, y: y0 + h * 0.64), control: CGPoint(x: x0 + w * 0.08, y: y0 + h * 0.44))

        case "7":
            p.move(to: CGPoint(x: x0 + w * 0.02, y: y0))
            p.addLine(to: CGPoint(x: x1, y: y0))
            p.addLine(to: CGPoint(x: x0 + w * 0.26, y: y1))

        case "8":
            let topRect = CGRect(x: x0 + w * 0.08, y: y0, width: w * 0.84, height: h * 0.46)
            let botRect = CGRect(x: x0, y: y0 + h * 0.46, width: w, height: h * 0.54)
            p.addRoundedRect(in: topRect, cornerSize: CGSize(width: topRect.height * 0.48, height: topRect.height * 0.48))
            p.addRoundedRect(in: botRect, cornerSize: CGSize(width: botRect.height * 0.48, height: botRect.height * 0.48))

        case "9":
            p.move(to: CGPoint(x: x0 + w * 0.14, y: y1 - h * 0.10))
            p.addQuadCurve(to: CGPoint(x: xm, y: y1), control: CGPoint(x: x0 + w * 0.28, y: y1))
            p.addQuadCurve(to: CGPoint(x: x1 - w * 0.02, y: ym), control: CGPoint(x: x1, y: y1))
            p.addLine(to: CGPoint(x: x1 - w * 0.02, y: y0 + h * 0.26))
            p.addQuadCurve(to: CGPoint(x: xm, y: y0), control: CGPoint(x: x1 - w * 0.02, y: y0))
            p.addQuadCurve(to: CGPoint(x: x0, y: y0 + h * 0.28), control: CGPoint(x: x0, y: y0))
            p.addQuadCurve(to: CGPoint(x: xm, y: y0 + h * 0.56), control: CGPoint(x: x0, y: y0 + h * 0.56))
            p.addQuadCurve(to: CGPoint(x: x1 - w * 0.02, y: y0 + h * 0.36), control: CGPoint(x: x1 - w * 0.08, y: y0 + h * 0.56))

        case ":":
            // Distinctive hollow dot wrapped by an outer open C-arc on the right.
            let dotR = min(w, h) * 0.20
            let arcR = dotR * 2.15
            for cy in [y0 + h * 0.30, y0 + h * 0.72] {
                let c = CGPoint(x: xm - dotR * 0.25, y: cy)
                p.addEllipse(in: CGRect(x: c.x - dotR, y: c.y - dotR, width: dotR * 2, height: dotR * 2))
                p.addArc(center: c, radius: arcR, startAngle: .degrees(-68), endAngle: .degrees(68), clockwise: false)
            }

        default:
            break
        }
        return p
    }
}
