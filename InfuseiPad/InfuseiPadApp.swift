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
                    Task {
                        await store.openSingleVideoFile(url, playImmediately: true)
                    }
                }
        }
    }
}
