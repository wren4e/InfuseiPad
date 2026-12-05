import SwiftUI
import UIKit
import Combine
import Foundation
import UniformTypeIdentifiers

private struct HomeScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct HomeScrollTracker: ViewModifier {
    @Binding var scrollDownOffset: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    max(0, geo.contentOffset.y + geo.contentInsets.top)
                } action: { _, newOffset in
                    scrollDownOffset = newOffset
                }
        } else {
            content
                .coordinateSpace(name: "homeScroll")
                .onPreferenceChange(HomeScrollOffsetKey.self) { minY in
                    scrollDownOffset = max(0, 16 - minY)
                }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.infuseGlossiness) private var glossiness
    @Environment(\.scenePhase) private var scenePhase
    @State private var showFolderPicker = false
    @State private var showVideoPicker = false
    @State private var gridColumnsCount: Int = 6
    @State private var showSortSheet = false
    @State private var showAddSheet = false

    // Hero Slider & Dynamic Scroll Background State
    @State private var sliderEntryIDs: [String] = []
    @State private var currentSlideIndex: Int = 0
    @State private var scrollDownOffset: CGFloat = 0
    @State private var autoSlideTask: Task<Void, Never>?
    @State private var isOnExternalMonitor: Bool = false

    var onSelectBrowseFilter: (BrowseFilter) -> Void

    private var shouldAutoAdvanceSlider: Bool {
        sliderEntries.count > 1 &&
        scenePhase == .active &&
        store.activeTab == .home &&
        store.selectedDetailItem == nil &&
        store.activePlaybackItem == nil
    }

    private var sliderEntries: [LibraryEntry] {
        let map = Dictionary(uniqueKeysWithValues: store.unifiedEntries.map { ($0.id, $0) })
        let resolved = sliderEntryIDs.compactMap { map[$0] }
        if !resolved.isEmpty {
            return resolved
        }
        return store.prioritizedSliderEntries
    }

    private var activeSliderEntry: LibraryEntry? {
        let list = sliderEntries
        guard !list.isEmpty else { return nil }
        let safeIdx = max(0, min(currentSlideIndex, list.count - 1))
        return list[safeIdx]
    }

    var body: some View {
        GeometryReader { screenGeo in
            let screenH = max(screenGeo.size.height, 400)
            let darknessOpacity = scrollDarknessOpacity(scrollDown: scrollDownOffset, screenHeight: screenH)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    headerRow
                        .background {
                            if #unavailable(iOS 18.0) {
                                GeometryReader { proxy in
                                    Color.clear
                                        .preference(
                                            key: HomeScrollOffsetKey.self,
                                            value: proxy.frame(in: .named("homeScroll")).minY
                                        )
                                }
                            }
                        }

                    if store.unifiedEntries.isEmpty {
                        emptyWelcomeView
                    } else {
                        if !sliderEntries.isEmpty {
                            heroSliderSection(screenSize: screenGeo.size)
                        }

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
                .padding(.bottom, 130)
            }
            .modifier(HomeScrollTracker(scrollDownOffset: $scrollDownOffset))
            .background {
                GeometryReader { fullGeo in
                    dynamicHeroBackground(screenSize: fullGeo.size, darknessOpacity: darknessOpacity)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            .background {
                HomeWindowScreenDetector { onExternal in
                    if isOnExternalMonitor != onExternal {
                        isOnExternalMonitor = onExternal
                    }
                }
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
            }
        }
        .onAppear {
            syncSliderPoolIfNeeded(forceReshuffle: sliderEntryIDs.isEmpty)
            rescheduleSliderAutoAdvance()
        }
        .onDisappear {
            autoSlideTask?.cancel()
            autoSlideTask = nil
        }
        .onChange(of: store.unifiedEntries.map(\.id)) { _, _ in
            syncSliderPoolIfNeeded(forceReshuffle: false)
            rescheduleSliderAutoAdvance()
        }
        .onChange(of: shouldAutoAdvanceSlider) { _, _ in
            rescheduleSliderAutoAdvance()
        }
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
        .confirmationDialog("Sort Library", isPresented: $showSortSheet, titleVisibility: .visible) {
            ForEach(SortOrderOption.allCases, id: \.rawValue) { opt in
                Button(opt.rawValue) {
                    store.settings.sortOrder = opt.rawValue
                    store.saveSettings()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Add Media", isPresented: $showAddSheet, titleVisibility: .visible) {
            Button("Add Folder…") { showFolderPicker = true }
            Button("Open Video File…") { showVideoPicker = true }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Dynamic Blurred Background + 50% Scroll Darkening + 1/3 Bottom Black Gradient -> OLED Black

    /// 0.0 at rest (vibrant blur + bottom 1/3 black gradient) -> 0.50 as user scrolls down -> 1.0 pure OLED black past 1/3 threshold
    private func scrollDarknessOpacity(scrollDown: CGFloat, screenHeight: CGFloat) -> Double {
        let midScroll = screenHeight * 0.18
        let fullOLEDScroll = screenHeight * 0.42
        if scrollDown <= 0 { return 0.0 }
        if scrollDown < midScroll {
            return 0.50 * Double(scrollDown / max(1, midScroll))
        }
        let tailProgress = min(1.0, max(0.0, Double((scrollDown - midScroll) / max(1, fullOLEDScroll - midScroll))))
        return 0.50 + 0.50 * tailProgress
    }

    @ViewBuilder
    private func dynamicHeroBackground(screenSize: CGSize, darknessOpacity: Double) -> some View {
        if let active = activeSliderEntry {
            let bgItem = backdropSourceItem(for: active)
            ZStack {
                HomeBlurredBackdrop(item: bgItem, screenSize: screenSize)
                    .id(bgItem.id)
                    .transition(.opacity)

                // 0.0 at top -> 0.50 (50% dark) while scrolling -> 1.0 pure OLED black past gradient threshold
                InfuseTheme.oledBlack.opacity(darknessOpacity)
            }
            .frame(width: screenSize.width, height: screenSize.height)
            .clipped()
            .animation(.easeInOut(duration: 0.45), value: bgItem.id)
        } else {
            InfuseTheme.oledBlack
                .frame(width: screenSize.width, height: screenSize.height)
        }
    }

    // MARK: - Full-Grid-Width Top Hero Slider

    private func heroSliderSection(screenSize: CGSize) -> some View {
        let entries = sliderEntries
        let horizontalPad: CGFloat = 28
        let sliderWidth = max(300, screenSize.width - horizontalPad * 2)
        let baseSliderHeight = min(460, max(320, screenSize.height * 0.52))
        let sliderHeight = isOnExternalMonitor
            ? min(screenSize.height * 0.92, baseSliderHeight * 1.7)
            : baseSliderHeight

        return TabView(selection: $currentSlideIndex) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                heroSlideCard(entry: entry, width: sliderWidth, height: sliderHeight)
                    .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(width: sliderWidth, height: sliderHeight)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.08 + 0.30 * glossiness),
                            Color.white.opacity(0.04 + 0.08 * glossiness)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
        .simultaneousGesture(
            DragGesture(minimumDistance: 18)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        autoSlideTask?.cancel()
                    }
                }
                .onEnded { _ in
                    rescheduleSliderAutoAdvance()
                }
        )
        .onChange(of: currentSlideIndex) { _, _ in
            rescheduleSliderAutoAdvance()
        }
        .padding(.horizontal, horizontalPad)
    }

    private func heroSlideCard(entry: LibraryEntry, width: CGFloat, height: CGFloat) -> some View {
        let artworkItem = backdropSourceItem(for: entry)
        let primaryItem = entry.primaryItem

        return ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(width: width, height: height)
                .overlay {
                    ArtworkImageView(item: artworkItem, isBackdrop: true)
                }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture {
                    store.selectedDetailItem = primaryItem
                }

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: .black.opacity(0.72), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            let buttonW = min(320, max(210, width * 0.36))
            VStack(alignment: .center, spacing: 14) {
                TitleLogoView(
                    item: primaryItem,
                    maxWidth: buttonW,
                    maxHeight: 104
                )
                .allowsHitTesting(false)

                InfusePlayCapsuleButton(item: primaryItem) {
                    store.playItem(primaryItem)
                }
                .frame(width: buttonW)
            }
            .padding(.leading, 26)
            .padding(.bottom, 24)
        }
        .frame(width: width, height: height)
        .clipped()
        .task(id: artworkItem.id) {
            if artworkItem.backdropURLString == nil && artworkItem.backdropPath == nil {
                await store.ensureFallbackBackdropFrame(itemId: artworkItem.id)
            }
        }
    }

    private func backdropSourceItem(for entry: LibraryEntry) -> MediaItem {
        switch entry {
        case .movie(let m):
            return m
        case .series(let s):
            return s.episodes.first(where: { $0.backdropURLString != nil })
                ?? s.episodes.first(where: { $0.backdropPath != nil })
                ?? s.episodes.first(where: { $0.episodeStillURLString != nil })
                ?? s.representative
        }
    }

    private func syncSliderPoolIfNeeded(forceReshuffle: Bool) {
        let ordered = store.orderedSliderIDs(existingOrder: sliderEntryIDs, forceReshuffle: forceReshuffle)
        sliderEntryIDs = ordered
        if ordered.isEmpty || forceReshuffle || currentSlideIndex >= ordered.count {
            currentSlideIndex = 0
        }
        rescheduleSliderAutoAdvance()
    }

    private func rescheduleSliderAutoAdvance() {
        autoSlideTask?.cancel()
        guard shouldAutoAdvanceSlider else {
            autoSlideTask = nil
            return
        }
        autoSlideTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard shouldAutoAdvanceSlider else { return }
                let count = sliderEntries.count
                guard count > 1 else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    currentSlideIndex = (currentSlideIndex + 1) % count
                }
            }
        }
    }

    // MARK: - Header & Empty State

    private var headerRow: some View {
        HStack {
            Text("Home")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(InfuseTheme.textPrimary)

            Spacer()

            // Top-right Liquid Glass capsule pill
            HStack(spacing: 16) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(InfuseTheme.orange)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    gridColumnsCount = (gridColumnsCount == 6) ? 4 : 6
                } label: {
                    Image(systemName: gridColumnsCount == 6 ? "square.grid.2x2" : "square.grid.3x3")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    showSortSheet = true
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    Task {
                        await store.scanAllLocalSources()
                        syncSliderPoolIfNeeded(forceReshuffle: true)
                    }
                } label: {
                    Group {
                        if store.isScanning {
                            ProgressView().tint(.white).scaleEffect(0.7)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .infuseGlass(in: Capsule())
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

/// Rasterizes the 44px GPU blur once per slide so scroll darkening never re-computes Gaussian blur at 120 Hz.
private struct HomeBlurredBackdrop: View {
    let item: MediaItem
    let screenSize: CGSize

    var body: some View {
        ZStack {
            InfuseTheme.oledBlack

            ArtworkImageView(item: item, isBackdrop: true)
                .frame(width: screenSize.width * 1.20, height: screenSize.height * 1.20)
                .blur(radius: 44)
                .frame(width: screenSize.width, height: screenSize.height)
                .clipped()

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.667),
                    .init(color: .black.opacity(0.68), location: 0.84),
                    .init(color: .black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: screenSize.width, height: screenSize.height)
        .drawingGroup()
    }
}

private struct HomeWindowScreenDetector: UIViewRepresentable {
    var onUpdate: (Bool) -> Void

    func makeUIView(context: Context) -> DetectorView {
        let view = DetectorView()
        view.onUpdate = onUpdate
        return view
    }

    func updateUIView(_ uiView: DetectorView, context: Context) {
        uiView.onUpdate = onUpdate
        uiView.evaluateScreen()
    }

    final class DetectorView: UIView {
        var onUpdate: ((Bool) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            evaluateScreen()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            evaluateScreen()
        }

        func evaluateScreen() {
            guard let windowScreen = window?.windowScene?.screen,
                  let builtIn = UIScreen.screens.first else { return }
            let external = (UIScreen.screens.count > 1 && windowScreen !== builtIn)
            DispatchQueue.main.async { [weak self] in
                self?.onUpdate?(external)
            }
        }
    }
}
