import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var showFolderPicker = false
    @State private var showVideoPicker = false
    @State private var gridColumnsCount: Int = 6

    var onSelectBrowseFilter: (BrowseFilter) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                headerRow

                if store.unifiedEntries.isEmpty {
                    emptyWelcomeView
                } else {
                    let cols = Array(repeating: GridItem(.flexible(), spacing: 16), count: gridColumnsCount)
                    LazyVGrid(columns: cols, spacing: 22) {
                        ForEach(store.unifiedEntries) { entry in
                            Button {
                                store.selectedDetailItem = entry.primaryItem
                            } label: {
                                PosterCardView(
                                    entry: entry,
                                    showUnwatchedBadge: store.settings.showWatchedIndicators,
                                    showFilename: store.settings.showFilenames
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 28)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 110)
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

            // Top-right Liquid Glass capsule pill (+ Add, Grid, Sort, Refresh)
            InfuseGlassContainer(spacing: 14) {
                HStack(spacing: 16) {
                    Menu {
                        Button { showFolderPicker = true } label: {
                            Label("Add Folder", systemImage: "folder.badge.plus")
                        }
                        Button { showVideoPicker = true } label: {
                            Label("Open Video File", systemImage: "film")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(InfuseTheme.orange)
                    }

                    Button {
                        gridColumnsCount = (gridColumnsCount == 6) ? 4 : 6
                    } label: {
                        Image(systemName: gridColumnsCount == 6 ? "square.grid.2x2" : "square.grid.3x3")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white)
                    }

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
                .infuseGlass(in: Capsule(), interactive: true)
            }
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
