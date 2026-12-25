import SwiftUI

/// The updates section of Settings: automatic-install switch, current version, check status, and update action.
struct UpdateSettings: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingSwitch(
                title: "Install updates automatically",
                detail: "Downloads quietly and installs when Sonic restarts.",
                isOn: Binding(get: { updater.installsAutomatically }, set: { updater.installsAutomatically = $0 })
            )
            .disabled(!updater.isConfigured)

            PanelRule()

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Sonic \(AppUpdater.currentVersion)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.textPrimary)
                        if let pending = updater.pending {
                            StudioBadge(
                                text: pendingBadge(pending),
                                tint: StudioPalette.coral.opacity(0.18),
                                foreground: StudioPalette.amber,
                                border: StudioPalette.hairlineAccent
                            )
                        }
                    }
                    Text(status)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(1)

                Spacer(minLength: 8)

                if updater.pending != nil {
                    Button(buttonTitle) { updater.act() }
                        .buttonStyle(StudioPrimaryButtonStyle(compact: true))
                        .fixedSize()
                        .disabled(!updater.canAct)
                } else {
                    Button(buttonTitle) { updater.act() }
                        .buttonStyle(StudioGlassButtonStyle(compact: true))
                        .fixedSize()
                        .disabled(!updater.canAct)
                }
            }
        }
    }

    private func pendingBadge(_ pending: AppUpdater.Pending) -> String {
        switch pending {
        case .ready: return "Ready to install"
        case .available: return "Update available"
        }
    }

    /// Shorter than the menu's wording, so it fits beside the version.
    private var buttonTitle: String {
        switch updater.pending {
        case .ready: return "Restart"
        case .available: return "Update…"
        case nil: return "Check Now"
        }
    }

    private var status: String {
        switch updater.pending {
        case .ready(let version): return "Version \(version) is ready. It installs when Sonic restarts."
        case .available(let version): return "Version \(version) is available."
        case nil:
            guard updater.isConfigured else { return "Updates are not configured in this build." }
            guard let lastCheck = updater.lastCheck else { return "Looks for updates once a day." }
            return "Up to date. Checked \(lastCheck.formatted(.relative(presentation: .named)))."
        }
    }
}
