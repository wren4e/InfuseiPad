import SwiftUI

struct MediaDetailView: View {
    @EnvironmentObject var store: LibraryStore
    let item: MediaItem
    var onBack: () -> Void

    @State private var expandOverview = false
    @State private var selectedSeason: Int?
    @State private var showMoreMenu = false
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
        Array(Set(relatedEpisodes.compactMap { $0.season })).sorted()
    }

    private var activeSeason: Int {
        selectedSeason ?? currentItem.season ?? availableSeasons.first ?? 1
    }

    private var seasonEpisodes: [MediaItem] {
        relatedEpisodes.filter { ($0.season ?? 1) == activeSeason }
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
                Button(currentItem.isWatched ? "Mark as Unwatched" : "Mark as Watched") {
                    store.toggleWatched(currentItem.id)
                }
                Button(currentItem.isFavorite ? "Remove Favorite" : "Add to Favorites") {
                    store.toggleFavorite(currentItem.id)
                }
                Button("Refresh Metadata") {
                    Task { await store.enrichItemMetadata(itemId: currentItem.id, forceRefresh: true) }
                }
                if currentItem.localFileURLString != nil {
                    if relatedEpisodes.count > 1 {
                        Button("Move Episode to Recycle Bin", role: .destructive) {
                            deleteTargets = [currentItem]
                            showDeleteAlert = true
                        }
                        Button("Move Series to Recycle Bin (\(relatedEpisodes.count))", role: .destructive) {
                            deleteTargets = relatedEpisodes
                            showDeleteAlert = true
                        }
                    } else {
                        Button("Move File to Recycle Bin", role: .destructive) {
                            deleteTargets = [currentItem]
                            showDeleteAlert = true
                        }
                    }
                } else {
                    Button("Remove from Library", role: .destructive) {
                        deleteTargets = relatedEpisodes.count > 1 ? relatedEpisodes : [currentItem]
                        showDeleteAlert = true
                    }
                }
                Button("Cancel", role: .cancel) {}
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
                    ArtworkImageView(item: currentItem, isBackdrop: true)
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
            TitleLogoView(item: currentItem, maxWidth: 320, maxHeight: 104)

            InfusePlayCapsuleButton(item: currentItem) {
                store.playItem(currentItem)
            }

            HStack(spacing: 0) {
                circleActionButton(
                    icon: currentItem.isWatched ? "eye.fill" : "eye",
                    isActive: currentItem.isWatched
                ) { store.toggleWatched(currentItem.id) }

                Spacer()

                circleActionButton(
                    icon: currentItem.isBookmarked ? "bookmark.fill" : "bookmark",
                    isActive: currentItem.isBookmarked
                ) { store.toggleBookmark(currentItem.id) }

                Spacer()

                circleActionButton(
                    icon: currentItem.isFavorite ? "star.fill" : "star",
                    isActive: currentItem.isFavorite
                ) { store.toggleFavorite(currentItem.id) }

                Spacer()

                circleActionButton(
                    icon: "arrow.clockwise",
                    isActive: false
                ) {
                    Task { await store.enrichItemMetadata(itemId: currentItem.id, forceRefresh: true) }
                }

                Spacer()

                circleActionButton(
                    icon: "play.rectangle",
                    isActive: false
                ) { store.playItem(currentItem) }
            }
        }
    }

    private var rightMetadataColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            if currentItem.mediaType == .episode, let s = currentItem.season, let e = currentItem.episode {
                Text("S\(s) • E\(e)\(currentItem.episodeTitle.map { " - \($0)" } ?? "")")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Text(currentItem.title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }

            if let overview = currentItem.overview, !overview.isEmpty {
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
                if !currentItem.formattedDuration.isEmpty {
                    Text(currentItem.formattedDuration)
                }
                if let year = currentItem.year {
                    Text("\(year)")
                }
                if let cr = currentItem.contentRating {
                    Text(cr)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(InfuseTheme.textSecondary.opacity(0.6), lineWidth: 1))
                }
                if let res = currentItem.resolutionBadge {
                    Text(res)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(InfuseTheme.textSecondary.opacity(0.6), lineWidth: 1))
                }
                if !currentItem.genres.isEmpty {
                    Text(currentItem.genres.prefix(2).joined(separator: ", "))
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(InfuseTheme.textSecondary)

            HStack(spacing: 16) {
                if let rating = currentItem.ratingText {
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
                if let codec = currentItem.codecBadge {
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
                                                        .strokeBorder(ep.id == currentItem.id ? InfuseTheme.orange : Color.white.opacity(0.1), lineWidth: ep.id == currentItem.id ? 2 : 0.6)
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
                    detailInfoRow(label: "Filename", value: currentItem.originalFilename)
                    Divider().background(InfuseTheme.hairline)
                    detailInfoRow(label: "Size", value: currentItem.formattedFileSize)
                    if let codec = currentItem.codecBadge {
                        Divider().background(InfuseTheme.hairline)
                        detailInfoRow(label: "Format", value: "\(currentItem.resolutionBadge ?? "") \(codec)".trimmingCharacters(in: .whitespaces))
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
