import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var browseFilter: BrowseFilter = .recentlyAdded

    @State private var dragX: CGFloat? = nil
    @State private var hoveredTab: AppTab? = nil
    @State private var selectionFeedback = UISelectionFeedbackGenerator()
    @Namespace private var glassNamespace

    private let tabs: [(tab: AppTab, icon: String, label: String)] = [
        (.home, "play.fill", "Home"),
        (.search, "magnifyingglass", "Search"),
        (.files, "folder", "Files"),
        (.settings, "gearshape", "Settings"),
    ]

    private let slotWidth: CGFloat = 90
    private let slotHeight: CGFloat = 60
    private let slotSpacing: CGFloat = 10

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
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: store.selectedDetailItem?.id)
        .fullScreenCover(item: $store.activePlaybackItem) { item in
            PlayerView(
                item: item,
                onBack: { store.activePlaybackItem = nil }
            )
            .environmentObject(store)
            .environment(\.infuseGlossiness, store.settings.themeGlossiness)
        }
    }

    @ViewBuilder
    private var floatingTabBar: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: slotSpacing) {
                tabBarCore
            }
        } else {
            tabBarCore
        }
    }

    private var tabBarCore: some View {
        let totalTrackWidth = CGFloat(tabs.count) * slotWidth + CGFloat(tabs.count - 1) * slotSpacing
        let activeIdx = tabs.firstIndex(where: { $0.tab == store.activeTab }) ?? 0
        let step = slotWidth + slotSpacing
        let defaultX = CGFloat(activeIdx) * step + slotWidth / 2
        let pillX = rubberBandX(dragX, trackWidth: totalTrackWidth) ?? defaultX
        let activeHighlightTab = hoveredTab ?? store.activeTab
        let isDragging = dragX != nil

        return ZStack {
            // Native-style Liquid Glass selection lens that tracks finger smoothly and snaps with spring physics
            slidingLens(isDragging: isDragging)
                .frame(
                    width: isDragging ? slotWidth + 14 : slotWidth,
                    height: isDragging ? slotHeight + 6 : slotHeight
                )
                .offset(x: pillX - totalTrackWidth / 2)
                .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.78), value: pillX)
                .animation(.spring(response: 0.26, dampingFraction: 0.74), value: isDragging)

            HStack(spacing: slotSpacing) {
                ForEach(tabs, id: \.tab) { entry in
                    let highlighted = (activeHighlightTab == entry.tab)
                    let magnified = isDragging && hoveredTab == entry.tab
                    VStack(spacing: 3) {
                        Image(systemName: entry.icon)
                            .font(.system(size: 22, weight: highlighted ? .semibold : .regular))
                        Text(entry.label)
                            .font(.system(size: 10.5, weight: highlighted ? .semibold : .medium))
                    }
                    .foregroundStyle(highlighted ? InfuseTheme.orange : Color.white.opacity(0.86))
                    .scaleEffect(magnified ? 1.12 : 1.0)
                    .frame(width: slotWidth, height: slotHeight)
                    .contentShape(Rectangle())
                    .animation(.spring(response: 0.22, dampingFraction: 0.75), value: magnified)
                }
            }
        }
        .frame(width: totalTrackWidth, height: slotHeight)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragX == nil {
                        selectionFeedback.prepare()
                    }
                    dragX = value.location.x
                    let clamped = min(max(slotWidth / 2, value.location.x), totalTrackWidth - slotWidth / 2)
                    let idx = min(tabs.count - 1, max(0, Int(floor((clamped + slotSpacing / 2) / step))))
                    let newHovered = tabs[idx].tab
                    if hoveredTab != newHovered {
                        if hoveredTab != nil {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                        }
                        hoveredTab = newHovered
                    }
                }
                .onEnded { value in
                    let clamped = min(max(slotWidth / 2, value.location.x), totalTrackWidth - slotWidth / 2)
                    let idx = min(tabs.count - 1, max(0, Int(floor((clamped + slotSpacing / 2) / step))))
                    let target = tabs[idx].tab
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        store.activeTab = target
                        dragX = nil
                        hoveredTab = nil
                    }
                }
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .infuseGlass(in: Capsule(), interactive: true)
        .scaleEffect(isDragging ? 1.025 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.75), value: isDragging)
    }

    @ViewBuilder
    private func slidingLens(isDragging: Bool) -> some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(Color.white.opacity(isDragging ? 0.14 : 0.12))
                .glassEffect(
                    isDragging ? .clear.tint(Color.white.opacity(0.18)).interactive() : .regular.tint(Color.white.opacity(0.08)),
                    in: Capsule()
                )
                .glassEffectID("ActiveTabLens", in: glassNamespace)
                .shadow(color: Color.white.opacity(isDragging ? 0.18 : 0.0), radius: 10)
        } else {
            Capsule()
                .fill(Color.white.opacity(isDragging ? 0.24 : 0.16))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            Color.white.opacity(isDragging ? 0.45 : 0.12),
                            lineWidth: 0.9
                        )
                )
                .shadow(color: Color.white.opacity(isDragging ? 0.16 : 0.0), radius: 10)
        }
    }

    private func rubberBandX(_ rawX: CGFloat?, trackWidth: CGFloat) -> CGFloat? {
        guard let rawX else { return nil }
        let minCenter = slotWidth / 2
        let maxCenter = trackWidth - slotWidth / 2
        if rawX < minCenter {
            return minCenter - (minCenter - rawX) * 0.22
        }
        if rawX > maxCenter {
            return maxCenter + (rawX - maxCenter) * 0.22
        }
        return rawX
    }
}
