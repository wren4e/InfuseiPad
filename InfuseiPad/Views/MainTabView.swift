import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var browseFilter: BrowseFilter = .recentlyAdded

    @State private var dragX: CGFloat? = nil
    @State private var hoveredTab: AppTab? = nil
    @State private var showDragTooltip: Bool = false

    private let tabs: [(tab: AppTab, icon: String, label: String)] = [
        (.home, "play.fill", "Home"),
        (.search, "magnifyingglass", "Search"),
        (.files, "folder", "Files"),
        (.settings, "gearshape", "Settings"),
    ]

    private let slotWidth: CGFloat = 87
    private let slotHeight: CGFloat = 60
    private let slotSpacing: CGFloat = 12

    var body: some View {
        ZStack(alignment: .bottom) {
            InfuseTheme.oledBlack.ignoresSafeArea()

            Group {
                switch store.activeTab {
                case .home:
                    HomeView { filter in
                        browseFilter = filter
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.activeTab = .search
                        }
                    }
                case .search:
                    SearchBrowseView(selectedFilter: $browseFilter)
                case .files:
                    FilesSourcesView()
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if store.selectedDetailItem == nil {
                floatingTabBar
                    .padding(.bottom, 22)
            }

            if let detail = store.selectedDetailItem {
                MediaDetailView(item: detail, onBack: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.selectedDetailItem = nil
                    }
                })
                .environmentObject(store)
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.selectedDetailItem?.id)
        .fullScreenCover(item: $store.activePlaybackItem) { item in
            PlayerView(
                item: item,
                onBack: { store.activePlaybackItem = nil }
            )
            .environmentObject(store)
            .environment(\.infuseGlossiness, store.settings.themeGlossiness)
        }
    }

    private var floatingTabBar: some View {
        let totalTrackWidth = CGFloat(tabs.count) * slotWidth + CGFloat(tabs.count - 1) * slotSpacing
        let activeIdx = tabs.firstIndex(where: { $0.tab == store.activeTab }) ?? 0
        let step = slotWidth + slotSpacing
        let defaultX = CGFloat(activeIdx) * step + slotWidth / 2
        let clampedDragX = dragX.map { min(max(slotWidth / 2, $0), totalTrackWidth - slotWidth / 2) }
        let pillX = clampedDragX ?? defaultX
        let activeHighlightTab = hoveredTab ?? store.activeTab
        let isDragging = dragX != nil

        return InfuseGlassContainer(spacing: slotSpacing) {
            ZStack {
                // Sliding interactive Liquid Glass lens behind icons
                Capsule()
                    .fill(isDragging ? Color.white.opacity(0.24) : Color.white.opacity(0.16))
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                Color.white.opacity(isDragging ? 0.45 : 0.0),
                                lineWidth: 1.0
                            )
                    )
                    .frame(
                        width: isDragging ? slotWidth + 10 : slotWidth,
                        height: isDragging ? slotHeight + 6 : slotHeight
                    )
                    .shadow(color: Color.white.opacity(isDragging ? 0.16 : 0.0), radius: 10)
                    .offset(x: pillX - totalTrackWidth / 2)
                    .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.78), value: pillX)
                    .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isDragging)

                HStack(spacing: slotSpacing) {
                    ForEach(tabs, id: \.tab) { entry in
                        let highlighted = (activeHighlightTab == entry.tab)
                        let scaled = isDragging && hoveredTab == entry.tab
                        Image(systemName: entry.icon)
                            .font(.system(size: 27, weight: highlighted ? .semibold : .regular))
                            .foregroundStyle(highlighted ? InfuseTheme.orange : Color.white.opacity(0.88))
                            .scaleEffect(scaled ? 1.18 : 1.0)
                            .frame(width: slotWidth, height: slotHeight)
                            .contentShape(Rectangle())
                            .animation(.spring(response: 0.22, dampingFraction: 0.75), value: scaled)
                    }
                }
            }
            .frame(width: totalTrackWidth, height: slotHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let x = value.location.x
                        dragX = x
                        if abs(value.translation.width) > 4 || abs(value.translation.height) > 4 {
                            showDragTooltip = true
                        }
                        let clamped = min(max(slotWidth / 2, x), totalTrackWidth - slotWidth / 2)
                        let idx = min(tabs.count - 1, max(0, Int(floor((clamped + slotSpacing / 2) / step))))
                        let newHovered = tabs[idx].tab
                        if hoveredTab != newHovered {
                            if hoveredTab != nil {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            hoveredTab = newHovered
                        }
                    }
                    .onEnded { value in
                        let clamped = min(max(slotWidth / 2, value.location.x), totalTrackWidth - slotWidth / 2)
                        let idx = min(tabs.count - 1, max(0, Int(floor((clamped + slotSpacing / 2) / step))))
                        let target = tabs[idx].tab
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            store.activeTab = target
                            dragX = nil
                            hoveredTab = nil
                            showDragTooltip = false
                        }
                    }
            )
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .infuseGlass(in: Capsule(), interactive: true)
            .overlay(alignment: .top) {
                // Floating Liquid Glass tab indicator while dragging across icons
                if showDragTooltip, let hovered = hoveredTab,
                   let info = tabs.first(where: { $0.tab == hovered }) {
                    HStack(spacing: 8) {
                        Image(systemName: info.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(InfuseTheme.orange)
                        Text(info.label)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .infuseGlass(in: Capsule(), interactive: true)
                    .fixedSize()
                    .offset(x: pillX - totalTrackWidth / 2, y: -48)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: showDragTooltip)
        }
    }
}
