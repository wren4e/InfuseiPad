import Foundation
import SwiftUI
import UIKit

enum PlayerKeyAction {
    case seekBackward
    case seekForward
    case volumeUp
    case volumeDown
    case togglePause
}

@MainActor
final class PlayerClock: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    var isHUDVisible: Bool = true
}

final class MPVHostContainerViewController: UIViewController {
    private weak var hostedPlayer: MPVMetalViewController?
    var onWindowSceneChange: ((UIWindowScene?) -> Void)?

    override var prefersPointerLocked: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onWindowSceneChange?(view.window?.windowScene)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let player = hostedPlayer, player.parent === self {
            player.view.frame = view.bounds
        }
    }

    func attach(_ playerVC: MPVMetalViewController) {
        if playerVC.parent === self {
            if playerVC.view.superview !== view {
                view.addSubview(playerVC.view)
            }
            playerVC.view.frame = view.bounds
            return
        }
        if let oldParent = playerVC.parent {
            playerVC.willMove(toParent: nil)
            playerVC.view.removeFromSuperview()
            playerVC.removeFromParent()
            if let oldContainer = oldParent as? MPVHostContainerViewController {
                oldContainer.hostedPlayer = nil
            }
        }
        hostedPlayer = playerVC
        addChild(playerVC)
        playerVC.view.frame = view.bounds
        playerVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(playerVC.view)
        playerVC.didMove(toParent: self)
    }

    func detachIfHolding(_ playerVC: MPVMetalViewController) {
        guard playerVC.parent === self else { return }
        playerVC.willMove(toParent: nil)
        playerVC.view.removeFromSuperview()
        playerVC.removeFromParent()
        hostedPlayer = nil
    }
}

struct MPVMetalPlayerView: UIViewControllerRepresentable {
    @ObservedObject var coordinator: Coordinator

    func makeUIViewController(context: Context) -> MPVHostContainerViewController {
        let host = MPVHostContainerViewController()
        ExternalDisplayManager.shared.registerInlineHost(host, coordinator: coordinator)
        return host
    }

    func updateUIViewController(_ uiViewController: MPVHostContainerViewController, context: Context) {
        ExternalDisplayManager.shared.registerInlineHost(uiViewController, coordinator: coordinator)
    }

    static func dismantleUIViewController(_ uiViewController: MPVHostContainerViewController, coordinator: Coordinator) {
        ExternalDisplayManager.shared.unregisterInlineHost(uiViewController)
    }

    public func makeCoordinator() -> Coordinator {
        coordinator
    }

    func play(_ url: URL, startTime: Double = 0) -> Self {
        coordinator.playUrl = url
        coordinator.initialStartTime = startTime
        return self
    }

    func onPropertyChange(_ handler: @escaping (MPVMetalViewController, String, Any?) -> Void) -> Self {
        coordinator.onPropertyChange = handler
        return self
    }

    @MainActor
    public final class Coordinator: MPVPlayerDelegate, ObservableObject {
        weak var player: MPVMetalViewController?
        private var ownedPlayerVC: MPVMetalViewController?

        /// Dedicated clock observable so 2 Hz timeline updates never trigger full PlayerView redraws.
        let clock = PlayerClock()
        var currentTime: Double = 0
        var duration: Double = 0

        var playUrl: URL?
        var initialStartTime: Double = 0
        var initialSpeed: Double = 1.0
        var initialSubtitleScale: Double = 1.0
        var initialSubtitleFont: String = "Geeza Pro"
        var initialSubtitleWeight: SubtitleWeight = .regular
        var initialSubtitleColorHex: String = "#FFFFFF"
        var initialSubtitleShadowOffset: Double = 1.5
        var initialSubtitleBorderSize: Double = 2.0
        var initialSubtitlePosition: Int = 95
        var preferredLanguages: String = "fa,en"
        var hardwareDecoding: Bool = true
        var onPropertyChange: ((MPVMetalViewController, String, Any?) -> Void)?
        var onKeyAction: ((PlayerKeyAction) -> Void)?
        var onProgressTick: ((Double) -> Void)?

        @Published var isPaused: Bool = false
        @Published var isBuffering: Bool = false
        @Published var hasStartedPlayback: Bool = false
        @Published var speed: Double = 1.0
        @Published var audioTracks: [MPVTrackItem] = []
        @Published var subtitleTracks: [MPVTrackItem] = []
        @Published var statusText: String = "Opening…"
        @Published var hasError: Bool = false
        @Published var endOfFileCount: Int = 0

        func ensurePlayerController() -> MPVMetalViewController {
            if let existing = ownedPlayerVC {
                existing.playDelegate = self
                existing.onStatus = { [weak self] text, isError in
                    self?.statusText = text
                    self?.hasError = isError
                    if text == "Playing" && !isError {
                        self?.hasStartedPlayback = true
                    }
                }
                self.player = existing
                return existing
            }
            let mpv = MPVMetalViewController()
            mpv.playDelegate = self
            mpv.playUrl = playUrl
            mpv.initialStartTime = initialStartTime
            mpv.initialSpeed = initialSpeed
            mpv.initialSubtitleScale = initialSubtitleScale
            mpv.initialSubtitleFont = initialSubtitleFont
            mpv.initialSubtitleWeight = initialSubtitleWeight
            mpv.initialSubtitleColorHex = initialSubtitleColorHex
            mpv.initialSubtitleShadowOffset = initialSubtitleShadowOffset
            mpv.initialSubtitleBorderSize = initialSubtitleBorderSize
            mpv.initialSubtitlePosition = initialSubtitlePosition
            mpv.preferredLanguages = preferredLanguages
            mpv.hardwareDecoding = hardwareDecoding
            mpv.onStatus = { [weak self] text, isError in
                self?.statusText = text
                self?.hasError = isError
                if text == "Playing" && !isError {
                    self?.hasStartedPlayback = true
                }
            }
            self.ownedPlayerVC = mpv
            self.player = mpv
            return mpv
        }

        func syncClockNow() {
            clock.currentTime = currentTime
            clock.duration = duration
        }

        func play(_ url: URL, startTime: Double = 0) {
            playUrl = url
            initialStartTime = startTime
            hasError = false
            hasStartedPlayback = false
            statusText = "Opening…"
            currentTime = 0
            clock.currentTime = 0
            isPaused = false
            ensurePlayerController().loadFile(url, startTime: startTime)
        }

        func togglePause() {
            player?.togglePause()
        }

        func seek(to seconds: Double) {
            let clamped = max(0, min(duration > 0 ? duration : seconds, seconds))
            currentTime = clamped
            clock.currentTime = clamped
            player?.seek(to: seconds)
        }

        func seekRelative(_ delta: Double) {
            player?.seekRelative(delta)
        }

        func setSpeed(_ newSpeed: Double) {
            speed = newSpeed
            player?.setSpeed(newSpeed)
        }

        func selectAudioTrack(_ id: Int) {
            player?.setAudioTrack(id)
        }

        func selectSubtitleTrack(_ id: Int) {
            player?.setSubtitleTrack(id)
        }

        func addExternalSubtitle(_ url: URL) {
            player?.addSubtitle(url: url)
        }

        func applySubtitleSettings(_ settings: AppSettings) {
            player?.applySubtitleStyle(
                scale: settings.subtitleScale,
                font: settings.subtitleFont,
                weight: settings.resolvedSubtitleWeight,
                colorHex: settings.subtitleColorHex,
                shadowOffset: settings.subtitleShadowOffset,
                borderSize: settings.subtitleBorderSize,
                position: settings.subtitlePosition
            )
        }

        func setAspectMode(_ mode: AspectRatioMode) {
            player?.setAspectMode(mode)
        }

        func setVolume(_ volume: Double) {
            player?.setVolume(volume)
        }

        func stopAndCleanup() {
            ExternalDisplayManager.shared.clearCoordinator(self)
            ownedPlayerVC?.cleanup()
            ownedPlayerVC = nil
            player = nil
            onKeyAction = nil
            onProgressTick = nil
        }

        func propertyChange(mpv: OpaquePointer, propertyName: String, data: Any?) {
            switch propertyName {
            case MPVProperty.pause:
                if let val = data as? Bool { isPaused = val }
            case MPVProperty.pausedForCache:
                if let val = data as? Bool { isBuffering = val }
            case MPVProperty.timePos:
                if let val = data as? Double {
                    currentTime = val
                    if !hasStartedPlayback && val >= 0.35 {
                        hasStartedPlayback = true
                    }
                    if clock.isHUDVisible {
                        clock.currentTime = val
                    }
                    onProgressTick?(val)
                }
            case MPVProperty.duration:
                if let val = data as? Double {
                    duration = val
                    clock.duration = val
                }
            case MPVProperty.speed:
                if let val = data as? Double { speed = val }
            case MPVProperty.trackList:
                if let tuple = data as? ([MPVTrackItem], [MPVTrackItem]) {
                    audioTracks = tuple.0
                    subtitleTracks = tuple.1
                }
            case MPVProperty.eofReached:
                if (data as? Bool) == true {
                    endOfFileCount += 1
                }
            default:
                break
            }
            if let player {
                self.onPropertyChange?(player, propertyName, data)
            }
        }
    }
}
