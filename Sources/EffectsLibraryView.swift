import SwiftUI

/// Dedicated Library route showing Favourites (menu bar pinned effects) and all installed effects.
struct EffectsLibraryView: View {
    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var stills: StyleStills

    var body: some View {
        let allMatching = model.libraryStyles
        let favourites = allMatching.filter(settings.favouriteStyles.contains)

        VStack(alignment: .leading, spacing: 22) {
            statsRow(favouritesCount: settings.favouriteStyles.count)

            // Favourites section
            VStack(alignment: .leading, spacing: 12) {
                StudioSectionHeader(
                    "Favourites",
                    subtitle: "Pinned effects appear directly in the Sonic menu bar menu",
                    count: favourites.count
                )
                if favourites.isEmpty {
                    emptyFavouritesCard
                } else {
                    renderStyles(favourites)
                }
            }

            // All installed section
            VStack(alignment: .leading, spacing: 12) {
                StudioSectionHeader(
                    "All Installed Effects",
                    subtitle: model.searchQuery.isEmpty ? "Every effect bundled with Sonic" : "Filtered by “\(model.searchQuery)”",
                    count: allMatching.count
                )
                renderStyles(allMatching)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statsRow(favouritesCount: Int) -> some View {
        HStack(spacing: 12) {
            statTile(title: "Installed Effects", value: "\(LyricStyle.allCases.count)", symbol: "square.grid.2x2")
            statTile(title: "Favourites Pinned", value: "\(favouritesCount)", symbol: "star.fill", accent: true)
            statTile(title: "Active Live", value: settings.style.rawValue, symbol: "waveform")
        }
    }

    private func statTile(title: String, value: String, symbol: String, accent: Bool = false) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent ? StudioPalette.amber : StudioPalette.textSecondary)
                .frame(width: 32, height: 32)
                .background(
                    accent ? StudioPalette.amber.opacity(0.14) : Color.white.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textTertiary)
                Text(value)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .studioCard()
    }

    @ViewBuilder
    private func renderStyles(_ styles: [LyricStyle]) -> some View {
        if model.layoutMode == .grid {
            let cols = [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 14)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 14) {
                ForEach(styles, id: \.self) { style in
                    StoreEffectCard(
                        style: style,
                        still: stills.images[style],
                        selected: model.inspectedStyle == style,
                        active: settings.style == style,
                        pinned: settings.favouriteStyles.contains(style),
                        stillOnly: model.tilesStillOnly,
                        hover: model.hover,
                        settings: settings,
                        live: model.live,
                        onInspect: { model.inspect(style) },
                        onApply: { model.apply(style) },
                        onPin: { settings.toggleFavourite(style) }
                    )
                }
            }
        } else {
            VStack(spacing: 6) {
                ForEach(styles, id: \.self) { style in
                    StoreEffectRow(
                        style: style,
                        still: stills.images[style],
                        selected: model.inspectedStyle == style,
                        active: settings.style == style,
                        pinned: settings.favouriteStyles.contains(style),
                        onInspect: { model.inspect(style) },
                        onApply: { model.apply(style) },
                        onPin: { settings.toggleFavourite(style) }
                    )
                }
            }
        }
    }

    private var emptyFavouritesCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "star")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(StudioPalette.amber)
                .frame(width: 40, height: 40)
                .background(StudioPalette.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text("No favourites pinned yet")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.textPrimary)
                Text("Star any effect in Discover or below to keep it one click away in your menu bar.")
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.textSecondary)
            }
            Spacer()
            Button("Browse Discover") { model.navigate(to: .discover) }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))
        }
        .padding(16)
        .studioCard()
    }
}
