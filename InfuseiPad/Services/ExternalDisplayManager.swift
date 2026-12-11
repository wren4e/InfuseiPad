import Foundation
import SwiftUI
import UIKit

@MainActor
final class ExternalDisplayManager: ObservableObject {
    static let shared = ExternalDisplayManager()

    @Published private(set) var externalDisplayConnected: Bool = false
    @Published private(set) var isExternalOutputActive: Bool = false
    @Published var preferExternalPlayback: Bool = true

    weak var activeCoordinator: MPVMetalPlayerView.Coordinator?
    private weak var inlineHostVC: MPVHostContainerViewController?

    private var externalNonInteractiveScene: UIWindowScene?
    private weak var externalNonInteractiveHostVC: MPVHostContainerViewController?

    private weak var secondaryWindowScene: UIWindowScene?
    private weak var secondaryWindowHostVC: MPVHostContainerViewController?

    // Connected interactive app scenes (persistentIdentifier -> scene) excluding dedicated external-player host windows
    private var mainAppScenes: [String: UIWindowScene] = [:]
    private var externalPlayerSessionIDs: Set<String> = []

    private init() {
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            UIScreen.didConnectNotification,
            UIScreen.didDisconnectNotification,
            UIScene.didActivateNotification,
            UIScene.didDisconnectNotification
        ]
        for name in names {
            nc.addObserver(self, selector: #selector(handleEnvironmentNotification(_:)), name: name, object: nil)
        }
        refreshConnectivityState()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleEnvironmentNotification(_ note: Notification) {
        if note.name == UIScene.didDisconnectNotification,
           let scene = note.object as? UIWindowScene {
            let sid = scene.session.persistentIdentifier
            Task { @MainActor [weak self] in
                self?.mainAppScenes.removeValue(forKey: sid)
                self?.externalPlayerSessionIDs.remove(sid)
                self?.refreshConnectivityState()
                self?.reconcileDisplayHost()
            }
            return
        }
        Task { @MainActor [weak self] in
            self?.refreshConnectivityState()
            self?.reconcileDisplayHost()
        }
    }

    var builtInScreen: UIScreen? {
        UIScreen.screens.first
    }

    func isSceneOnExternalMonitor(_ scene: UIWindowScene?) -> Bool {
        guard let scene, let builtIn = builtInScreen else { return false }
        return UIScreen.screens.count > 1 && scene.screen !== builtIn
    }

    var hasBuiltInAppWindow: Bool {
        guard let builtIn = builtInScreen else { return false }
        for (sid, scene) in mainAppScenes where !externalPlayerSessionIDs.contains(sid) {
            if scene.screen === builtIn {
                return true
            }
        }
        for rawScene in UIApplication.shared.connectedScenes {
            guard let ws = rawScene as? UIWindowScene,
                  ws.session.role == .windowApplication,
                  !externalPlayerSessionIDs.contains(ws.session.persistentIdentifier),
                  ws.screen === builtIn else { continue }
            return true
        }
        return false
    }

    func registerMainAppScene(_ scene: UIWindowScene?) {
        guard let scene else { return }
        let sid = scene.session.persistentIdentifier
        guard !externalPlayerSessionIDs.contains(sid) else { return }
        mainAppScenes[sid] = scene
        refreshConnectivityState()
    }

    /// When playback is triggered from an app window sitting on an external monitor in Stage Manager,
    /// activates any available built-in iPad window so controls move to iPad while video stays on monitor.
    func handoffPlaybackToBuiltInScreenIfAvailable(from originScene: UIWindowScene?) {
        guard isSceneOnExternalMonitor(originScene) else { return }
        preferExternalPlayback = true

        guard let builtIn = builtInScreen else { return }

        if let builtInScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: {
                $0.session.role == .windowApplication &&
                !externalPlayerSessionIDs.contains($0.session.persistentIdentifier) &&
                $0.screen === builtIn &&
                $0 !== originScene
            }) {
            UIApplication.shared.requestSceneSessionActivation(builtInScene.session, userActivity: nil, options: nil)
            return
        }

        // Also check sleeping app sessions on iPadOS openSessions that aren't the external monitor scene
        if let sleepingSession = UIApplication.shared.openSessions.first(where: { session in
            guard session.role == .windowApplication,
                  !externalPlayerSessionIDs.contains(session.persistentIdentifier),
                  session.persistentIdentifier != originScene?.session.persistentIdentifier else {
                return false
            }
            if let ws = session.scene as? UIWindowScene {
                return ws.screen === builtIn
            }
            return true
        }) {
            UIApplication.shared.requestSceneSessionActivation(sleepingSession, userActivity: nil, options: nil)
        }
    }

    func setPreferExternalPlayback(_ enabled: Bool) {
        preferExternalPlayback = enabled
        reconcileDisplayHost()
    }

    func toggleExternalPlayback() {
        preferExternalPlayback.toggle()
        reconcileDisplayHost()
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
        if let sid = scene?.session.persistentIdentifier {
            externalPlayerSessionIDs.insert(sid)
            mainAppScenes.removeValue(forKey: sid)
        }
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

        let targetExternalHost: MPVHostContainerViewController? = preferExternalPlayback ? {
            if let extHost = externalNonInteractiveHostVC {
                return extHost
            }
            if let secHost = secondaryWindowHostVC {
                return secHost
            }
            return nil
        }() : nil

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

            if externalDisplay.activeCoordinator == nil || !externalDisplay.preferExternalPlayback {
                VStack(spacing: 10) {
                    Image(systemName: externalDisplay.preferExternalPlayback ? "tv" : "ipad.landscape")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(externalDisplay.preferExternalPlayback ? "Dim External Screen" : "Playing on iPad")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(externalDisplay.preferExternalPlayback
                         ? "Video appears here automatically while playback controls stay on iPad."
                         : "Monitor output is switched off from the playback bar.")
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
