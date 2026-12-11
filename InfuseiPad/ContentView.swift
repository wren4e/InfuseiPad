import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var store: LibraryStore
    @ObservedObject private var externalDisplay = ExternalDisplayManager.shared
    @State private var hostWindowScene: UIWindowScene?

    private var shouldShowExternalMonitorVideoWindow: Bool {
        externalDisplay.isSceneOnExternalMonitor(hostWindowScene)
            && externalDisplay.hasBuiltInAppWindow
            && store.activePlaybackItem != nil
    }

    var body: some View {
        ZStack {
            if shouldShowExternalMonitorVideoWindow {
                ExternalPlayerWindowView()
            } else {
                MainTabView()
                    .environmentObject(store)
                    .environment(\.infuseGlossiness, store.settings.themeGlossiness)
            }

            MainWindowSceneReader { scene in
                if hostWindowScene !== scene {
                    hostWindowScene = scene
                }
                externalDisplay.registerMainAppScene(scene)
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        }
        .onChange(of: store.activePlaybackItem?.id) { oldId, newId in
            if oldId == nil, newId != nil, externalDisplay.isSceneOnExternalMonitor(hostWindowScene) {
                externalDisplay.handoffPlaybackToBuiltInScreenIfAvailable(from: hostWindowScene)
            }
        }
    }
}

private struct MainWindowSceneReader: UIViewRepresentable {
    var onScene: (UIWindowScene) -> Void

    func makeUIView(context: Context) -> SceneSpyView {
        let v = SceneSpyView()
        v.onScene = onScene
        return v
    }

    func updateUIView(_ uiView: SceneSpyView, context: Context) {
        uiView.onScene = onScene
        uiView.reportSceneIfNeeded()
    }

    final class SceneSpyView: UIView {
        var onScene: ((UIWindowScene) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportSceneIfNeeded()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            reportSceneIfNeeded()
        }

        func reportSceneIfNeeded() {
            guard let scene = window?.windowScene else { return }
            DispatchQueue.main.async { [weak self] in
                self?.onScene?(scene)
            }
        }
    }
}
