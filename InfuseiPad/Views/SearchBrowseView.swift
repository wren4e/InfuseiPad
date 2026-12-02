import SwiftUI

enum BrowseFilter: String, CaseIterable, Identifiable {
    case all = "All Items"
    case movies = "All Movies"
    case tvShows = "All TV Shows"
    case recentlyAdded = "Recently Added"
    case unwatched = "Unwatched"
    case favorites = "Favorites"
    case byGenre = "By Genre"

    var id: String { rawValue }
}

struct SearchBrowseView: View {
    @EnvironmentObject var store: LibraryStore
    @Binding var selectedFilter: BrowseFilter
    @State private var searchText = ""
    @State private var selectedGenre: String?
    @State private var scopeFilter: Int = 0 // 0 = All, 1 = Local
    @State private var gridColumnsCount: Int = 6

    private var filteredItems: [MediaItem] {
        var list: [MediaItem]
        switch selectedFilter {
        case .all, .recentlyAdded:
            list = store.recentlyAddedItems
        case .movies:
            list = store.movieItems
        case .tvShows:
            list = store.tvShowItems
        case .unwatched:
            list = store.unwatchedItems
        case .favorites:
            list = store.favoriteItems
        case .byGenre:
            if let g = selectedGenre {
                list = store.items.filter { $0.genres.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) }
            } else {
                list = store.items
            }
        }

        if scopeFilter == 1 {
            list = list.filter { $0.localFileURLString != nil }
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(q) ||
                $0.originalFilename.localizedCaseInsensitiveContains(q) ||
                $0.genres.contains(where: { $0.localizedCaseInsensitiveContains(q) })
            }
        }
        return list
    }

    var body: some View {
        HStack(spacing: 0) {
            leftSidebar
                .frame(width: 270)
                .background(InfuseTheme.oledBlack)

            Rectangle()
                .fill(InfuseTheme.hairline)
                .frame(width: 1)

            rightMainPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(InfuseTheme.oledBlack)
        }
        .background(InfuseTheme.oledBlack.ignoresSafeArea())
    }

    private var leftSidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Search")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 16)

            // Pill Search Input
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(InfuseTheme.textSecondary)
                TextField("Search", text: $searchText)
                    .foregroundStyle(.white)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(InfuseTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(InfuseTheme.surfaceCard, in: Capsule())
            .padding(.horizontal, 16)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(BrowseFilter.allCases) { filter in
                        let isSelected = (selectedFilter == filter)
                        Button {
                            selectedFilter = filter
                            if filter != .byGenre { selectedGenre = nil }
                        } label: {
                            HStack {
                                Text(filter.rawValue)
                                    .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .white : Color.white.opacity(0.85))
                                Spacer()
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 13)
                            .background(isSelected ? InfuseTheme.surfaceElevated.opacity(0.8) : Color.clear)
                        }
                        .buttonStyle(.plain)

                        Divider().background(InfuseTheme.hairline).padding(.leading, 18)
                    }
                }
            }
            .padding(.bottom, 90)
        }
    }

    private var rightMainPane: some View {
        VStack(spacing: 14) {
            // Top Bar
            HStack {
                if selectedFilter == .byGenre && selectedGenre != nil {
                    Button {
                        selectedGenre = nil
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(InfuseTheme.surfaceCard, in: Circle())
                    }
                } else {
                    Spacer().frame(width: 38)
                }

                Spacer()

                Text(selectedGenre ?? selectedFilter.rawValue)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                HStack(spacing: 14) {
                    Button {
                        gridColumnsCount = (gridColumnsCount == 6) ? 4 : 6
                    } label: {
                        Image(systemName: gridColumnsCount == 6 ? "square.grid.2x2" : "square.grid.3x3")
                            .font(.system(size: 15))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(InfuseTheme.surfaceCard, in: Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)

            if selectedFilter == .byGenre && selectedGenre == nil && searchText.isEmpty {
                genreBannerList
            } else {
                Picker("", selection: $scopeFilter) {
                    Text("All").tag(0)
                    Text("Local").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                posterGrid
            }
        }
    }

    private var genreBannerList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 16) {
                ForEach(store.allGenres, id: \.self) { genre in
                    Button {
                        selectedGenre = genre
                    } label: {
                        ZStack {
                            InfuseTheme.genreGradient(for: genre)
                            Text(genre)
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 110)
        }
    }

    private var posterGrid: some View {
        Group {
            if filteredItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 40))
                        .foregroundStyle(InfuseTheme.textMuted)
                    Text("No matching titles")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(InfuseTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    let cols = Array(repeating: GridItem(.flexible(), spacing: 14), count: gridColumnsCount)
                    LazyVGrid(columns: cols, spacing: 20) {
                        ForEach(filteredItems) { item in
                            Button {
                                store.selectedDetailItem = item
                            } label: {
                                PosterCardView(
                                    item: item,
                                    showUnwatchedBadge: store.settings.showWatchedIndicators
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 110)
                }
            }
        }
    }
}
