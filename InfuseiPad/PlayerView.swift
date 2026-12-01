import SwiftUI

struct PlayerView: View {
    let url: URL
    var onBack: () -> Void = {}
    @StateObject private var coordinator = MPVMetalPlayerView.Coordinator()
    @State private var isLoading = false
    @State private var showControls = true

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
                .onTapGesture { showControls.toggle() }

            if isLoading {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.4)
            }

            if showControls {
                VStack {
                    HStack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                                .padding(12)
                                .background(.black.opacity(0.4), in: Circle())
                        }
                        Spacer()
                    }
                    .padding()
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .background(Color.black)
        .animation(.easeInOut(duration: 0.2), value: showControls)
    }
}
