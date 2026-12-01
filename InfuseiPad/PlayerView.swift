import SwiftUI
import MPVKit

struct PlayerView: View {
    let url: URL
    @StateObject private var coordinator = MPVMetalPlayerView.Coordinator()
    @State private var isLoading = true

    var body: some View {
        ZStack {
            MPVMetalPlayerView(coordinator: coordinator)
                .play(url)
                .onPropertyChange { player, propertyName, propertyData in
                    if propertyName == MPVProperty.pausedForCache {
                        isLoading = (propertyData as? Bool) ?? false
                    }
                }
                .ignoresSafeArea()

            if isLoading {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.4)
            }
        }
        .background(Color.black)
    }
}
