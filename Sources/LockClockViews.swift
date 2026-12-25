import SwiftUI

/// Ten distinct real-time digital lock-screen clocks, selectable from the dedicated Clock panel.
enum LockClockStyle: String, CaseIterable {
    case liquidRetina = "Liquid Retina"
    case windows11 = "Windows 11"
    case windows10 = "Windows 10 Metro"
    case glassOutline = "Liquid Glass Outline"
    case stackedPoster = "Stacked Poster"
    case classicSerif = "Classic Serif"
    case cyberMono = "Cyber Monospace"
    case retroLED = "Retro LED"
    case minimalPill = "Minimal Pill"
    case neonVapor = "Neon Vapor"

    var subtitle: String {
        switch self {
        case .liquidRetina: return "MacBook frosted glass sheen"
        case .windows11: return "Fluent bold time & full date"
        case .windows10: return "Light modern Metro typography"
        case .glassOutline: return "Hollow luminous glass stencil"
        case .stackedPoster: return "Bold 2-row vertical stack"
        case .classicSerif: return "Editorial serif & small-caps"
        case .cyberMono: return "Monospace with live seconds"
        case .retroLED: return "Glowing digital alarm display"
        case .minimalPill: return "Sleek horizontal glass capsule"
        case .neonVapor: return "Album-tinted iridescent halo"
        }
    }
}

/// Renders any of the 10 clock styles at full lock-screen scale or as a compact preview inside `ClockPanel`.
/// Shared by both places so the preview always matches what appears on the lock screen.
struct LockClockView: View {
    let style: LockClockStyle
    let date: Date
    var palette: [NSColor]? = nil
    var compact = false

    private var accentColor: Color {
        if let first = palette?.first { return Color(nsColor: first) }
        return Color(red: 0.45, green: 0.72, blue: 1.0)
    }

    private var secondaryColor: Color {
        if let second = palette?.dropFirst().first { return Color(nsColor: second) }
        return Color(red: 0.92, green: 0.48, blue: 0.78)
    }

    var body: some View {
        let scale: CGFloat = compact ? 0.24 : 1.0
        Group {
            switch style {
            case .liquidRetina: liquidRetina(scale: scale)
            case .windows11: windows11(scale: scale)
            case .windows10: windows10(scale: scale)
            case .glassOutline: glassOutline(scale: scale)
            case .stackedPoster: stackedPoster(scale: scale)
            case .classicSerif: classicSerif(scale: scale)
            case .cyberMono: cyberMono(scale: scale)
            case .retroLED: retroLED(scale: scale)
            case .minimalPill: minimalPill(scale: scale)
            case .neonVapor: neonVapor(scale: scale)
            }
        }
    }

    // 1. Liquid Retina (authentic transparent double-line tubular glass clock)
    private func liquidRetina(scale: CGFloat) -> some View {
        LiquidTubularClockView(date: date, compact: compact)
    }

    // 2. Windows 11 (Fluent UI bold sans-serif + full spelled-out date)
    private func windows11(scale: CGFloat) -> some View {
        VStack(spacing: 4 * scale) {
            Text(Self.timeString(date))
                .font(.system(size: 96 * scale, weight: .semibold, design: .default))
                .monospacedDigit().tracking(-1.5 * scale)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.32), radius: 14 * scale, y: 4 * scale)
            if !compact {
                Text(Self.fullDate.string(from: date))
                    .font(.system(size: 20 * scale, weight: .medium, design: .default))
                    .foregroundStyle(.white.opacity(0.92))
                    .shadow(color: .black.opacity(0.30), radius: 8, y: 2)
            }
        }
    }

    // 3. Windows 10 Metro (thin/light crisp sans-serif + uppercase date)
    private func windows10(scale: CGFloat) -> some View {
        VStack(spacing: 4 * scale) {
            Text(Self.timeString(date))
                .font(.system(size: 102 * scale, weight: .ultraLight, design: .default))
                .monospacedDigit().tracking(-1 * scale)
                .foregroundStyle(.white.opacity(0.96))
                .shadow(color: .black.opacity(0.26), radius: 12 * scale, y: 3 * scale)
            if !compact {
                Text(Self.fullDate.string(from: date).uppercased())
                    .font(.system(size: 16 * scale, weight: .regular, design: .default))
                    .tracking(2.2 * scale)
                    .foregroundStyle(.white.opacity(0.84))
            }
        }
    }

    // 4. Liquid Glass Outline (transparent frosted glass rim stencil)
    private func glassOutline(scale: CGFloat) -> some View {
        let time = LockClockFormat.timeString(date)
        let font = Font.system(size: 94 * scale, weight: .bold, design: .rounded)
        let edge = compact ? 0.7 : 2.0
        return VStack(spacing: 2 * scale) {
            if !compact {
                Text(LockClockFormat.shortDate.string(from: date))
                    .font(.system(size: 19 * scale, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.26), radius: 8, y: 2)
            }
            ZStack {
                // Punch the un-offset glyph out of the 8 offset copies so the interior stays genuinely hollow.
                ZStack {
                    ForEach(0..<8, id: \.self) { index in
                        let angle = Double(index) * (.pi / 4.0)
                        Text(time)
                            .font(font).monospacedDigit().tracking(-1.5 * scale)
                            .foregroundStyle(.white)
                            .offset(x: CGFloat(cos(angle)) * edge, y: CGFloat(sin(angle)) * edge)
                    }
                    Text(time)
                        .font(font).monospacedDigit().tracking(-1.5 * scale)
                        .foregroundStyle(.black)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                .opacity(0.92)

                // Subtle frosted sheen inside the punched-out silhouette.
                Text(time)
                    .font(font).monospacedDigit().tracking(-1.5 * scale)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white.opacity(0.18), .white.opacity(0.05)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
            }
            .shadow(color: .white.opacity(0.22), radius: 6 * scale)
            .shadow(color: .black.opacity(0.26), radius: 10 * scale, y: 3 * scale)
        }
    }

    // 5. Stacked Poster (editorial 2-row HH / MM)
    private func stackedPoster(scale: CGFloat) -> some View {
        let (hour, minute) = Self.hourMinute(date)
        let fontSize: CGFloat = compact ? 15 : 82
        return VStack(spacing: compact ? -3 : -22) {
            if compact {
                Text("\(hour):\(minute)")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            } else {
                Text(hour)
                    .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.95))
                Text(minute)
                    .font(.system(size: fontSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.76))
                Text(Self.shortDate.string(from: date).uppercased())
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .tracking(3.0)
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.top, 16)
            }
        }
        .shadow(color: .black.opacity(0.34), radius: 14 * scale, y: 4 * scale)
    }

    // 6. Classic Serif (high-contrast editorial typography)
    private func classicSerif(scale: CGFloat) -> some View {
        VStack(spacing: 4 * scale) {
            Text(Self.timeString(date))
                .font(.system(size: 94 * scale, weight: .regular, design: .serif))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.95))
                .shadow(color: .black.opacity(0.32), radius: 12 * scale, y: 4 * scale)
            if !compact {
                Text(Self.fullDate.string(from: date).uppercased())
                    .font(.system(size: 13 * scale, weight: .medium, design: .serif))
                    .tracking(3.4 * scale)
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
    }

    // 7. Cyber Monospace (with live seconds and gentle colon pulse)
    private func cyberMono(scale: CGFloat) -> some View {
        let components = Calendar.current.dateComponents([.second], from: date)
        let blink = (components.second ?? 0) % 2 == 0 ? 1.0 : 0.45
        let (hour, minute) = Self.hourMinute(date)
        let seconds = String(format: "%02d", components.second ?? 0)
        return VStack(spacing: 6 * scale) {
            HStack(alignment: .lastTextBaseline, spacing: 2 * scale) {
                Text(hour)
                Text(":").opacity(blink)
                Text(minute)
                if !compact {
                    Text(":\(seconds)")
                        .font(.system(size: 38 * scale, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(red: 0.62, green: 0.94, blue: 1.0))
                }
            }
            .font(.system(size: 74 * scale, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .shadow(color: Color(red: 0.35, green: 0.85, blue: 1.0).opacity(0.45), radius: 14 * scale)
            if !compact {
                Text(Self.isoDate.string(from: date))
                    .font(.system(size: 14 * scale, weight: .medium, design: .monospaced))
                    .tracking(2.8 * scale)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    // 8. Retro LED (warm glowing digital alarm clock inside dark glass bezel)
    private func retroLED(scale: CGFloat) -> some View {
        let components = Calendar.current.dateComponents([.second], from: date)
        let seconds = String(format: "%02d", components.second ?? 0)
        let amber = Color(red: 1.0, green: 0.84, blue: 0.54)
        return VStack(spacing: 4 * scale) {
            HStack(alignment: .lastTextBaseline, spacing: 6 * scale) {
                Text(Self.timeString(date))
                    .font(.system(size: compact ? 18 : 74, weight: .bold, design: .monospaced))
                if !compact {
                    Text(seconds)
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .opacity(0.78)
                }
            }
            .foregroundStyle(amber)
            .shadow(color: amber.opacity(0.55), radius: compact ? 4 : 14)
            if !compact {
                Text(Self.shortDate.string(from: date).uppercased())
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(2.6)
                    .foregroundStyle(amber.opacity(0.70))
            }
        }
        .padding(.horizontal, compact ? 10 : 28)
        .padding(.vertical, compact ? 4 : 16)
        .background(
            RoundedRectangle(cornerRadius: compact ? 8 : 20, style: .continuous)
                .fill(Color.black.opacity(0.46))
                .overlay(
                    RoundedRectangle(cornerRadius: compact ? 8 : 20, style: .continuous)
                        .strokeBorder(amber.opacity(0.28), lineWidth: 1)
                )
        )
    }

    // 9. Minimal Pill (sleek frosted horizontal capsule)
    private func minimalPill(scale: CGFloat) -> some View {
        HStack(spacing: compact ? 5 : 14) {
            Text(Self.timeString(date))
                .font(.system(size: compact ? 16 : 36, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            if !compact {
                Circle().fill(.white.opacity(0.45)).frame(width: 5, height: 5)
                Text(Self.shortDate.string(from: date))
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.84))
            }
        }
        .padding(.horizontal, compact ? 10 : 28)
        .padding(.vertical, compact ? 4 : 12)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.white.opacity(0.10)))
        )
        .overlay(
            Capsule().strokeBorder(
                LinearGradient(
                    colors: [.white.opacity(0.65), .white.opacity(0.18), .white.opacity(0.42)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        )
        .shadow(color: .black.opacity(0.28), radius: compact ? 4 : 16, y: compact ? 2 : 6)
    }

    // 10. Neon Vapor (album-tinted iridescent halo)
    private func neonVapor(scale: CGFloat) -> some View {
        let time = Self.timeString(date)
        return VStack(spacing: 4 * scale) {
            ZStack {
                Text(time)
                    .font(.system(size: 92 * scale, weight: .bold, design: .rounded))
                    .monospacedDigit().tracking(-1.5 * scale)
                    .foregroundStyle(accentColor.opacity(0.85))
                    .offset(x: -2.5 * scale, y: -1 * scale)
                    .blur(radius: 10 * scale)
                Text(time)
                    .font(.system(size: 92 * scale, weight: .bold, design: .rounded))
                    .monospacedDigit().tracking(-1.5 * scale)
                    .foregroundStyle(secondaryColor.opacity(0.80))
                    .offset(x: 2.5 * scale, y: 1.5 * scale)
                    .blur(radius: 10 * scale)
                Text(time)
                    .font(.system(size: 92 * scale, weight: .bold, design: .rounded))
                    .monospacedDigit().tracking(-1.5 * scale)
                    .foregroundStyle(.white)
            }
            if !compact {
                Text(Self.shortDate.string(from: date))
                    .font(.system(size: 18 * scale, weight: .semibold, design: .rounded))
                    .tracking(1.6 * scale)
                    .foregroundStyle(.white.opacity(0.90))
                    .shadow(color: accentColor.opacity(0.55), radius: 10)
            }
        }
    }

    // MARK: Formatting (shared with LiquidTubularClockView)

    private static func hourMinute(_ date: Date) -> (String, String) { LockClockFormat.hourMinute(date) }
    private static func timeString(_ date: Date) -> String { LockClockFormat.timeString(date) }
    private static var shortDate: DateFormatter { LockClockFormat.shortDate }
    private static var fullDate: DateFormatter { LockClockFormat.fullDate }
    private static var isoDate: DateFormatter { LockClockFormat.isoDate }
}

/// Shared clock formatting helper. Reads `uses24Hour` dynamically so toggling macOS's 12h/24h
/// setting takes effect immediately without restarting Sonic.
enum LockClockFormat {
    static func uses24Hour(locale: Locale = .autoupdatingCurrent) -> Bool {
        let pattern = DateFormatter.dateFormat(fromTemplate: "j:mm", options: 0, locale: locale) ?? "h:mm"
        return pattern.contains("H") || pattern.contains("k")
    }

    static func hourMinute(hour rawHour: Int, minute: Int, use24Hour: Bool) -> (String, String) {
        let displayHour = use24Hour ? rawHour : (rawHour % 12 == 0 ? 12 : rawHour % 12)
        return (use24Hour ? String(format: "%02d", displayHour) : "\(displayHour)", String(format: "%02d", minute))
    }

    static func timeString(hour rawHour: Int, minute: Int, use24Hour: Bool) -> String {
        let (h, m) = hourMinute(hour: rawHour, minute: minute, use24Hour: use24Hour)
        return "\(h):\(m)"
    }

    static func hourMinute(_ date: Date) -> (String, String) {
        let calendar = Calendar.current
        return hourMinute(hour: calendar.component(.hour, from: date),
                          minute: calendar.component(.minute, from: date),
                          use24Hour: uses24Hour())
    }

    static func timeString(_ date: Date) -> String {
        let (h, m) = hourMinute(date)
        return "\(h):\(m)"
    }

    static let shortDate: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f
    }()

    static let fullDate: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEEE, MMMM d"; return f
    }()

    static let isoDate: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy · MM · dd"; return f
    }()
}
