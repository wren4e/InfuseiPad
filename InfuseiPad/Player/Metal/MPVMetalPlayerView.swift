import Foundation
import SwiftUI

struct MPVMetalPlayerView: UIViewControllerRepresentable {
    @ObservedObject var coordinator: Coordinator

    func makeUIViewController(context: Context) -> MPVMetalViewController {
        let mpv = MPVMetalViewController()
        mpv.playDelegate = coordinator
        mpv.playUrl = coordinator.playUrl
        mpv.initialStartTime = coordinator.initialStartTime
        mpv.initialSpeed = coordinator.initialSpeed
        mpv.initialSubtitleScale = coordinator.initialSubtitleScale
        mpv.initialSubtitleFont = coordinator.initialSubtitleFont
        mpv.initialSubtitleWeight = coordinator.initialSubtitleWeight
        mpv.initialSubtitleColorHex = coordinator.initialSubtitleColorHex
        mpv.initialSubtitleShadowOffset = coordinator.initialSubtitleShadowOffset
        mpv.initialSubtitleBorderSize = coordinator.initialSubtitleBorderSize
        mpv.initialSubtitlePosition = coordinator.initialSubtitlePosition
        mpv.preferredLanguages = coordinator.preferredLanguages
        mpv.hardwareDecoding = coordinator.hardwareDecoding
        mpv.onStatus = { [weak coordinator = self.coordinator] text, isError in
            coordinator?.statusText = text
            coordinator?.hasError = isError
        }

        context.coordinator.player = mpv
        return mpv
    }

    func updateUIViewController(_ uiViewController: MPVMetalViewController, context: Context) {
    }

    static func dismantleUIViewController(_ uiViewController: MPVMetalViewController, coordinator: Coordinator) {
        uiViewController.cleanup()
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

        @Published var isPaused: Bool = false
        @Published var isBuffering: Bool = false
        @Published var currentTime: Double = 0
        @Published var duration: Double = 0
        @Published var speed: Double = 1.0
        @Published var audioTracks: [MPVTrackItem] = []
        @Published var subtitleTracks: [MPVTrackItem] = []
        @Published var statusText: String = "Opening…"
        @Published var hasError: Bool = false

        func play(_ url: URL) {
            hasError = false
            statusText = "Opening…"
            player?.loadFile(url)
        }

        func togglePause() {
            player?.togglePause()
        }

        func seek(to seconds: Double) {
            currentTime = max(0, min(duration > 0 ? duration : seconds, seconds))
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
            player?.cleanup()
        }

        func propertyChange(mpv: OpaquePointer, propertyName: String, data: Any?) {
            switch propertyName {
            case MPVProperty.pause:
                if let val = data as? Bool { isPaused = val }
            case MPVProperty.pausedForCache:
                if let val = data as? Bool { isBuffering = val }
            case MPVProperty.timePos:
                if let val = data as? Double { currentTime = val }
            case MPVProperty.duration:
                if let val = data as? Double { duration = val }
            case MPVProperty.speed:
                if let val = data as? Double { speed = val }
            case MPVProperty.trackList:
                if let tuple = data as? ([MPVTrackItem], [MPVTrackItem]) {
                    audioTracks = tuple.0
                    subtitleTracks = tuple.1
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
