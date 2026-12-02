import SwiftUI

@main
struct InfuseiPadApp: App {
    @StateObject private var store = LibraryStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if url.scheme == DimWidgetConstants.urlScheme {
                        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                        if let itemId = comps?.queryItems?.first(where: { $0.name == "id" })?.value {
                            store.handleDeepLink(itemId: itemId)
                        }
                    } else {
                        Task {
                            await store.openSingleVideoFile(url, playImmediately: true)
                        }
                    }
                }
        }
    }
}
