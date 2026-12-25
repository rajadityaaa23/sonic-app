import SwiftUI

/// Global keyboard shortcuts settings: one row per action, recorded by clicking Set and pressing the keys.
/// The recording state lives in `GlobalShortcuts`.
struct ShortcutSettings: View {
    private static let hint = "None are set. Click Set, then press the keys with two of ⌃ ⌥ ⌘. Esc cancels; Delete removes one."

    @ObservedObject var shortcuts: GlobalShortcuts

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioGlassContainer(spacing: 8) {
                VStack(spacing: 8) {
                    ForEach(ShortcutAction.allCases, id: \.self) { action in
                        row(action)
                    }
                }
            }
            if let note = shortcuts.note {
                PanelNote(text: note)
            } else if shortcuts.combos.isEmpty {
                PanelNote(text: Self.hint)
            }
        }
        .onDisappear { shortcuts.stopRecording() }
    }

    private func row(_ action: ShortcutAction) -> some View {
        let combo = shortcuts.combos[action]
        let recording = shortcuts.recording == action
        let conflicted = shortcuts.unavailable.contains(action)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(action.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textPrimary)
                Text(conflicted ? "Another app uses these keys; pick others." : action.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(conflicted ? StudioPalette.coral : StudioPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(recording ? "Type keys…" : combo?.label ?? "Set") {
                    recording ? shortcuts.stopRecording() : shortcuts.startRecording(action)
                }
                .buttonStyle(
                    StudioGlassButtonStyle(
                        compact: true,
                        tint: recording ? StudioPalette.coral.opacity(0.32) : (combo != nil ? StudioPalette.amber.opacity(0.16) : StudioPalette.glassTintControl)
                    )
                )
                .fixedSize()
                .accessibilityLabel(
                    recording
                        ? "Recording a shortcut for \(action.title)"
                        : "\(action.title) shortcut: \(combo?.label ?? "none")"
                )

                if combo != nil, !recording {
                    Button { shortcuts.set(nil, for: action) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(StudioPalette.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove shortcut")
                    .accessibilityLabel("Remove the shortcut for \(action.title)")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .studioGlassSurface(
            in: shape,
            tone: .tinted(recording ? StudioPalette.coral.opacity(0.10) : StudioPalette.glassTintControl),
            fallbackFill: Color(red: 0.09, green: 0.10, blue: 0.145),
            stroke: recording ? StudioPalette.hairlineAccent : StudioPalette.hairline
        )
    }
}
