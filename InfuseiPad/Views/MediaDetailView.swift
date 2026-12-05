import SwiftUI

struct MediaDetailView: View {
    @EnvironmentObject var store: LibraryStore
    let item: MediaItem
    var onBack: () -> Void

    @State private var expandOverview = false
    @State private var selectedSeason: Int?
    @State private var showMoreMenu = false
    @State private var showArtworkPicker = false
    @State private var showDeleteAlert = false
    @State private var deleteTargets: [MediaItem] = []

    private var currentItem: MediaItem {
        store.items.first(where: { $0.id == item.id }) ?? item
    }

    private var relatedEpisodes: [MediaItem] {
        guard currentItem.mediaType == .episode else { return [] }
        return store.episodesForSeries(of: currentItem)
    }

    private var availableSeasons: [Int] {
        let seasons = Array(Set(relatedEpisodes.compactMap { $0.season ?? 1 })).sorted()
        return seasons.isEmpty && !relatedEpisodes.isEmpty ? [1] : seasons
    }

    private var activeSeason: Int {
        if let selectedSeason, availableSeasons.contains(selectedSeason) {
            return selectedSeason
        }
        if let itemSeason = currentItem.season, availableSeasons.contains(itemSeason) {
            return itemSeason
        }
        return availableSeasons.first ?? 1
    }

    private var seasonEpisodes: [MediaItem] {
        relatedEpisodes.filter { ($0.season ?? 1) == activeSeason }
    }

    /// Item driving Hero backdrop, title metadata, and primary Play button (switches cleanly per selected season).
    private var displayedItem: MediaItem {
        guard currentItem.mediaType == .episode, !relatedEpisodes.isEmpty else {
            return currentItem
        }
        return store.seasonArtworkDisplayItem(
            from: relatedEpisodes,
            season: activeSeason,
            fallback: currentItem
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            InfuseTheme.oledBlack.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    heroBackdropSection
                    lowerContentSection
                }
                .padding(.bottom, 60)
            }
            .ignoresSafeArea(edges: .top)

            // Floating top glass circles
            HStack(alignment: .center) {
                InfuseBackButton {
                    onBack()
                }

                Spacer()

                Button {
                    showMoreMenu = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 27, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .infuseGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .confirmationDialog("Options", isPresented: $showMoreMenu, titleVisibility: .visible) {
                Button("Choose Cover & Backdrop") {
                    showArtworkPicker = true
                }
                Button(displayedItem.isWatched ? "Mark as Unwatched" : "Mark as Watched") {
                    store.toggleWatched(displayedItem.id)
                }
                Button(displayedItem.isFavorite ? "Remove Favorite" : "Add to Favorites") {
                    store.toggleFavorite(displayedItem.id)
                }
                Button("Refresh Metadata") {
                    Task { await store.enrichItemMetadata(itemId: displayedItem.id, forceRefresh: true) }
                }
                if displayedItem.localFileURLString != nil {
                    if relatedEpisodes.count > 1 {
                        Button("Move Episode to Recycle Bin", role: .destructive) {
                            deleteTargets = [displayedItem]
                            showDeleteAlert = true
                        }
                        Button("Move Series to Recycle Bin (\(relatedEpisodes.count))", role: .destructive) {
                            deleteTargets = relatedEpisodes
                            showDeleteAlert = true
                        }
                    } else {
                        Button("Move File to Recycle Bin", role: .destructive) {
                            deleteTargets = [displayedItem]
                            showDeleteAlert = true
                        }
                    }
                } else {
                    Button("Remove from Library", role: .destructive) {
                        deleteTargets = relatedEpisodes.count > 1 ? relatedEpisodes : [displayedItem]
                        showDeleteAlert = true
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showArtworkPicker) {
                ArtworkPickerSheet(
                    item: displayedItem,
                    season: relatedEpisodes.isEmpty ? nil : activeSeason,
                    hasMultipleSeasons: availableSeasons.count > 1
                )
                .environmentObject(store)
                .preferredColorScheme(.dark)
            }
            .alert("Move to Recycle Bin?", isPresented: $showDeleteAlert) {
                Button("Move to Recycle Bin", role: .destructive) {
                    let targets = deleteTargets
                    let remainingAfter = relatedEpisodes.filter { ep in !targets.contains(where: { $0.id == ep.id }) }
                    _ = store.moveToRecycleBin(targets)
                    if remainingAfter.isEmpty {
                        onBack()
                    } else {
                        store.selectedDetailItem = remainingAfter.first
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if deleteTargets.count > 1 {
                    Text("\(deleteTargets.count) files will be moved to the Recycle Bin.")
                } else if let target = deleteTargets.first {
                    Text("\"\(target.originalFilename)\" will be removed from your library and moved to the Recycle Bin.")
                }
            }
        }
        .infuseBackSwipe(interactiveSlide: true) {
            onBack()
        }
    }

    private var heroBackdropSection: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 660)
                .overlay {
                    ArtworkImageView(item: displayedItem, isBackdrop: true)
                        .id("\(displayedItem.id)_\(activeSeason)_\(displayedItem.backdropURLString ?? "")")
                }
                .clipped()

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.35), location: 0.0),
                    .init(color: .clear, location: 0.28),
                    .init(color: .black.opacity(0.72), location: 0.82),
                    .init(color: .black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 660)

            // Title + Play pinned to the BOTTOM-LEFT so the artwork stays unobstructed
            HStack(alignment: .bottom, spacing: 0) {
                leftActionColumn
                    .frame(width: 320, alignment: .leading)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 26)
        }
    }

    private var leftActionColumn: some View {
        VStack(alignment: .center, spacing: 16) {
            TitleLogoView(item: displayedItem, maxWidth: 320, maxHeight: 104)

            InfusePlayCapsuleButton(item: displayedItem) {
                store.playItem(displayedItem)
            }

            HStack(spacing: 0) {
                circleActionButton(
                    icon: displayedItem.isWatched ? "eye.fill" : "eye",
                    isActive: displayedItem.isWatched
                ) { store.toggleWatched(displayedItem.id) }

                Spacer()

                circleActionButton(
                    icon: displayedItem.isBookmarked ? "bookmark.fill" : "bookmark",
                    isActive: displayedItem.isBookmarked
                ) { store.toggleBookmark(displayedItem.id) }

                Spacer()

                circleActionButton(
                    icon: displayedItem.isFavorite ? "star.fill" : "star",
                    isActive: displayedItem.isFavorite
                ) { store.toggleFavorite(displayedItem.id) }

                Spacer()

                circleActionButton(
                    icon: "photo.on.rectangle.angled",
                    isActive: false
                ) {
                    showArtworkPicker = true
                }

                Spacer()

                circleActionButton(
                    icon: "arrow.clockwise",
                    isActive: false
                ) {
                    Task { await store.enrichItemMetadata(itemId: displayedItem.id, forceRefresh: true) }
                }
            }
        }
    }

    private var rightMetadataColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if displayedItem.mediaType == .episode, let s = displayedItem.season, let e = displayedItem.episode {
                Text("S\(s) • E\(e)\(displayedItem.episodeTitle.map { " - \($0)" } ?? "")")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Text(displayedItem.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }

            if let overview = displayedItem.overview, !overview.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(overview)
                        .font(.system(size: 14.5))
                        .foregroundStyle(Color.white.opacity(0.84))
                        .lineLimit(expandOverview ? 12 : 2)

                    Button(expandOverview ? "LESS" : "MORE") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            expandOverview.toggle()
                        }
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(InfuseTheme.textSecondary)
                }
            }

            HStack(spacing: 12) {
                if !displayedItem.formattedDuration.isEmpty {
                    Text(displayedItem.formattedDuration)
                }
                if let year = displayedItem.year {
                    Text("\(year)")
                }
                if let cr = displayedItem.contentRating {
                    Text(cr)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(InfuseTheme.textSecondary.opacity(0.6), lineWidth: 1))
                }
                if let res = displayedItem.resolutionBadge {
                    Text(res)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(InfuseTheme.textSecondary.opacity(0.6), lineWidth: 1))
                }
                if !displayedItem.genres.isEmpty {
                    Text(displayedItem.genres.prefix(2).joined(separator: ", "))
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(InfuseTheme.textSecondary)

            HStack(spacing: 16) {
                if let rating = displayedItem.ratingText {
                    HStack(spacing: 6) {
                        Text("RATING")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.cyan, in: RoundedRectangle(cornerRadius: 4))
                        Text(rating)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                if let codec = displayedItem.codecBadge {
                    Text(codec)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(InfuseTheme.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(InfuseTheme.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            .padding(.top, 2)
        }
    }

    private var lowerContentSection: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Overview + metadata live BELOW the artwork so the backdrop stays fully visible
            rightMetadataColumn
                .padding(.horizontal, 32)
                .padding(.top, 2)

            if !relatedEpisodes.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    // Season selector pills
                    HStack(spacing: 10) {
                        ForEach(availableSeasons, id: \.self) { season in
                            let active = (season == activeSeason)
                            Button {
                                selectedSeason = season
                            } label: {
                                Text("Season \(season)")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(active ? .black : .white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(active ? Color.white : InfuseTheme.surfaceCard, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Text("\(seasonEpisodes.count) Episodes")
                            .font(.system(size: 13))
                            .foregroundStyle(InfuseTheme.textSecondary)
                    }
                    .padding(.horizontal, 32)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 16) {
                            ForEach(seasonEpisodes) { ep in
                                Button {
                                    store.selectedDetailItem = ep
                                    store.playItem(ep)
                                } label: {
                                    VStack(alignment: .leading, spacing: 7) {
                                        ZStack(alignment: .bottomLeading) {
                                            Color.clear
                                                .frame(width: 240, height: 135)
                                                .overlay {
                                                    ArtworkImageView(item: ep, isBackdrop: true, preferEpisodeStill: true)
                                                }
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12)
                                                        .strokeBorder(ep.id == displayedItem.id ? InfuseTheme.orange : Color.white.opacity(0.1), lineWidth: ep.id == displayedItem.id ? 2 : 0.6)
                                                )

                                            if ep.progress > 0 {
                                                InfuseProgressBar(progress: ep.progress, height: 3)
                                                    .padding(.horizontal, 8)
                                                    .padding(.bottom, 6)
                                            }
                                        }

                                        HStack {
                                            Text(ep.subtitleLine)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            if ep.isWatched {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 13))
                                                    .foregroundStyle(InfuseTheme.orange)
                                            }
                                        }

                                        if let epOverview = ep.overview, !epOverview.isEmpty {
                                            Text(epOverview)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(InfuseTheme.textSecondary)
                                                .lineLimit(2)
                                        }
                                    }
                                    .frame(width: 240, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 32)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("File Details")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)

                VStack(spacing: 0) {
                    detailInfoRow(label: "Filename", value: displayedItem.originalFilename)
                    Divider().background(InfuseTheme.hairline)
                    detailInfoRow(label: "Size", value: displayedItem.formattedFileSize)
                    if let codec = displayedItem.codecBadge {
                        Divider().background(InfuseTheme.hairline)
                        detailInfoRow(label: "Format", value: "\(displayedItem.resolutionBadge ?? "") \(codec)".trimmingCharacters(in: .whitespaces))
                    }
                }
                .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 32)
            .padding(.top, 12)
        }
    }

    private func detailInfoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(InfuseTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 14))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func circleActionButton(icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isActive ? Color.black : .white)
                .frame(width: 42, height: 42)
                .infuseGlass(in: Circle(), interactive: true, tint: isActive ? .white : nil)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Interactive Cover (Poster) & Backdrop Picker Sheet
private struct ArtworkPickerSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let item: MediaItem
    let season: Int?
    let hasMultipleSeasons: Bool

    enum ArtworkKind: String, CaseIterable {
        case poster = "Cover Poster"
        case backdrop = "Backdrop Image"
    }

    @State private var selectedKind: ArtworkKind = .poster
    @State private var posterURLs: [String] = []
    @State private var backdropURLs: [String] = []
    @State private var selectedPosterURL: String?
    @State private var selectedBackdropURL: String?
    @State private var applyToAllSeasons: Bool = false
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            ZStack {
                InfuseTheme.oledBlack.ignoresSafeArea()

                VStack(spacing: 16) {
                    Picker("Artwork Type", selection: $selectedKind) {
                        ForEach(ArtworkKind.allCases, id: \.self) { kind in
                            Text(kind.rawValue).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)

                    if let season, hasMultipleSeasons {
                        Toggle("Apply to All Seasons (instead of Season \(season) only)", isOn: $applyToAllSeasons)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .tint(InfuseTheme.orange)
                            .padding(.horizontal, 20)
                    }

                    if isLoading {
                        VStack(spacing: 10) {
                            Spacer()
                            ProgressView().tint(.white)
                            Text("Finding available artwork…")
                                .font(.system(size: 13))
                                .foregroundStyle(InfuseTheme.textSecondary)
                            Spacer()
                        }
                    } else {
                        let urls = selectedKind == .poster ? posterURLs : backdropURLs
                        if urls.isEmpty {
                            VStack(spacing: 10) {
                                Spacer()
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 38, weight: .light))
                                    .foregroundStyle(InfuseTheme.textSecondary)
                                Text("No extra \(selectedKind == .poster ? "posters" : "backdrops") found online.")
                                    .font(.system(size: 15))
                                    .foregroundStyle(InfuseTheme.textSecondary)
                                Text("You can also add a free TMDB API key in Settings -> Metadata & Artwork for dozens more posters and backdrops.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(InfuseTheme.textSecondary.opacity(0.8))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 36)
                                Spacer()
                            }
                        } else {
                            let isPoster = (selectedKind == .poster)
                            let columns = Array(
                                repeating: GridItem(.flexible(), spacing: 14),
                                count: isPoster ? 3 : 2
                            )
                            ScrollView {
                                LazyVGrid(columns: columns, spacing: 14) {
                                    ForEach(urls, id: \.self) { urlStr in
                                        let isSelected = isPoster
                                            ? (selectedPosterURL == urlStr)
                                            : (selectedBackdropURL == urlStr)

                                        Button {
                                            Task {
                                                if isPoster {
                                                    selectedPosterURL = urlStr
                                                    await store.applyCustomArtwork(
                                                        for: item,
                                                        season: season,
                                                        posterURL: urlStr,
                                                        backdropURL: nil,
                                                        applyToAllSeasons: applyToAllSeasons
                                                    )
                                                } else {
                                                    selectedBackdropURL = urlStr
                                                    await store.applyCustomArtwork(
                                                        for: item,
                                                        season: season,
                                                        posterURL: nil,
                                                        backdropURL: urlStr,
                                                        applyToAllSeasons: applyToAllSeasons
                                                    )
                                                }
                                            }
                                        } label: {
                                            ZStack(alignment: .topTrailing) {
                                                Color.clear
                                                    .aspectRatio(isPoster ? 2.0 / 3.0 : 16.0 / 9.0, contentMode: .fit)
                                                    .overlay {
                                                        ArtworkCandidateThumbnail(urlString: urlStr)
                                                    }
                                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                            .strokeBorder(
                                                                isSelected ? InfuseTheme.orange : Color.white.opacity(0.14),
                                                                lineWidth: isSelected ? 3 : 0.8
                                                            )
                                                    )

                                                if isSelected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 22))
                                                        .foregroundStyle(InfuseTheme.orange, .white)
                                                        .padding(8)
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.bottom, 24)
                            }
                        }
                    }
                }
                .padding(.top, 10)
            }
            .navigationTitle(season.map { "\(item.seriesTitle ?? item.title) · Season \($0)" } ?? item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(InfuseTheme.orange)
                }
            }
            .task {
                selectedPosterURL = item.posterURLString
                selectedBackdropURL = item.backdropURLString
                let gallery = await MetadataService.shared.fetchArtworkGallery(
                    for: item,
                    season: season,
                    tmdbApiKey: store.settings.tmdbApiKey
                )
                posterURLs = gallery.posters
                backdropURLs = gallery.backdrops
                store.mergeArtworkGallery(gallery, for: item)
                isLoading = false
            }
        }
    }
}

private struct ArtworkCandidateThumbnail: View {
    let urlString: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            InfuseTheme.surfaceCard
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ProgressView().tint(.white.opacity(0.6))
            }
        }
        .clipped()
        .task(id: urlString) {
            guard let url = URL(string: urlString) else { return }
            if let cached = ArtworkCache.shared.memoryImage(for: url) {
                image = cached
            } else {
                image = await ArtworkCache.shared.image(for: url)
            }
        }
    }
}
