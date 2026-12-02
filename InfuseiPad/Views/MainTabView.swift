import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var browseFilter: BrowseFilter = .recentlyAdded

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
            .ignoresSafeArea()
        }
    }

    private var floatingTabBar: some View {
        InfuseGlassContainer(spacing: 12) {
            HStack(spacing: 12) {
                tabButton(.home, icon: "play.fill")
                tabButton(.search, icon: "magnifyingglass")
                tabButton(.files, icon: "folder")
                tabButton(.settings, icon: "gearshape")
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .infuseGlass(in: Capsule(), interactive: true)
        }
    }

    private func tabButton(_ tab: AppTab, icon: String) -> some View {
        let isActive = (store.activeTab == tab)
        return Button {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                store.activeTab = tab
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 27, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? InfuseTheme.orange : Color.white.opacity(0.88))
                .frame(width: 87, height: 60)
                .background(
                    Group {
                        if isActive {
                            Capsule().fill(Color.white.opacity(0.16))
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }
}
