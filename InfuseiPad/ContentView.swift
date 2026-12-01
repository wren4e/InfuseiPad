import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var showPicker = false
    @State private var selectedURL: URL?
    @State private var isLoading = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let url = selectedURL {
                PlayerView(url: url)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 24) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 72))
                        .foregroundStyle(.white.opacity(0.8))
                    Text("InfuseiPad")
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                    Text("Tap to open a video file")
                        .foregroundStyle(.white.opacity(0.6))
                    Button {
                        showPicker = true
                    } label: {
                        Label("Open Video", systemImage: "folder")
                            .font(.headline)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .background(.white.opacity(0.15), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.movie, .video, .item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    isLoading = true
                    // Security-scoped access for Files-picked URLs
                    _ = url.startAccessingSecurityScopedResource()
                    selectedURL = url
                    isLoading = false
                }
            case .failure(let error):
                print("File picker error: \(error)")
            }
        }
        .overlay {
            if isLoading { ProgressView().tint(.white) }
        }
    }
}
