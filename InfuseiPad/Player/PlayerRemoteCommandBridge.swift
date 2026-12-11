import AVFoundation
import Foundation
import MediaPlayer

/// Configures the playback audio session and integrates Now Playing / Lock Screen / keyboard media key commands.
@MainActor
final class PlayerRemoteCommandBridge {
    static let shared = PlayerRemoteCommandBridge()

    private weak var activeCoordinator: MPVMetalPlayerView.Coordinator?
    private var seekSeconds: Double = 15
    private var isConfigured = false

    private init() {}

    func attach(coordinator: MPVMetalPlayerView.Coordinator, title: String, subtitle: String?, seekStepSeconds: Int) {
        activeCoordinator = coordinator
        seekSeconds = Double(max(1, seekStepSeconds))
        configureAudioSessionAndCommandsIfNeeded()
        updateSkipIntervals(seekSeconds)
        updateNowPlaying(title: title, subtitle: subtitle, duration: coordinator.duration, elapsed: coordinator.currentTime, isPaused: coordinator.isPaused)
    }

    func updateNowPlaying(title: String, subtitle: String?, duration: Double, elapsed: Double, isPaused: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, elapsed),
            MPNowPlayingInfoPropertyPlaybackRate: isPaused ? 0.0 : 1.0
        ]
        if let subtitle, !subtitle.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = subtitle
        }
        if duration > 0 && duration.isFinite {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func detach(coordinator: MPVMetalPlayerView.Coordinator) {
        guard activeCoordinator === coordinator else { return }
        activeCoordinator = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func configureAudioSessionAndCommandsIfNeeded() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
            try session.setActive(true)
        } catch {
            print("[audio] AVAudioSession setup warning: \(error.localizedDescription)")
        }

        guard !isConfigured else { return }
        isConfigured = true

        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let coord = self?.activeCoordinator else { return }
                if coord.isPaused { coord.togglePause() }
            }
            return .success
        }

        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let coord = self?.activeCoordinator else { return }
                if !coord.isPaused { coord.togglePause() }
            }
            return .success
        }

        cc.togglePlayPauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.activeCoordinator?.onKeyAction?(.togglePause)
            }
            return .success
        }

        cc.skipForwardCommand.isEnabled = true
        cc.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.activeCoordinator?.onKeyAction?(.seekForward)
            }
            return .success
        }

        cc.skipBackwardCommand.isEnabled = true
        cc.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.activeCoordinator?.onKeyAction?(.seekBackward)
            }
            return .success
        }

        cc.changePlaybackPositionCommand.isEnabled = true
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor [weak self] in
                self?.activeCoordinator?.seek(to: posEvent.positionTime)
            }
            return .success
        }
    }

    private func updateSkipIntervals(_ sec: Double) {
        let cc = MPRemoteCommandCenter.shared()
        cc.skipForwardCommand.preferredIntervals = [NSNumber(value: sec)]
        cc.skipBackwardCommand.preferredIntervals = [NSNumber(value: sec)]
    }
}
