import SwiftUI

/// The Discover Effects Store: filter chips, editorial spotlight, curated collections, and full Grid/List catalog.
struct EffectsStoreView: View {
    private struct CuratedCollection: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let styles: [LyricStyle]
    }

    private static let collections: [CuratedCollection] = [
        CuratedCollection(
            id: "atmospheric",
            title: "Atmospheric & Moody",
            subtitle: "Fluid ink, liquid transitions & starfields",
            styles: [.ink, .liquid, .constellation, .web]
        ),
        CuratedCollection(
            id: "editorial",
            title: "Editorial Typography",
            subtitle: "Split-flap boards, receipts & marker highlights",
            styles: [.departureBoard, .highlighter, .receipt, .ransomNote]
        ),
        CuratedCollection(
            id: "phone",
            title: "Interactive Phone Screens",
            subtitle: "Full-song timelines styled like living apps",
            styles: [.messages, .money, .notifications, .map, .calendar, .voiceMemo]
        ),
    ]

    @ObservedObject var model: GalleryModel
    @ObservedObject var settings: AppSettings
    @ObservedObject var stills: StyleStills
    var compact = false

    var body: some View {
        let filtered = model.filteredStyles
        let showEditorial = !model.hasActiveStoreFilters

        VStack(alignment: .leading, spacing: 22) {
            filterStrip

            if showEditorial {
                spotlightCard(for: model.inspectedStyle)
                ForEach(Self.collections) { collection in
                    collectionSection(collection)
                }
            }

            catalogSection(styles: filtered, isFiltered: !showEditorial)
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var filterStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                ForEach(StoreCategory.allCases) { category in
                    StudioChip(
                        title: category.rawValue,
                        selected: model.categoryFilter == category,
                        accent: model.categoryFilter == category && category != .all
                    ) {
                        model.categoryFilter = category
                    }
                }
                Spacer(minLength: 8)
                if model.hasActiveStoreFilters {
                    Button("Clear filters") { model.resetStoreFilters() }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(StudioPalette.amber)
                        .buttonStyle(.plain)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    ForEach(CapabilityFilter.allCases) { cap in
                        capabilityChip(cap)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        ForEach(Array(CapabilityFilter.allCases.prefix(3))) { cap in
                            capabilityChip(cap)
                        }
                    }
                    HStack(spacing: 5) {
                        ForEach(Array(CapabilityFilter.allCases.dropFirst(3))) { cap in
                            capabilityChip(cap)
                        }
                    }
                }
            }
        }
    }

    private func capabilityChip(_ cap: CapabilityFilter) -> some View {
        StudioChip(
            title: cap.shortLabel,
            symbol: cap == .all ? nil : cap.symbol,
            selected: model.capabilityFilter == cap
        ) {
            model.capabilityFilter = cap
        }
    }

    private func spotlightCard(for style: LyricStyle) -> some View {
        let isActive = settings.style == style
        let isPinned = settings.favouriteStyles.contains(style)
        let shape = RoundedRectangle(cornerRadius: StudioLayout.largeCardCorner, style: .continuous)

        return Group {
            if compact {
                VStack(alignment: .leading, spacing: 0) {
                    spotlightArtwork(for: style, stacked: true)
                        .frame(maxWidth: .infinity)
                        .frame(height: 120)
                        .clipped()

                    spotlightCopy(for: style, isActive: isActive, isPinned: isPinned)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 0) {
                    spotlightCopy(for: style, isActive: isActive, isPinned: isPinned)
                        .padding(22)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    spotlightArtwork(for: style, stacked: false)
                        .frame(width: 268, height: 204)
                        .clipped()
                }
                .frame(height: 204)
            }
        }
        .background(StudioPalette.card)
        .overlay(
            LinearGradient(
                colors: [StudioPalette.indigo.opacity(0.14), .clear, StudioPalette.coral.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(StudioPalette.hairlineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
    }

    private func spotlightCopy(for style: LyricStyle, isActive: Bool, isPinned: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                StudioBadge(
                    text: isActive ? "ACTIVE NOW" : "SPOTLIGHT",
                    tint: StudioPalette.coral.opacity(0.22),
                    foreground: StudioPalette.amber,
                    border: StudioPalette.hairlineAccent
                )
                Text(style.category)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .lineLimit(1)
            }

            Text(style.rawValue)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(StudioPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(style.summary)
                .font(.system(size: 13))
                .foregroundStyle(StudioPalette.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if !style.capabilityBadges.isEmpty {
                HStack(spacing: 5) {
                    ForEach(style.capabilityBadges.prefix(3), id: \.self) { badge in
                        StudioBadge(text: badge, tint: Color.white.opacity(0.08),
                                    foreground: StudioPalette.textSecondary, border: StudioPalette.hairlineStrong)
                    }
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                if isActive {
                    Label("Applied", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.liveGreen)
                        .lineLimit(1)
                        .padding(.horizontal, 13)
                        .frame(height: 32)
                        .background(StudioPalette.liveGreen.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(StudioPalette.liveGreen.opacity(0.35), lineWidth: 1))
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Button("Apply Effect") { model.apply(style) }
                        .buttonStyle(StudioPrimaryButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)
                }

                StudioStarButton(pinned: isPinned, size: 32) {
                    settings.toggleFavourite(style)
                }
            }
        }
    }

    private func spotlightArtwork(for style: LyricStyle, stacked: Bool) -> some View {
        ZStack {
            if let still = stills.images[style] {
                Image(decorative: still, scale: StyleStills.scale)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                style.placeholderColor
            }
            LinearGradient(
                stops: [
                    .init(color: StudioPalette.card.opacity(stacked ? 0.92 : 0.95), location: 0),
                    .init(color: StudioPalette.card.opacity(0.15), location: 0.38),
                    .init(color: .clear, location: 1)
                ],
                startPoint: stacked ? .bottom : .leading,
                endPoint: stacked ? .top : .trailing
            )
        }
    }

    private func collectionSection(_ collection: CuratedCollection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader(collection.title, subtitle: collection.subtitle, count: collection.styles.count)

            let cols = [GridItem(.adaptive(minimum: 142, maximum: 220), spacing: 10)]
            LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                ForEach(collection.styles, id: \.self) { style in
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
        }
    }

    private func catalogSection(styles: [LyricStyle], isFiltered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioSectionHeader(
                isFiltered ? "Matching Effects" : "All Effects",
                subtitle: isFiltered ? "Filtered results from the Sonic Effects Store" : "Every lyric effect installed in Sonic",
                count: styles.count
            )

            if styles.isEmpty {
                emptyFilterState
            } else if model.layoutMode == .grid {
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
    }

    private var emptyFilterState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(StudioPalette.textTertiary)
            Text("No effects match your filters")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(StudioPalette.textPrimary)
            Text("Try another keyword or clear your category and capability filters.")
                .font(.system(size: 12))
                .foregroundStyle(StudioPalette.textSecondary)
            Button("Clear filters") { model.resetStoreFilters() }
                .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .studioCard()
    }
}

/// Sleek store card with live hover preview, selection border, active indicator, and favourite star.
struct StoreEffectCard: View {
    let style: LyricStyle
    let still: CGImage?
    let selected: Bool
    let active: Bool
    let pinned: Bool
    let stillOnly: Bool
    @ObservedObject var hover: GalleryHover
    let settings: AppSettings
    let live: LivePreviewSource
    let onInspect: () -> Void
    let onApply: () -> Void
    let onPin: () -> Void

    var body: some View {
        let hovered = hover.tile == style
        let playing = hover.playingTile == style && !stillOnly
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                style.placeholderColor
                    .aspectRatio(1.6, contentMode: .fit)
                    .overlay {
                        if let still {
                            Image(decorative: still, scale: StyleStills.scale)
                                .resizable()
                                .interpolation(.high)
                                .opacity(playing ? 0 : 1)
                        }
                        if playing {
                            GeometryReader { geo in
                                TileScene(
                                    demo: StyleDemo(style: style, playingSince: hover.playingSince),
                                    size: geo.size,
                                    settings: settings,
                                    live: live
                                )
                            }
                        }
                    }
                    .clipped()

                // Top-left star / active badges
                HStack(spacing: 5) {
                    if hovered || pinned {
                        StudioStarButton(pinned: pinned, size: 24, action: onPin)
                    }
                    Spacer()
                    if active {
                        StudioBadge(
                            text: "Active",
                            tint: Color.black.opacity(0.65),
                            foreground: StudioPalette.liveGreen,
                            border: StudioPalette.liveGreen.opacity(0.5)
                        )
                    }
                }
                .padding(7)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(style.rawValue)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if hovered && !active {
                        Button("Apply", action: onApply)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(StudioPalette.amber)
                            .buttonStyle(.plain)
                    }
                }

                Text(style.category)
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.textTertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
        .background(selected ? StudioPalette.elevated : (hovered ? StudioPalette.cardHover : StudioPalette.card))
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                selected ? StudioPalette.hairlineAccent : (active ? StudioPalette.liveGreen.opacity(0.35) : StudioPalette.hairline),
                lineWidth: selected ? 1.5 : 1
            )
        )
        .contentShape(shape)
        .onTapGesture(perform: onInspect)
        .onHover { hover.setTile(style, hovered: $0) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(style.rawValue), \(style.category)\(active ? ", active" : "")")
    }
}

/// Compact list-mode row for Effects Store catalogs.
struct StoreEffectRow: View {
    let style: LyricStyle
    let still: CGImage?
    let selected: Bool
    let active: Bool
    let pinned: Bool
    let onInspect: () -> Void
    let onApply: () -> Void
    let onPin: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        HStack(spacing: 12) {
            ZStack {
                if let still {
                    Image(decorative: still, scale: StyleStills.scale)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    style.placeholderColor
                }
            }
            .frame(width: 68, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(style.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StudioPalette.textPrimary)
                    if active {
                        StudioBadge(
                            text: "Active",
                            tint: StudioPalette.liveGreen.opacity(0.14),
                            foreground: StudioPalette.liveGreen,
                            border: StudioPalette.liveGreen.opacity(0.4)
                        )
                    }
                    StudioBadge(text: style.category)
                }
                Text(style.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioPalette.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            StudioStarButton(pinned: pinned, size: 26, action: onPin)

            if active {
                Text("Applied")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.liveGreen)
                    .frame(width: 62)
            } else {
                Button("Apply", action: onApply)
                    .buttonStyle(StudioSecondaryButtonStyle(compact: true))
                    .frame(width: 62)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? StudioPalette.elevated : StudioPalette.card, in: shape)
        .overlay(
            shape.strokeBorder(selected ? StudioPalette.hairlineAccent : StudioPalette.hairline, lineWidth: selected ? 1.5 : 1)
        )
        .contentShape(shape)
        .onTapGesture(perform: onInspect)
    }
}
