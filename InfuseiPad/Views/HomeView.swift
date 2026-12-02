import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var showFolderPicker = false
    @State private var showVideoPicker = false

    private let favoritesData: [(title: String, icon: String, filter: BrowseFilter)] = [
        ("Library", "play.square.stack", .recentlyAdded),
        ("Movies", "film", .movies),
        ("TV Shows", "tv", .tvShows),
        ("Unwatched", "eye.slash", .unwatched),
        ("Playlists", "text.badge.plus", .favorites),
        ("Favorites", "star.fill", .favorites),
    ]

    var onSelectBrowseFilter: (BrowseFilter) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                headerRow

                if store.items.isEmpty {
                    emptyWelcomeView
                } else {
                    if !store.upNextItems.isEmpty {
                        upNextSection
                    }

                    favoritesSection

                    if !store.recentlyAddedItems.isEmpty {
                        posterShelf(title: "Recently Added", items: store.recentlyAddedItems, filter: .recentlyAdded)
                    }

                    if !store.movieItems.isEmpty {
                        posterShelf(title: "Movies", items: store.movieItems, filter: .movies)
                    }

                    if !store.tvShowItems.isEmpty {
                        posterShelf(title: "TV Shows", items: store.tvShowItems, filter: .tvShows)
                    }
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 110) // clearance for floating pill tab bar
        }
        .background(InfuseTheme.oledBlack.ignoresSafeArea())
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.addFolderBookmark(url) }
            }
        }
        .fileImporter(
            isPresented: $showVideoPicker,
            allowedContentTypes: [.movie, .video, .item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.openSingleVideoFile(url, playImmediately: true) }
            }
        }
    }

    private var headerRow: some View {
        HStack {
            Text("Home")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(InfuseTheme.textPrimary)

            Spacer()

            // Top-right frosted capsule pill (Sort + Refresh)
            HStack(spacing: 18) {
                Menu {
                    ForEach(SortOrderOption.allCases, id: \.rawValue) { opt in
                        Button {
                            store.settings.sortOrder = opt.rawValue
                            store.saveSettings()
                        } label: {
                            HStack {
                                Text(opt.rawValue)
                                if store.settings.sortOrder == opt.rawValue {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                }

                Button {
                    Task { await store.scanAllLocalSources() }
                } label: {
                    if store.isScanning {
                        ProgressView().tint(.white).scaleEffect(0.75)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(InfuseTheme.surfaceCard.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
        }
        .padding(.horizontal, 28)
    }

    private var upNextSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 18) {
                ForEach(store.upNextItems) { item in
                    UpNextCardView(item: item, width: 328) {
                        store.playItem(item)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.selectedDetailItem = item
                    }
                }
            }
            .padding(.horizontal, 28)
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "Favorites") {
                onSelectBrowseFilter(.favorites)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(Array(favoritesData.enumerated()), id: \.offset) { idx, entry in
                        Button {
                            onSelectBrowseFilter(entry.filter)
                        } label: {
                            FavoriteTileView(title: entry.title, systemImage: entry.icon, gradientIndex: idx)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 28)
            }
        }
    }

    private func posterShelf(title: String, items: [MediaItem], filter: BrowseFilter) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: title) {
                onSelectBrowseFilter(filter)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(items.prefix(20)) { item in
                        Button {
                            store.selectedDetailItem = item
                        } label: {
                            PosterCardView(
                                item: item,
                                showUnwatchedBadge: store.settings.showWatchedIndicators,
                                width: 142
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 28)
            }
        }
    }

    private func sectionHeader(title: String, onSeeAll: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(InfuseTheme.textPrimary)
            Spacer()
            Button("See All", action: onSeeAll)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(InfuseTheme.orange)
        }
        .padding(.horizontal, 28)
    }

    private var emptyWelcomeView: some View {
        VStack(spacing: 24) {
            VStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [InfuseTheme.orange, Color(red: 0.72, green: 0.25, blue: 0.04)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 82, height: 82)
                    Image(systemName: "play.fill")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.white)
                }

                Text("Your library, beautifully unified")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)

                Text("Add a video folder from Files, connect WebDAV or Jellyfin, or open a single movie file.")
                    .font(.system(size: 15))
                    .foregroundStyle(InfuseTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480)
            }

            HStack(spacing: 14) {
                Button {
                    showFolderPicker = true
                } label: {
                    Label("Add Folder", systemImage: "folder.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 13)
                        .background(InfuseTheme.orange, in: Capsule())
                }

                Button {
                    showVideoPicker = true
                } label: {
                    Label("Open Video", systemImage: "film")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 13)
                        .background(InfuseTheme.surfaceElevated, in: Capsule())
                }

                Button {
                    store.loadDemoShowcase()
                } label: {
                    Label("Preview Demo Library", systemImage: "sparkles")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(InfuseTheme.orange)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 13)
                        .background(InfuseTheme.surfaceCard, in: Capsule())
                        .overlay(Capsule().strokeBorder(InfuseTheme.orange.opacity(0.4), lineWidth: 1))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 70)
        .padding(.horizontal, 32)
    }
}
