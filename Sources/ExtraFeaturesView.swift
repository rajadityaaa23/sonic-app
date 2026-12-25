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

/// Dedicated "Extra Features" route inside Sonic Studio's left navigation rail.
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
            quickActionsRow

            ForEach(ExtraFeatureGroup.allCases) { group in
                let items = filteredDescriptors.filter { $0.group == group }
                if !items.isEmpty {
                    groupCard(group: group, items: items)
                }
            }

            if filteredDescriptors.isEmpty {
                Text("No extra features match “\(viewModel.searchQuery)”.")
                    .font(.system(size: 13))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .padding(.vertical, 28)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(24)
    }

    private var summaryBanner: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("\(enabledCount) of \(ExtraFeatureDescriptor.all.count) enabled")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    if powerMonitor.shouldSaveBattery && settings.extraBatterySaver {
                        Text("Battery Saver Active")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(StudioPalette.amber)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(StudioPalette.amber.opacity(0.14), in: Capsule())
                    }
                    if let remaining = sleepTimer.remainingText {
                        Text("Sleep: \(remaining)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(StudioPalette.coral)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(StudioPalette.coral.opacity(0.14), in: Capsule())
                    }
                }
                Text("Every feature below has an instant ON/OFF toggle here and in the menu bar.")
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                TextField("Filter features…", text: $viewModel.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .padding(.horizontal, 10)
                    .frame(width: 170, height: 30)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))

                Button("Defaults") {
                    settings.resetExtraFeatures()
                    viewModel.flash("Reset extra features to defaults")
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(StudioPalette.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Button("All Off") {
                    settings.setAllExtraFeatures(false)
                    viewModel.flash("Turned off all extra features")
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(StudioPalette.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(16)
        .modifier(StudioCardModifier(shape: RoundedRectangle(cornerRadius: StudioLayout.cardCorner, style: .continuous)))
    }

    private var quickActionsRow: some View {
        HStack(spacing: 12) {
            if settings.extraSleepTimer {
                sleepTimerCard
            }
            if settings.extraQuickCopyExport {
                exportCard
            }
        }
    }

    private var sleepTimerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Sleep Timer", systemImage: "moon.zzz.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer()
                if sleepTimer.isActive {
                    Button("Cancel") {
                        sleepTimer.cancel()
                        viewModel.flash("Sleep timer cancelled")
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(StudioPalette.coral)
                }
            }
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
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(StudioCardModifier(shape: RoundedRectangle(cornerRadius: StudioLayout.cardCorner, style: .continuous)))
    }

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Quick Copy & Export", systemImage: "doc.on.doc.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer()
                if let status = viewModel.statusMessage {
                    Text(status)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(StudioPalette.liveGreen)
                }
            }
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
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(StudioCardModifier(shape: RoundedRectangle(cornerRadius: StudioLayout.cardCorner, style: .continuous)))
    }

    private func chipButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(StudioPalette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: Capsule())
                .overlay(Capsule().strokeBorder(StudioPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func groupCard(group: ExtraFeatureGroup, items: [ExtraFeatureDescriptor]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(group.rawValue.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(StudioPalette.textTertiary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, descriptor in
                    HStack(spacing: 12) {
                        Image(systemName: descriptor.symbol)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(settings.isExtraEnabled(descriptor.id) ? StudioPalette.amber : StudioPalette.textTertiary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(descriptor.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(StudioPalette.textPrimary)
                            Text(descriptor.detail)
                                .font(.system(size: 11.5))
                                .foregroundStyle(StudioPalette.textSecondary)
                        }

                        Spacer(minLength: 12)

                        Toggle("", isOn: Binding(
                            get: { settings.isExtraEnabled(descriptor.id) },
                            set: { settings.setExtraEnabled(descriptor.id, $0) }
                        ))
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .tint(StudioPalette.coral)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if index < items.count - 1 {
                        Rectangle()
                            .fill(StudioPalette.hairline)
                            .frame(height: 1)
                            .padding(.leading, 50)
                    }
                }
            }
            .modifier(StudioCardModifier(shape: RoundedRectangle(cornerRadius: StudioLayout.cardCorner, style: .continuous)))
        }
    }
}
