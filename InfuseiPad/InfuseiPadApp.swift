import SwiftUI

@main
struct InfuseiPadApp: App {
    @StateObject private var store = LibraryStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if url.scheme == DimWidgetConstants.urlScheme {
                        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                        let itemId = comps?.queryItems?.first(where: { $0.name == "id" })?.value
                        let title = comps?.queryItems?.first(where: { $0.name == "title" })?.value
                        store.handleDeepLink(host: url.host, itemId: itemId, fallbackTitle: title)
                    } else {
                        Task {
                            await store.openSingleVideoFile(url, playImmediately: true)
                        }
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.refreshLocalFilesOnForeground()
                        store.scheduleWidgetSync(delayNanoseconds: 150_000_000)
                    } else if phase == .background {
                        store.scheduleWidgetSync(delayNanoseconds: 0)
                    }
                }
        }

        WindowGroup("Dim External Screen", id: "external-player") {
            ExternalPlayerWindowView()
                .preferredColorScheme(.dark)
        }
    }
}
