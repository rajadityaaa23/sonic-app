import AppKit
import SwiftUI

/// Centralized visual tokens and reusable chrome for Sonic Studio.
/// Dark obsidian glass inspired by the frosted-S logo and coral-amber soundwave.
enum StudioPalette {
    static let canvas = Color(red: 0.043, green: 0.047, blue: 0.071)       // #0B0C12
    static let canvasNS = NSColor(red: 0.043, green: 0.047, blue: 0.071, alpha: 1.0)
    static let rail = Color(red: 0.055, green: 0.060, blue: 0.092)         // #0E0F17
    static let inspector = Color(red: 0.058, green: 0.063, blue: 0.098)    // #0F1019
    static let card = Color(red: 0.082, green: 0.089, blue: 0.132)         // #151722
    static let cardHover = Color(red: 0.106, green: 0.115, blue: 0.168)    // #1B1D2B
    static let elevated = Color(red: 0.125, green: 0.136, blue: 0.198)     // #202332

    static let hairline = Color.white.opacity(0.08)
    static let hairlineStrong = Color.white.opacity(0.15)
    static let hairlineAccent = Color(red: 1.0, green: 0.45, blue: 0.40).opacity(0.45)

    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.42)

    static let coral = Color(red: 1.0, green: 0.373, blue: 0.369)          // #FF5F5E
    static let amber = Color(red: 1.0, green: 0.702, blue: 0.420)          // #FFB36B
    static let indigo = Color(red: 0.37, green: 0.42, blue: 0.85)          // #5E6BD9
    static let magenta = Color(red: 0.78, green: 0.32, blue: 0.84)         // #C752D6
    static let liveGreen = Color(red: 0.22, green: 0.85, blue: 0.47)

    static let brandGradient = LinearGradient(
        colors: [coral, amber],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandHorizontal = LinearGradient(
        colors: [coral, amber],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let subtleBrandTint = LinearGradient(
        colors: [coral.opacity(0.18), amber.opacity(0.12)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

enum StudioLayout {
    static let railWidth: CGFloat = 216
    static let inspectorWidth: CGFloat = 320
    static let headerHeight: CGFloat = 56
    static let cardCorner: CGFloat = 14
    static let largeCardCorner: CGFloat = 18
}

/// Subtle obsidian backdrop with soft indigo, magenta, and coral ambient glows.
struct StudioAmbientBackground: View {
    var body: some View {
        ZStack {
            StudioPalette.canvas
            RadialGradient(
                colors: [StudioPalette.indigo.opacity(0.16), .clear],
                center: UnitPoint(x: 0.12, y: 0.05),
                startRadius: 20,
                endRadius: 520
            )
            RadialGradient(
                colors: [StudioPalette.magenta.opacity(0.10), .clear],
                center: UnitPoint(x: 0.88, y: 0.18),
                startRadius: 20,
                endRadius: 460
            )
            RadialGradient(
                colors: [StudioPalette.coral.opacity(0.08), .clear],
                center: UnitPoint(x: 0.52, y: 0.96),
                startRadius: 40,
                endRadius: 540
            )
        }
        .ignoresSafeArea()
    }
}

/// Translucent obsidian card surface with a hairline edge; stays crisp under offscreen `flatGlass`.
struct StudioCardModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var fill: Color = StudioPalette.card
    var stroke: Color = StudioPalette.hairline
    var lineWidth: CGFloat = 1
    @Environment(\.flatGlass) private var flat

    func body(content: Content) -> some View {
        if flat {
            content
                .background(fill.opacity(0.96), in: shape)
                .overlay(shape.strokeBorder(stroke, lineWidth: lineWidth))
        } else {
            content
                .background(fill.opacity(0.84), in: shape)
                .background(.ultraThinMaterial.opacity(0.28), in: shape)
                .overlay(shape.strokeBorder(stroke, lineWidth: lineWidth))
        }
    }
}

extension View {
    func studioCard(cornerRadius: CGFloat = StudioLayout.cardCorner,
                    fill: Color = StudioPalette.card,
                    stroke: Color = StudioPalette.hairline,
                    lineWidth: CGFloat = 1) -> some View {
        modifier(StudioCardModifier(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            fill: fill, stroke: stroke, lineWidth: lineWidth
        ))
    }
}

/// Coral-to-amber primary action button matching the Sonic logo.
struct StudioPrimaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, compact: compact)
    }

    private struct Face: View {
        let configuration: Configuration
        let compact: Bool
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.08, green: 0.05, blue: 0.04))
                .lineLimit(1)
                .padding(.horizontal, compact ? 12 : 16)
                .frame(height: compact ? 28 : 34)
                .background(StudioPalette.brandHorizontal.opacity(enabled ? (configuration.isPressed ? 0.84 : 1.0) : 0.35),
                            in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
                .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
        }
    }
}

/// Dark hairline secondary button for Studio toolbars and cards.
struct StudioSecondaryButtonStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, compact: compact)
    }

    private struct Face: View {
        let configuration: Configuration
        let compact: Bool
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 12 : 13, weight: .medium))
                .foregroundStyle(StudioPalette.textPrimary.opacity(enabled ? 1 : 0.38))
                .lineLimit(1)
                .padding(.horizontal, compact ? 11 : 14)
                .frame(height: compact ? 28 : 34)
                .background(
                    Color.white.opacity(configuration.isPressed ? 0.14 : enabled ? 0.07 : 0.03),
                    in: RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                        .strokeBorder(StudioPalette.hairlineStrong.opacity(enabled ? 0.8 : 0.4), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
        }
    }
}

/// Filter chip for categories and capabilities in the Effects Store.
struct StudioChip: View {
    let title: String
    var symbol: String?
    let selected: Bool
    var accent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? (accent ? Color(red: 0.08, green: 0.05, blue: 0.04) : .white) : StudioPalette.textSecondary)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background {
                if selected {
                    if accent {
                        Capsule().fill(StudioPalette.brandHorizontal)
                    } else {
                        Capsule().fill(StudioPalette.subtleBrandTint)
                    }
                } else {
                    Capsule().fill(Color.white.opacity(0.05))
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    selected ? (accent ? Color.clear : StudioPalette.hairlineAccent) : StudioPalette.hairline,
                    lineWidth: 1
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Compact pill badge used for capability tags and status markers.
struct StudioBadge: View {
    let text: String
    var tint: Color = Color.white.opacity(0.08)
    var foreground: Color = StudioPalette.textSecondary
    var border: Color = StudioPalette.hairline

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint, in: Capsule())
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
    }
}

/// Section header with uppercase label, optional count pill, and optional trailing action.
struct StudioSectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var count: Int?
    @ViewBuilder let trailing: () -> Trailing

    init(_ title: String, subtitle: String? = nil, count: Int? = nil,
         @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.count = count
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    if let count {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(StudioPalette.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    }
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textTertiary)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
    }
}

/// The Sonic frosted-S brand mark used in the rail, onboarding, and About card.
struct StudioBrandMark: View {
    let size: CGFloat

    private static let cachedImage: NSImage? = {
        if let appIcon = NSApp.applicationIconImage, appIcon.isValid {
            return appIcon
        }
        return nil
    }()

    var body: some View {
        Group {
            if let image = Self.cachedImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(StudioPalette.brandGradient)
                    Text("S")
                        .font(.system(size: size * 0.56, weight: .bold, design: .rounded))
                        .foregroundStyle(.black.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .shadow(color: StudioPalette.coral.opacity(0.18), radius: size * 0.16, y: 2)
        .accessibilityHidden(true)
    }
}

/// Compact star/favourite button matching the obsidian studio chrome.
struct StudioStarButton: View {
    let pinned: Bool
    var size: CGFloat = 28
    let action: () -> Void

    var body: some View {
        let label = pinned ? "Remove from Favourites" : "Add to Favourites"
        Button(action: action) {
            Image(systemName: pinned ? "star.fill" : "star")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(pinned ? StudioPalette.amber : Color.white.opacity(0.85))
                .frame(width: size, height: size)
                .background(
                    pinned ? StudioPalette.amber.opacity(0.18) : Color.black.opacity(0.45),
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(
                        pinned ? StudioPalette.amber.opacity(0.55) : Color.white.opacity(0.18),
                        lineWidth: 1
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(pinned ? .isSelected : [])
    }
}

/// Obsidian rounded search field with native AppKit focus support for ⌘F (no `@FocusState` macro needed).
struct StudioSearchField: View {
    @Binding var text: String
    let focusTick: Int
    var placeholder = "Search effects…"

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(StudioPalette.textTertiary)
            StudioNativeTextField(text: $text, placeholder: placeholder, focusTick: focusTick)
                .frame(maxWidth: .infinity)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else {
                Text("⌘F")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(StudioPalette.textTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(StudioPalette.hairline, lineWidth: 1)
        )
    }
}

/// Minimal `NSTextField` wrapper so `⌘F` focuses cleanly without SwiftUI `@FocusState`.
private struct StudioNativeTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusTick: Int

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.38),
                         .font: NSFont.systemFont(ofSize: 12.5)]
        )
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        if nsView.stringValue != text { nsView.stringValue = text }
        if context.coordinator.lastFocusTick != focusTick {
            context.coordinator.lastFocusTick = focusTick
            DispatchQueue.main.async {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        var lastFocusTick = 0

        init(text: Binding<String>) { self.text = text }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }
    }
}
