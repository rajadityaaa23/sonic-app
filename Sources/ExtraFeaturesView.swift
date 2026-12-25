import Combine
import SwiftUI

final class ExtraFeaturesViewModel: ObservableObject {
    @Published var searchQuery = ""
    @Published var statusMessage: String?

    private var clearWork: DispatchWorkItem?

    func flash(_ message: String) {
        clearWork?.cancel()
        statusMessage = message
        let work = DispatchWorkItem { [weak self] in self?.statusMessage = nil }
        clearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
}

/// Dedicated "Features" route inside Sonic Studio's left navigation rail.
struct ExtraFeaturesView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: LyricEngine
    @ObservedObject var monitor: NowPlayingMonitor
    @ObservedObject var sleepTimer: SleepTimer
    @ObservedObject var powerMonitor: PowerAndScreenMonitor
    @ObservedObject var viewModel: ExtraFeaturesViewModel

    private var filteredDescriptors: [ExtraFeatureDescriptor] {
        let q = viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return ExtraFeatureDescriptor.all }
        return ExtraFeatureDescriptor.all.filter {
            $0.title.lowercased().contains(q) || $0.detail.lowercased().contains(q) || $0.group.rawValue.lowercased().contains(q)
        }
    }

    private var enabledCount: Int {
        ExtraFeatureDescriptor.all.filter { settings.isExtraEnabled($0.id) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            summaryBanner
            if settings.extraSleepTimer || settings.extraQuickCopyExport {
                quickActionsRow
            }

            ForEach(ExtraFeatureGroup.allCases) { group in
                let items = filteredDescriptors.filter { $0.group == group }
                if !items.isEmpty {
                    groupCard(group: group, items: items)
                }
            }

            if filteredDescriptors.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(StudioPalette.textTertiary)
                    Text("No features match “\(viewModel.searchQuery)”.")
                        .font(.system(size: 13))
                        .foregroundStyle(StudioPalette.textSecondary)
                }
                .padding(.vertical, 32)
                .frame(maxWidth: .infinity)
                .studioGlassCard()
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
    }

    private var summaryBanner: some View {
        let searchShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("\(enabledCount) of \(ExtraFeatureDescriptor.all.count) enabled")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    if powerMonitor.shouldSaveBattery && settings.extraBatterySaver {
                        StudioBadge(
                            text: "Battery Saver Active",
                            tint: StudioPalette.amber.opacity(0.16),
                            foreground: StudioPalette.amber,
                            border: StudioPalette.amber.opacity(0.35)
                        )
                    }
                    if let remaining = sleepTimer.remainingText {
                        StudioBadge(
                            text: "Sleep: \(remaining)",
                            tint: StudioPalette.coral.opacity(0.16),
                            foreground: StudioPalette.coral,
                            border: StudioPalette.hairlineAccent
                        )
                    }
                }
                Text("Customize overlays, lyric helpers, and power-smart playback behavior.")
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
            }

            Spacer(minLength: 12)

            StudioGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioPalette.textTertiary)
                        TextField("Filter features…", text: $viewModel.searchQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(StudioPalette.textPrimary)
                        if !viewModel.searchQuery.isEmpty {
                            Button { viewModel.searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(StudioPalette.textTertiary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear filter")
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(width: 180, height: 30)
                    .studioGlassSurface(
                        in: searchShape,
                        tone: .tinted(StudioPalette.glassTintControl),
                        interactive: true,
                        fallbackFill: Color(red: 0.08, green: 0.09, blue: 0.13)
                    )

                    Button("Defaults") {
                        settings.resetExtraFeatures()
                        viewModel.flash("Reset extra features to defaults")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))

                    Button("All Off") {
                        settings.setAllExtraFeatures(false)
                        viewModel.flash("Turned off all extra features")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true))
                }
            }
        }
        .padding(18)
        .studioGlassCard(cornerRadius: StudioLayout.largeCardCorner, tone: .elevated)
    }

    private var quickActionsRow: some View {
        StudioGlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                if settings.extraSleepTimer {
                    sleepTimerCard
                }
                if settings.extraQuickCopyExport {
                    exportCard
                }
            }
        }
    }

    private var sleepTimerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Sleep Timer", systemImage: "moon.zzz.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer()
                if sleepTimer.isActive {
                    Button("Cancel") {
                        sleepTimer.cancel()
                        viewModel.flash("Sleep timer cancelled")
                    }
                    .buttonStyle(StudioGlassButtonStyle(compact: true, tint: StudioPalette.coral.opacity(0.24)))
                }
            }
            StudioGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach([15, 30, 45, 60], id: \.self) { mins in
                        chipButton("\(mins)m") {
                            sleepTimer.start(.minutes(mins), currentTrack: monitor.track)
                            viewModel.flash("Pausing in \(mins) min")
                        }
                    }
                    chipButton("End of Track") {
                        sleepTimer.start(.endOfTrack, currentTrack: monitor.track)
                        viewModel.flash("Pausing at end of track")
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studioGlassCard()
    }

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Quick Copy & Export", systemImage: "doc.on.doc.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer()
                if let status = viewModel.statusMessage {
                    Text(status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(StudioPalette.liveGreen)
                        .transition(.opacity)
                }
            }
            StudioGlassContainer(spacing: 6) {
                HStack(spacing: 6) {
                    chipButton("Copy Line") {
                        let pos = engine.position(at: Date())
                        guard let lyrics = engine.lyrics, let line = lyrics.activeLine(at: pos) else {
                            return viewModel.flash("No active lyric line")
                        }
                        let text = line.words.map(\.text).joined(separator: " ")
                        if LyricExporter.copyToClipboard(text) { viewModel.flash("Copied current line") }
                    }
                    chipButton("Copy All") {
                        guard let lyrics = engine.lyrics else { return viewModel.flash("No lyrics loaded") }
                        if LyricExporter.copyToClipboard(LyricExporter.plainText(lyrics: lyrics)) {
                            viewModel.flash("Copied full lyrics")
                        }
                    }
                    chipButton("Export .lrc") {
                        guard let lyrics = engine.lyrics else { return viewModel.flash("No lyrics loaded") }
                        LyricExporter.exportLRCWithPanel(lyrics: lyrics, track: monitor.track)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studioGlassCard()
    }

    private func chipButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(StudioGlassButtonStyle(compact: true, cornerRadius: 14))
    }

    private func groupCard(group: ExtraFeatureGroup, items: [ExtraFeatureDescriptor]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(group.rawValue.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(StudioPalette.textTertiary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, descriptor in
                    let enabled = settings.isExtraEnabled(descriptor.id)
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(enabled ? StudioPalette.amber.opacity(0.14) : Color.white.opacity(0.05))
                                .frame(width: 30, height: 30)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(enabled ? StudioPalette.amber.opacity(0.32) : StudioPalette.hairline, lineWidth: 1)
                                )
                            Image(systemName: descriptor.symbol)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(enabled ? StudioPalette.amber : StudioPalette.textTertiary)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(descriptor.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(StudioPalette.textPrimary)
                            Text(descriptor.detail)
                                .font(.system(size: 12))
                                .foregroundStyle(StudioPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 12)

                        Toggle("", isOn: Binding(
                            get: { settings.isExtraEnabled(descriptor.id) },
                            set: { settings.setExtraEnabled(descriptor.id, $0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                        .tint(StudioPalette.coral)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if index < items.count - 1 {
                        PanelRule()
                            .padding(.leading, 58)
                    }
                }
            }
            .studioGlassCard()
        }
    }
}
