import SwiftUI

// Shared Liquid Glass surfaces, button styles, and compact controls with offscreen `flatGlass` parity.

private struct FlatGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Draw glass surfaces as opaque translucent dark fills. Used by offscreen render diagnostics
    /// (`--render-gallery`, `--render-scene`) because `ImageRenderer` and `cacheDisplay` cannot
    /// capture live system Liquid Glass or backdrop materials.
    var flatGlass: Bool {
        get { self[FlatGlassKey.self] }
        set { self[FlatGlassKey.self] = newValue }
    }
}

/// Native macOS 27 Liquid Glass surface with automatic `@Environment(\.flatGlass)` offscreen parity.
struct GlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color?
    var interactive = false
    var clear = false
    @Environment(\.flatGlass) private var flat

    func body(content: Content) -> some View {
        if flat {
            content
                .background {
                    ZStack {
                        shape.fill(Color(red: 0.082, green: 0.089, blue: 0.132).opacity(0.92))
                        if let tint {
                            shape.fill(tint.opacity(0.32))
                        }
                        shape.fill(StudioPalette.topSheen)
                    }
                }
                .overlay(shape.strokeBorder(StudioPalette.specularRim, lineWidth: 1))
        } else {
            let base = clear ? Glass.clear : Glass.regular
            content.glassEffect(base.tint(tint).interactive(interactive), in: shape)
        }
    }
}

/// The shape and type of large capsule buttons.
struct PillLabel: ViewModifier {
    static let height: CGFloat = 44

    func body(content: Content) -> some View {
        content
            .font(.system(size: 15, weight: .semibold))
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 20)
            .frame(height: Self.height)
    }
}

/// White content that dims while pressed; for bare chevrons.
struct FadeButtonStyle: ButtonStyle {
    let rest: Double

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .opacity(configuration.isPressed ? rest * 0.55 : rest)
            .animation(StudioMotion.press, value: configuration.isPressed)
    }
}

/// Capsule Liquid Glass secondary button style with offscreen `flatGlass` parity.
struct GlassPillStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.flatGlass) private var flat
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            if flat {
                Button(action: configuration.trigger) {
                    configuration.label
                        .modifier(PillLabel())
                        .foregroundStyle(.white.opacity(enabled ? 0.95 : 0.4))
                        .modifier(GlassSurface(shape: Capsule()))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button(action: configuration.trigger) {
                    configuration.label
                        .modifier(PillLabel())
                        .foregroundStyle(.white.opacity(enabled ? 0.96 : 0.42))
                }
                .buttonStyle(.glass(Glass.regular.tint(StudioPalette.glassTintControl).interactive()))
                .buttonBorderShape(.capsule)
            }
        }
    }
}

/// Capsule Liquid Glass prominent button style with offscreen `flatGlass` parity.
struct PrimaryPillStyle: PrimitiveButtonStyle {
    var tint: Color = StudioPalette.coral

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, tint: tint)
    }

    private struct Face: View {
        let configuration: Configuration
        let tint: Color
        @Environment(\.flatGlass) private var flat
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            if flat {
                Button(action: configuration.trigger) {
                    configuration.label
                        .modifier(PillLabel())
                        .foregroundStyle(StudioPalette.brandInk)
                        .background(StudioPalette.brandHorizontal.opacity(enabled ? 1.0 : 0.38), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button(action: configuration.trigger) {
                    configuration.label
                        .modifier(PillLabel())
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(tint)
            }
        }
    }
}

/// Compact Liquid Glass capsule button used inside panels (Reset and player recovery actions).
struct QuietButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.flatGlass) private var flat
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            if flat {
                Button(action: configuration.trigger) {
                    configuration.label
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(enabled ? 0.92 : 0.36))
                        .lineLimit(1)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .background(Color.white.opacity(enabled ? 0.12 : 0.05), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(enabled ? 0.16 : 0.06), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button(action: configuration.trigger) {
                    configuration.label
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(enabled ? 0.92 : 0.38))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 22)
                }
                .buttonStyle(.glass(Glass.regular.tint(StudioPalette.glassTintControl).interactive()))
                .buttonBorderShape(.capsule)
            }
        }
    }
}

/// A bare icon that shrinks slightly when pressed and fades when disabled.
struct DimWhenDisabledStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
                .scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(StudioMotion.press, value: configuration.isPressed)
        }
    }
}

/// Tells its content whether the pointer is over it, through the shared hover model.
struct Hoverable<Content: View>: View {
    let id: String
    @ObservedObject var hover: GalleryHover
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(hover.control == id).onHover { hover.setControl(id, hovered: $0) }
    }
}

/// One selectable line in a panel.
struct PanelRow<Content: View>: View {
    let id: String
    var selected = false
    let hover: GalleryHover
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Hoverable(id: "row.\(id)", hover: hover) { hovered in
            Button(action: action) {
                HStack(spacing: 8) { content() }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Color.white.opacity(selected ? 0.16 : hovered ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(selected ? StudioPalette.hairlineStrong : .clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// A titled switch with a line of explanation under the title.
struct SettingSwitch: View {
    let title: String
    var detail: String?
    let isOn: Binding<Bool>

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .tint(StudioPalette.coral)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PanelRule: View {
    var body: some View {
        Rectangle()
            .fill(StudioPalette.hairline)
            .frame(height: 1)
    }
}

/// The small print at the foot of a panel.
struct PanelNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(StudioPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
            .padding(.horizontal, 4)
    }
}

/// Stars a style as a favourite, or unstars it.
struct FavouriteButton: View {
    static let tileSize: CGFloat = 28
    static let heroSize: CGFloat = 44
    private static let glyphScale = 0.42

    let pinned: Bool
    let size: CGFloat
    var glass = false
    let action: () -> Void

    var body: some View {
        let title = pinned ? "Remove from Favourites" : "Add to Favourites (they show in the menu bar menu)"
        Button(action: action) {
            Image(systemName: pinned ? "star.fill" : "star")
                .font(.system(size: size * Self.glyphScale, weight: .semibold))
                .foregroundStyle(pinned ? StudioPalette.brandInk : .white)
                .frame(width: size, height: size)
                .modifier(FavouriteButtonSurfaceModifier(pinned: pinned, glass: glass))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(StudioMotion.snappy, value: pinned)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(pinned ? .isSelected : [])
    }
}

private struct FavouriteButtonSurfaceModifier: ViewModifier {
    let pinned: Bool
    let glass: Bool
    @Environment(\.flatGlass) private var flat

    @ViewBuilder
    func body(content: Content) -> some View {
        if pinned {
            if flat {
                content.background(Circle().fill(.white))
            } else {
                content.glassEffect(Glass.regular.tint(StudioPalette.amber).interactive(), in: Circle())
            }
        } else if glass {
            content.modifier(GlassSurface(shape: Circle(), interactive: true))
        } else {
            content.background {
                Circle()
                    .fill(.black.opacity(0.55))
                    .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
            }
        }
    }
}
