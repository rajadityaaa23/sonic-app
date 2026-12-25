import AppKit
import SwiftUI

/// Centralized visual tokens and macOS 27 Liquid Glass design primitives for Sonic Studio.
/// Dark obsidian glass inspired by the frosted-S logo and coral-amber soundwave.
enum StudioPalette {
    static let canvas = Color(red: 0.036, green: 0.040, blue: 0.062)       // #090A10
    static let canvasNS = NSColor(red: 0.036, green: 0.040, blue: 0.062, alpha: 1.0)
    static let rail = Color(red: 0.052, green: 0.057, blue: 0.088)         // #0D0E16
    static let inspector = Color(red: 0.056, green: 0.061, blue: 0.094)    // #0E0F18
    static let card = Color(red: 0.082, green: 0.089, blue: 0.132)         // #151722
    static let cardHover = Color(red: 0.106, green: 0.115, blue: 0.168)    // #1B1D2B
    static let elevated = Color(red: 0.125, green: 0.136, blue: 0.198)     // #202332

    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.17)
    static let hairlineAccent = Color(red: 1.0, green: 0.45, blue: 0.40).opacity(0.48)

    static let textPrimary = Color.white.opacity(0.96)
    static let textSecondary = Color.white.opacity(0.66)
    static let textTertiary = Color.white.opacity(0.44)

    static let coral = Color(red: 1.0, green: 0.373, blue: 0.369)          // #FF5F5E
    static let amber = Color(red: 1.0, green: 0.702, blue: 0.420)          // #FFB36B
    static let indigo = Color(red: 0.36, green: 0.43, blue: 0.88)          // #5C6EE0
    static let magenta = Color(red: 0.78, green: 0.32, blue: 0.84)         // #C752D6
    static let cyan = Color(red: 0.25, green: 0.72, blue: 0.94)            // #40B8F0
    static let liveGreen = Color(red: 0.22, green: 0.85, blue: 0.47)
    static let brandInk = Color(red: 0.07, green: 0.04, blue: 0.03)

    /// Subtle dark tints tailored for macOS 27 `Glass.regular.tint(...)` over luminous aurora backdrops.
    static let glassTintDark = Color(red: 0.06, green: 0.07, blue: 0.11).opacity(0.36)
    static let glassTintElevated = Color(red: 0.10, green: 0.11, blue: 0.18).opacity(0.46)
    static let glassTintControl = Color.white.opacity(0.06)
    static let glassTintAccent = coral.opacity(0.28)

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
        colors: [coral.opacity(0.20), amber.opacity(0.13)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let specularRim = LinearGradient(
        colors: [
            Color.white.opacity(0.28),
            Color.white.opacity(0.11),
            Color.white.opacity(0.04),
            Color.white.opacity(0.15),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let topSheen = LinearGradient(
        colors: [
            Color.white.opacity(0.09),
            Color.white.opacity(0.02),
            .clear,
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

enum StudioLayout {
    static let railWidth: CGFloat = 216
    static let inspectorWidth: CGFloat = 320
    static let headerHeight: CGFloat = 56
    static let cardCorner: CGFloat = 14
    static let largeCardCorner: CGFloat = 18
    static let pillCorner: CGFloat = 12
    static let glassSpacing: CGFloat = 10
}

enum StudioMotion {
    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let snappy = Animation.spring(response: 0.22, dampingFraction: 0.88)
    static let press = Animation.easeOut(duration: 0.12)
}

/// Luminous obsidian backdrop with layered indigo, magenta, coral-amber, and cyan aurora pools
/// calibrated so macOS 27 Liquid Glass surfaces refract rich depth without sacrificing text contrast.
struct StudioAmbientBackground: View {
    var body: some View {
        ZStack {
            StudioPalette.canvas
            RadialGradient(
                colors: [StudioPalette.indigo.opacity(0.32), StudioPalette.indigo.opacity(0.08), .clear],
                center: UnitPoint(x: 0.08, y: 0.05),
                startRadius: 24,
                endRadius: 680
            )
            RadialGradient(
                colors: [StudioPalette.magenta.opacity(0.20), StudioPalette.magenta.opacity(0.04), .clear],
                center: UnitPoint(x: 0.88, y: 0.14),
                startRadius: 24,
                endRadius: 580
            )
            RadialGradient(
                colors: [StudioPalette.coral.opacity(0.18), StudioPalette.amber.opacity(0.06), .clear],
                center: UnitPoint(x: 0.48, y: 0.96),
                startRadius: 36,
                endRadius: 660
            )
            RadialGradient(
                colors: [StudioPalette.cyan.opacity(0.13), .clear],
                center: UnitPoint(x: 0.80, y: 0.82),
                startRadius: 20,
                endRadius: 500
            )
            RadialGradient(
                colors: [.clear, Color.black.opacity(0.34)],
                center: .center,
                startRadius: 240,
                endRadius: 880
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - macOS 27 Liquid Glass Primitives (with Offscreen `flatGlass` Parity)

/// Semantic glass lens presets for Sonic Studio surfaces.
enum StudioGlassTone: Equatable, Sendable {
    case regular
    case clear
    case elevated
    case accent
    case tinted(Color)

    var glass: Glass {
        switch self {
        case .regular: return Glass.regular.tint(StudioPalette.glassTintDark)
        case .clear: return Glass.clear
        case .elevated: return Glass.regular.tint(StudioPalette.glassTintElevated)
        case .accent: return Glass.regular.tint(StudioPalette.glassTintAccent)
        case .tinted(let color): return Glass.regular.tint(color)
        }
    }

    var fallbackFill: Color {
        switch self {
        case .regular: return StudioPalette.card
        case .clear: return StudioPalette.rail.opacity(0.75)
        case .elevated: return StudioPalette.elevated
        case .accent: return Color(red: 0.19, green: 0.11, blue: 0.12)
        case .tinted(let color): return color
        }
    }
}

/// Reusable macOS 27 Liquid Glass surface modifier with automatic `@Environment(\.flatGlass)` fallback
/// so offscreen `ImageRenderer` / `cacheDisplay` captures stay crisp and legible.
struct StudioGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var tone: StudioGlassTone = .regular
    var interactive: Bool = false
    var fallbackFill: Color? = nil
    var stroke: Color? = nil
    var lineWidth: CGFloat = 1
    @Environment(\.flatGlass) private var flat

    func body(content: Content) -> some View {
        if flat {
            let resolvedFill = fallbackFill ?? tone.fallbackFill
            content
                .background {
                    ZStack {
                        shape.fill(resolvedFill.opacity(0.94))
                        shape.fill(StudioPalette.topSheen)
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        stroke.map { AnyShapeStyle($0) } ?? AnyShapeStyle(StudioPalette.specularRim),
                        lineWidth: lineWidth
                    )
                )
        } else {
            content
                .glassEffect(tone.glass.interactive(interactive), in: shape)
                .overlay {
                    if let stroke {
                        shape.strokeBorder(stroke, lineWidth: lineWidth)
                    }
                }
        }
    }
}

/// Applies macOS 27 Liquid Glass directly to selectable button labels when selected (avoiding
/// background glass layers that smear foreground content in active windows),
/// with offscreen `flatGlass` parity and unchanged pass-through when unselected.
struct StudioSelectableGlassModifier<S: InsettableShape>: ViewModifier {
    let selected: Bool
    let shape: S
    var tint: Color = StudioPalette.coral.opacity(0.28)
    var fallbackFill: Color? = StudioPalette.elevated
    var fallbackTint: LinearGradient? = StudioPalette.subtleBrandTint
    var stroke: Color = StudioPalette.hairlineAccent
    let glassID: String
    let namespace: Namespace.ID
    @Environment(\.flatGlass) private var flat

    @ViewBuilder
    func body(content: Content) -> some View {
        if !selected {
            content
        } else if flat {
            content
                .background {
                    ZStack {
                        if let fallbackFill {
                            shape.fill(fallbackFill)
                        }
                        if let fallbackTint {
                            shape.fill(fallbackTint)
                        }
                    }
                }
                .overlay(shape.strokeBorder(stroke, lineWidth: 1))
        } else {
            content
                .glassEffect(Glass.regular.tint(tint).interactive(), in: shape)
                .glassEffectID(glassID, in: namespace)
        }
    }
}

/// Groups sibling Liquid Glass surfaces in a native `GlassEffectContainer` when live,
/// and passes through cleanly during offscreen `flatGlass` rendering.
struct StudioGlassContainer<Content: View>: View {
    var spacing: CGFloat? = StudioLayout.glassSpacing
    @ViewBuilder let content: () -> Content
    @Environment(\.flatGlass) private var flat

    var body: some View {
        if flat {
            content()
        } else {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        }
    }
}

/// Reusable Liquid Glass card container with consistent padding and corner geometry.
struct StudioGlassCard<Content: View>: View {
    var cornerRadius: CGFloat = StudioLayout.cardCorner
    var tone: StudioGlassTone = .regular
    var interactive: Bool = false
    var stroke: Color? = nil
    var padding: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .studioGlassCard(cornerRadius: cornerRadius, tone: tone, interactive: interactive, stroke: stroke)
    }
}

/// Translucent Liquid Glass card modifier (`studioCard` compatibility + native macOS 27 refraction).
struct StudioCardModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var fill: Color = StudioPalette.card
    var stroke: Color = StudioPalette.hairline
    var lineWidth: CGFloat = 1
    var interactive: Bool = false
    @Environment(\.flatGlass) private var flat

    func body(content: Content) -> some View {
        if flat {
            content
                .background {
                    ZStack {
                        shape.fill(fill.opacity(0.95))
                        shape.fill(StudioPalette.topSheen)
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        stroke == StudioPalette.hairline ? AnyShapeStyle(StudioPalette.specularRim) : AnyShapeStyle(stroke),
                        lineWidth: lineWidth
                    )
                )
        } else {
            let tintColor = fill == StudioPalette.card
                ? StudioPalette.glassTintDark
                : fill.opacity(0.42)
            content
                .glassEffect(Glass.regular.tint(tintColor).interactive(interactive), in: shape)
                .overlay {
                    if stroke != StudioPalette.hairline {
                        shape.strokeBorder(stroke, lineWidth: lineWidth)
                    }
                }
        }
    }
}

extension View {
    func studioGlassSurface<S: InsettableShape>(
        in shape: S,
        tone: StudioGlassTone = .regular,
        interactive: Bool = false,
        fallbackFill: Color? = nil,
        stroke: Color? = nil,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(StudioGlassSurface(
            shape: shape,
            tone: tone,
            interactive: interactive,
            fallbackFill: fallbackFill,
            stroke: stroke,
            lineWidth: lineWidth
        ))
    }

    func studioGlassCard(
        cornerRadius: CGFloat = StudioLayout.cardCorner,
        tone: StudioGlassTone = .regular,
        interactive: Bool = false,
        stroke: Color? = nil,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(StudioGlassSurface(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tone: tone,
            interactive: interactive,
            stroke: stroke,
            lineWidth: lineWidth
        ))
    }

    func studioCard(
        cornerRadius: CGFloat = StudioLayout.cardCorner,
        fill: Color = StudioPalette.card,
        stroke: Color = StudioPalette.hairline,
        lineWidth: CGFloat = 1
    ) -> some View {
        modifier(StudioCardModifier(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            fill: fill,
            stroke: stroke,
            lineWidth: lineWidth
        ))
    }
}

// MARK: - Liquid Glass Button Styles

/// Native macOS 27 `.glass` button style with `@Environment(\.flatGlass)` offscreen parity.
struct StudioGlassButtonStyle: PrimitiveButtonStyle {
    var compact = false
    var tint: Color? = StudioPalette.glassTintControl
    var clear = false
    var cornerRadius: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        Face(
            configuration: configuration,
            compact: compact,
            tint: tint,
            clear: clear,
            cornerRadius: cornerRadius
        )
    }

    private struct Face: View {
        let configuration: Configuration
        let compact: Bool
        let tint: Color?
        let clear: Bool
        let cornerRadius: CGFloat?
        @Environment(\.flatGlass) private var flat
        @Environment(\.isEnabled) private var enabled

        private var resolvedRadius: CGFloat { cornerRadius ?? (compact ? 8 : 10) }

        var body: some View {
            if flat {
                let shape = RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                Button(action: configuration.trigger) {
                    configuration.label
                        .font(.system(size: compact ? 12 : 13, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary.opacity(enabled ? 1 : 0.38))
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 11 : 14)
                        .frame(height: compact ? 28 : 34)
                        .background {
                            ZStack {
                                shape.fill(StudioPalette.elevated.opacity(enabled ? 0.90 : 0.45))
                                if let tint {
                                    shape.fill(tint.opacity(enabled ? 0.35 : 0.12))
                                }
                            }
                        }
                        .overlay(
                            shape.strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(enabled ? 0.28 : 0.10),
                                        Color.white.opacity(enabled ? 0.08 : 0.04),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                        )
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
            } else {
                let base = clear ? Glass.clear : Glass.regular
                Button(action: configuration.trigger) {
                    configuration.label
                        .font(.system(size: compact ? 12 : 13, weight: .medium))
                        .foregroundStyle(StudioPalette.textPrimary.opacity(enabled ? 1 : 0.42))
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 7 : 10)
                        .frame(minHeight: compact ? 22 : 28)
                }
                .buttonStyle(.glass(base.tint(tint).interactive()))
                .buttonBorderShape(.roundedRectangle(radius: resolvedRadius))
            }
        }
    }
}

/// Native macOS 27 `.glassProminent` button style tinted with Sonic's coral-amber accent and offscreen parity.
struct StudioGlassProminentButtonStyle: PrimitiveButtonStyle {
    var compact = false
    var tint: Color = StudioPalette.coral
    var cornerRadius: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, compact: compact, tint: tint, cornerRadius: cornerRadius)
    }

    private struct Face: View {
        let configuration: Configuration
        let compact: Bool
        let tint: Color
        let cornerRadius: CGFloat?
        @Environment(\.flatGlass) private var flat
        @Environment(\.isEnabled) private var enabled

        private var resolvedRadius: CGFloat { cornerRadius ?? (compact ? 8 : 10) }

        var body: some View {
            if flat {
                let shape = RoundedRectangle(cornerRadius: resolvedRadius, style: .continuous)
                Button(action: configuration.trigger) {
                    configuration.label
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.brandInk)
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 12 : 16)
                        .frame(height: compact ? 28 : 34)
                        .background(
                            StudioPalette.brandHorizontal.opacity(enabled ? 1.0 : 0.35),
                            in: shape
                        )
                        .overlay(
                            shape.strokeBorder(Color.white.opacity(enabled ? 0.24 : 0.08), lineWidth: 1)
                        )
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
            } else {
                Button(action: configuration.trigger) {
                    configuration.label
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 8 : 12)
                        .frame(minHeight: compact ? 22 : 28)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.roundedRectangle(radius: resolvedRadius))
                .tint(tint)
            }
        }
    }
}

/// Coral-to-amber primary action button matching the Sonic logo.
struct StudioPrimaryButtonStyle: PrimitiveButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        StudioGlassProminentButtonStyle(compact: compact, tint: StudioPalette.coral)
            .makeBody(configuration: configuration)
    }
}

/// Translucent Liquid Glass secondary button for Studio toolbars and cards.
struct StudioSecondaryButtonStyle: PrimitiveButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        StudioGlassButtonStyle(compact: compact, tint: StudioPalette.glassTintControl)
            .makeBody(configuration: configuration)
    }
}

// MARK: - Shared Studio Controls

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
            .foregroundStyle(selected ? (accent ? StudioPalette.brandInk : .white) : StudioPalette.textSecondary)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .modifier(StudioChipSurfaceModifier(selected: selected, accent: accent))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(StudioMotion.snappy, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct StudioChipSurfaceModifier: ViewModifier {
    let selected: Bool
    let accent: Bool
    @Environment(\.flatGlass) private var flat

    @ViewBuilder
    func body(content: Content) -> some View {
        if flat {
            content
                .background {
                    if selected {
                        if accent {
                            Capsule().fill(StudioPalette.brandHorizontal)
                        } else {
                            Capsule().fill(StudioPalette.elevated)
                                .overlay(Capsule().fill(StudioPalette.subtleBrandTint))
                        }
                    } else {
                        Capsule().fill(Color.white.opacity(0.06))
                    }
                }
                .overlay {
                    Capsule().strokeBorder(
                        selected ? (accent ? Color.clear : StudioPalette.hairlineAccent) : StudioPalette.hairline,
                        lineWidth: 1
                    )
                }
        } else {
            let tint: Color = selected
                ? (accent ? StudioPalette.coral : StudioPalette.amber.opacity(0.28))
                : StudioPalette.glassTintControl
            content
                .glassEffect(Glass.regular.tint(tint).interactive(), in: Capsule())
                .overlay {
                    if selected && !accent {
                        Capsule().strokeBorder(StudioPalette.hairlineAccent, lineWidth: 1)
                    }
                }
        }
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

/// Section header with crisp title, optional count pill, and optional trailing action.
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
        .shadow(color: StudioPalette.coral.opacity(0.20), radius: size * 0.16, y: 2)
        .accessibilityHidden(true)
    }
}

/// Compact star/favourite button rendered in native macOS 27 Liquid Glass with offscreen parity.
struct StudioStarButton: View {
    let pinned: Bool
    var size: CGFloat = 28
    let action: () -> Void

    var body: some View {
        let label = pinned ? "Remove from Favourites" : "Add to Favourites"
        Button(action: action) {
            Image(systemName: pinned ? "star.fill" : "star")
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(pinned ? StudioPalette.amber : Color.white.opacity(0.88))
                .frame(width: size, height: size)
                .modifier(StudioStarSurfaceModifier(pinned: pinned))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(StudioMotion.snappy, value: pinned)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(pinned ? .isSelected : [])
    }
}

private struct StudioStarSurfaceModifier: ViewModifier {
    let pinned: Bool
    @Environment(\.flatGlass) private var flat

    @ViewBuilder
    func body(content: Content) -> some View {
        if flat {
            content
                .background {
                    Circle()
                        .fill(pinned ? StudioPalette.amber.opacity(0.22) : Color.black.opacity(0.55))
                        .overlay(
                            Circle().strokeBorder(
                                pinned ? StudioPalette.amber.opacity(0.55) : Color.white.opacity(0.22),
                                lineWidth: 1
                            )
                        )
                }
        } else {
            content
                .glassEffect(
                    Glass.regular
                        .tint(pinned ? StudioPalette.amber.opacity(0.40) : Color.black.opacity(0.32))
                        .interactive(),
                    in: Circle()
                )
                .overlay {
                    if pinned {
                        Circle().strokeBorder(StudioPalette.amber.opacity(0.45), lineWidth: 1)
                    }
                }
        }
    }
}

/// Liquid Glass rounded search field with native AppKit focus support for ⌘F.
struct StudioSearchField: View {
    @Binding var text: String
    let focusTick: Int
    var placeholder = "Search effects…"

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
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
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .studioGlassSurface(
            in: shape,
            tone: .tinted(StudioPalette.glassTintControl),
            interactive: true,
            fallbackFill: Color(red: 0.08, green: 0.09, blue: 0.13),
            stroke: nil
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
