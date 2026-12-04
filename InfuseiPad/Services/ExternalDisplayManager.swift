import Foundation
import SwiftUI
import UIKit

@MainActor
final class ExternalDisplayManager: ObservableObject {
    static let shared = ExternalDisplayManager()

    @Published private(set) var externalDisplayConnected: Bool = false
    @Published private(set) var isExternalOutputActive: Bool = false

    weak var activeCoordinator: MPVMetalPlayerView.Coordinator?
    private weak var inlineHostVC: MPVHostContainerViewController?

    private var externalNonInteractiveScene: UIWindowScene?
    private weak var externalNonInteractiveHostVC: MPVHostContainerViewController?

    private weak var secondaryWindowScene: UIWindowScene?
    private weak var secondaryWindowHostVC: MPVHostContainerViewController?

    private init() {
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            UIScreen.didConnectNotification,
            UIScreen.didDisconnectNotification,
            UIScene.didActivateNotification,
            UIScene.didDisconnectNotification
        ]
        for name in names {
            nc.addObserver(self, selector: #selector(handleEnvironmentNotification), name: name, object: nil)
        }
        refreshConnectivityState()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleEnvironmentNotification() {
        Task { @MainActor [weak self] in
            self?.refreshConnectivityState()
            self?.reconcileDisplayHost()
        }
    }

    func refreshConnectivityState() {
        let nonInteractiveConnected = externalNonInteractiveScene != nil
        let multipleScenesOnDifferentScreens: Bool = {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let uniqueScreens = Set(scenes.map { ObjectIdentifier($0.screen) })
            return uniqueScreens.count > 1
        }()
        let multiScreens = UIScreen.screens.count > 1
        externalDisplayConnected = nonInteractiveConnected || multipleScenesOnDifferentScreens || multiScreens
    }

    func registerInlineHost(_ host: MPVHostContainerViewController, coordinator: MPVMetalPlayerView.Coordinator) {
        self.inlineHostVC = host
        self.activeCoordinator = coordinator
        refreshConnectivityState()
        reconcileDisplayHost()
    }

    func unregisterInlineHost(_ host: MPVHostContainerViewController) {
        if inlineHostVC === host {
            if let playerVC = activeCoordinator?.player {
                host.detachIfHolding(playerVC)
            }
            inlineHostVC = nil
        }
    }

    func registerExternalSceneHost(_ host: MPVHostContainerViewController, scene: UIWindowScene) {
        externalNonInteractiveScene = scene
        externalNonInteractiveHostVC = host
        refreshConnectivityState()
        reconcileDisplayHost()
    }

    func unregisterExternalScene(_ scene: UIWindowScene) {
        if externalNonInteractiveScene === scene {
            if let host = externalNonInteractiveHostVC, let playerVC = activeCoordinator?.player {
                host.detachIfHolding(playerVC)
            }
            externalNonInteractiveScene = nil
            externalNonInteractiveHostVC = nil
        }
        refreshConnectivityState()
        reconcileDisplayHost()
    }

    func registerSecondaryWindowHost(_ host: MPVHostContainerViewController, scene: UIWindowScene?) {
        secondaryWindowScene = scene
        secondaryWindowHostVC = host
        refreshConnectivityState()
        reconcileDisplayHost()
    }

    func unregisterSecondaryWindowHost(_ host: MPVHostContainerViewController) {
        if secondaryWindowHostVC === host {
            if let playerVC = activeCoordinator?.player {
                host.detachIfHolding(playerVC)
            }
            secondaryWindowHostVC = nil
            secondaryWindowScene = nil
            refreshConnectivityState()
            reconcileDisplayHost()
        }
    }

    func clearCoordinator(_ coordinator: MPVMetalPlayerView.Coordinator) {
        guard activeCoordinator === coordinator else { return }
        if let playerVC = coordinator.player {
            inlineHostVC?.detachIfHolding(playerVC)
            externalNonInteractiveHostVC?.detachIfHolding(playerVC)
            secondaryWindowHostVC?.detachIfHolding(playerVC)
        }
        activeCoordinator = nil
        isExternalOutputActive = false
    }

    func handleExternalKeyAction(_ action: PlayerKeyAction) {
        activeCoordinator?.onKeyAction?(action)
    }

    func reconcileDisplayHost() {
        guard let coordinator = activeCoordinator else {
            isExternalOutputActive = false
            return
        }

        let playerVC = coordinator.ensurePlayerController()

        // Prefer dedicated external display role if connected, otherwise use Stage Manager secondary player window
        let targetExternalHost: MPVHostContainerViewController? = {
            if let extHost = externalNonInteractiveHostVC {
                return extHost
            }
            if let secHost = secondaryWindowHostVC {
                return secHost
            }
            return nil
        }()

        if let extHost = targetExternalHost {
            inlineHostVC?.detachIfHolding(playerVC)
            extHost.attach(playerVC)
            if !isExternalOutputActive {
                isExternalOutputActive = true
            }
        } else if let inHost = inlineHostVC {
            externalNonInteractiveHostVC?.detachIfHolding(playerVC)
            secondaryWindowHostVC?.detachIfHolding(playerVC)
            inHost.attach(playerVC)
            if isExternalOutputActive {
                isExternalOutputActive = false
            }
        }
    }
}

final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let rootVC = MPVHostContainerViewController()
        window.rootViewController = rootVC
        window.backgroundColor = .black
        window.isHidden = false
        self.window = window

        Task { @MainActor in
            ExternalDisplayManager.shared.registerExternalSceneHost(rootVC, scene: windowScene)
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }
        Task { @MainActor in
            ExternalDisplayManager.shared.unregisterExternalScene(windowScene)
        }
        window = nil
    }
}

/// Interactive Stage Manager external window view (keeps pointer movement and hover across screens unlocked).
struct ExternalPlayerWindowView: View {
    @ObservedObject private var externalDisplay = ExternalDisplayManager.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ExternalSecondaryHostRepresentable()
                .ignoresSafeArea()

            if externalDisplay.activeCoordinator == nil {
                VStack(spacing: 10) {
                    Image(systemName: "tv")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.white.opacity(0.6))
                    Text("Dim External Screen")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Drag this window to your second monitor. Video will appear here automatically while controls stay on iPad.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }
                .padding(24)
            }

            PlayerKeyboardHost(shouldHoldFocus: true) { action in
                ExternalDisplayManager.shared.handleExternalKeyAction(action)
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        }
    }
}

private struct ExternalSecondaryHostRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> MPVHostContainerViewController {
        let host = MPVHostContainerViewController()
        host.onWindowSceneChange = { scene in
            Task { @MainActor in
                ExternalDisplayManager.shared.registerSecondaryWindowHost(host, scene: scene)
            }
        }
        Task { @MainActor in
            ExternalDisplayManager.shared.registerSecondaryWindowHost(host, scene: host.view.window?.windowScene)
        }
        return host
    }

    func updateUIViewController(_ uiViewController: MPVHostContainerViewController, context: Context) {
        Task { @MainActor in
            ExternalDisplayManager.shared.registerSecondaryWindowHost(uiViewController, scene: uiViewController.view.window?.windowScene)
        }
    }

    static func dismantleUIViewController(_ uiViewController: MPVHostContainerViewController, coordinator: ()) {
        ExternalDisplayManager.shared.unregisterSecondaryWindowHost(uiViewController)
    }
}
