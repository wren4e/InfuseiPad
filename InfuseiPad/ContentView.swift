import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        MainTabView()
            .environmentObject(store)
            .environment(\.infuseGlossiness, store.settings.themeGlossiness)
    }
}
