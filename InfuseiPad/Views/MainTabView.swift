import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var browseFilter: BrowseFilter = .recentlyAdded

    var body: some View {
        ZStack(alignment: .bottom) {
            InfuseTheme.oledBlack.ignoresSafeArea()

            // Active Tab Content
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

            // Floating Frosted Bottom Pill Tab Bar (exact match to Infuse 8 iPadOS)
            if store.selectedDetailItem == nil {
                floatingTabBar
                    .padding(.bottom, 18)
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
            .ignoresSafeArea()
        }
    }

    private var floatingTabBar: some View {
        HStack(spacing: 8) {
            tabButton(.home, icon: "play.fill")
            tabButton(.search, icon: "magnifyingglass")
            tabButton(.files, icon: "folder")
            tabButton(.settings, icon: "gearshape")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.45), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.55), radius: 22, y: 8)
    }

    private func tabButton(_ tab: AppTab, icon: String) -> some View {
        let isActive = (store.activeTab == tab)
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                store.activeTab = tab
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? InfuseTheme.orange : Color.white.opacity(0.85))
                .frame(width: 58, height: 40)
                .background(
                    Group {
                        if isActive {
                            Capsule().fill(Color.white.opacity(0.14))
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }
}
