import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PlayerView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var externalDisplay = ExternalDisplayManager.shared

    let item: MediaItem
    var onBack: () -> Void

    @StateObject private var coordinator = MPVMetalPlayerView.Coordinator()
    @State private var currentItem: MediaItem

    enum ActivePopover {
        case audio, subtitles, info, episodes
    }

    @State private var showControls = true
    @State private var activePopover: ActivePopover?
    @State private var aspectMode: AspectRatioMode = .fit
    @State private var showSubImporter = false
    @State private var selectedEpisodeSeason: Int?
    @State private var isScreenLocked = false
    @State private var showUnlockButton = false
    @State private var unlockHideWorkItem: DispatchWorkItem?

    // Seeking & Gesture state
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var gestureOverlayText: String?
    @State private var gestureOverlayIcon: String?
    @State private var flashToken: Int = 0
    @State private var dragStartTime: Double = 0
    @State private var dragKind: DragKind = .none
    @State private var currentVolume: Double = 100
    @State private var startBrightness: Double = 0.6
    @State private var hideWorkItem: DispatchWorkItem?
    @State private var externalDimWorkItem: DispatchWorkItem?
    @State private var externalBackdropExpiryWorkItem: DispatchWorkItem?
    @State private var isExternalBrightnessDimmed = false
    @State private var isExternalBackdropExpired = false
    @State private var savedPreDimBrightness: CGFloat?
    @State private var iPadHostScreen: UIScreen?
    @State private var lastSavedAt: Date = .distantPast

    enum DragKind { case none, horizontalSeek, brightness, volume }

    init(item: MediaItem, onBack: @escaping () -> Void) {
        self.item = item
        self.onBack = onBack
        _currentItem = State(initialValue: item)
    }

    private var effectiveTime: Double {
        isScrubbing ? scrubTime : coordinator.currentTime
    }

    private var effectiveDuration: Double {
        coordinator.duration > 0 ? coordinator.duration : currentItem.duration
    }

    private var seriesEpisodes: [MediaItem] {
        store.episodesForSeries(of: currentItem)
    }

    private var externalArtworkItem: MediaItem {
        if currentItem.backdropURLString != nil || currentItem.backdropPath != nil {
            return currentItem
        }
        return seriesEpisodes.first(where: { $0.backdropURLString != nil })
            ?? seriesEpisodes.first(where: { $0.backdropPath != nil })
            ?? seriesEpisodes.first(where: { $0.episodeStillURLString != nil })
            ?? currentItem
    }

    var body: some View {
        ZStack {
            // Fixed full-screen layer insulated from status-bar / safe-area changes so toggling HUD never shifts or resizes external artwork
            GeometryReader { fullGeo in
                ZStack {
                    Color.black

                    if externalDisplay.isExternalOutputActive {
                        ZStack {
                            ArtworkImageView(item: externalArtworkItem, isBackdrop: true)
                                .frame(width: fullGeo.size.width, height: fullGeo.size.height)
                                .clipped()

                            Color.black.opacity(0.50)
                        }
                        .opacity(isExternalBackdropExpired ? 0.0 : 1.0)
                    }
                }
                .frame(width: fullGeo.size.width, height: fullGeo.size.height)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            PlayerHostScreenObserver { screen in
                if iPadHostScreen !== screen {
                    iPadHostScreen = screen
                }
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)

            GeometryReader { geo in
                ZStack {
                    if let url = currentItem.playbackURL {
                        MPVMetalPlayerView(coordinator: configureCoordinator(url: url))
                            .ignoresSafeArea()
                            .opacity(externalDisplay.isExternalOutputActive ? 0.0 : 1.0)
                            .allowsHitTesting(!externalDisplay.isExternalOutputActive)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.largeTitle)
                                .foregroundStyle(InfuseTheme.orange)
                            Text("Unable to open media URL")
                                .foregroundStyle(.white)
                            Button("Close", action: exitPlayer)
                                .foregroundStyle(InfuseTheme.orange)
                        }
                    }

                    // Hardware Keyboard Shortcut Host (Bluetooth, Smart Connector, USB)
                    PlayerKeyboardHost(shouldHoldFocus: !showSubImporter) { action in
                        handleKeyAction(action)
                    }
                    .frame(width: 1, height: 1)
                    .allowsHitTesting(false)

                    // Gesture capture layer
                    Color.clear
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { location in
                            guard !isScreenLocked else {
                                revealUnlockChipTemporarily()
                                return
                            }
                            recordTouchInteraction()
                            let step = Double(store.settings.seekIntervalSeconds)
                            if location.x < geo.size.width * 0.45 {
                                coordinator.seekRelative(-step)
                                flashOverlay(icon: "gobackward.\(Int(step))", text: "-\(Int(step))s")
                            } else if location.x > geo.size.width * 0.55 {
                                coordinator.seekRelative(step)
                                flashOverlay(icon: "goforward.\(Int(step))", text: "+\(Int(step))s")
                            }
                        }
                        .onTapGesture(count: 1) {
                            if isScreenLocked {
                                revealUnlockChipTemporarily()
                                return
                            }
                            let wasDimmed = isExternalBrightnessDimmed
                            recordTouchInteraction()
                            if wasDimmed {
                                showControls = true
                                return
                            }
                            if activePopover != nil {
                                activePopover = nil
                            } else {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showControls.toggle()
                                }
                                if showControls { scheduleAutoHide() }
                            }
                        }
                        .gesture(playerDragGesture(size: geo.size))

                    if coordinator.isBuffering {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.4)
                    }

                    // Visible playback diagnostics (never fail silently again)
                    if coordinator.hasError {
                        VStack(spacing: 14) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(InfuseTheme.orange)
                            Text("Playback problem")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                            Text(coordinator.statusText)
                                .font(.system(size: 13))
                                .foregroundStyle(Color.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 420)
                            HStack(spacing: 12) {
                                Button("Retry") {
                                    if let url = currentItem.playbackURL {
                                        coordinator.play(url, startTime: currentItem.watchedSeconds)
                                    }
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 9)
                                .background(InfuseTheme.orange, in: Capsule())

                                Button("Close", action: exitPlayer)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 9)
                                    .infuseGlass(in: Capsule())
                            }
                        }
                        .padding(24)
                        .infuseGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    } else if !coordinator.hasStartedPlayback && !coordinator.isPaused {
                        VStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text(coordinator.statusText)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .infuseGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .offset(y: -60)
                    }

                    // Liquid Glass Transient Gesture / Keyboard Feedback Pill
                    if let text = gestureOverlayText, let icon = gestureOverlayIcon {
                        HStack(spacing: 10) {
                            Image(systemName: icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(InfuseTheme.orange)
                            Text(text)
                                .font(.system(size: 16, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .infuseGlass(in: Capsule())
                    }

                    // Liquid Glass Controls HUD
                    if showControls && !isScreenLocked {
                        controlsOverlay(width: geo.size.width)
                            .transition(.opacity)
                    }

                    // Minimal unlock button when in-app Screen Lock is engaged
                    if isScreenLocked && showUnlockButton {
                        VStack {
                            Spacer()
                            Button {
                                unlockScreen()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "lock.open.fill")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(InfuseTheme.orange)
                                    Text("Unlock Screen")
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .infuseGlass(in: Capsule(), interactive: true)
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, 34)
                        }
                        .transition(.opacity)
                    }
                }
            }
        }
        .statusBarHidden(externalDisplay.isExternalOutputActive ? true : (!showControls || isScreenLocked))
        .infuseBackSwipe(isEnabled: !isScreenLocked, edgeThreshold: 36) {
            exitPlayer()
        }
        .onAppear {
            selectedEpisodeSeason = currentItem.season
            coordinator.clock.isHUDVisible = showControls && !isScreenLocked
            coordinator.syncClockNow()
            syncRemoteNowPlaying()
            scheduleAutoHide()
            startExternalBackdropExpiryTimerIfNeeded()
            scheduleExternalDimIfNeeded()
            updateIdleTimer()
        }
        .onChange(of: showControls) { _, visible in
            coordinator.clock.isHUDVisible = visible && !isScreenLocked
            if visible && !isScreenLocked {
                coordinator.syncClockNow()
            }
        }
        .onChange(of: coordinator.isPaused) { _, paused in
            updateIdleTimer()
            syncRemoteNowPlaying()
            if paused {
                restoreBrightnessFromDim()
                externalDimWorkItem?.cancel()
            } else {
                scheduleExternalDimIfNeeded()
            }
            if paused && coordinator.currentTime > 2 {
                lastSavedAt = Date()
                store.updateProgress(itemId: currentItem.id, position: coordinator.currentTime, duration: effectiveDuration, syncWidget: true)
            }
        }
        .onChange(of: coordinator.duration) { _, _ in
            syncRemoteNowPlaying()
        }
        .onChange(of: coordinator.hasError) { _, _ in
            updateIdleTimer()
        }
        .onChange(of: coordinator.endOfFileCount) { _, _ in
            handleEpisodeEOF()
        }
        .onChange(of: externalDisplay.isExternalOutputActive) { _, isExt in
            if isExt {
                if !isScreenLocked { showControls = true }
                hideWorkItem?.cancel()
                startExternalBackdropExpiryTimerIfNeeded()
                scheduleExternalDimIfNeeded()
            } else {
                externalDimWorkItem?.cancel()
                restoreBrightnessFromDim()
                scheduleAutoHide()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                updateIdleTimer()
                startExternalBackdropExpiryTimerIfNeeded()
                scheduleExternalDimIfNeeded()
            } else {
                UIApplication.shared.isIdleTimerDisabled = false
                externalDimWorkItem?.cancel()
                restoreBrightnessFromDim()
            }
        }
        .onChange(of: store.settings) { _, updated in
            coordinator.applySubtitleSettings(updated)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideWorkItem?.cancel()
            unlockHideWorkItem?.cancel()
            externalDimWorkItem?.cancel()
            externalBackdropExpiryWorkItem?.cancel()
            externalBackdropExpiryWorkItem = nil
            restoreBrightnessFromDim()
            PlayerRemoteCommandBridge.shared.detach(coordinator: coordinator)
            if coordinator.currentTime > 2 {
                store.updateProgress(itemId: currentItem.id, position: coordinator.currentTime, duration: effectiveDuration, syncWidget: true)
            }
            coordinator.stopAndCleanup()
        }
        .fileImporter(
            isPresented: $showSubImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                coordinator.addExternalSubtitle(url)
                flashOverlay(icon: "captions.bubble.fill", text: "Subtitle Added")
            }
        }
    }

    private func configureCoordinator(url: URL) -> MPVMetalPlayerView.Coordinator {
        if coordinator.playUrl == nil {
            coordinator.playUrl = url
            coordinator.initialStartTime = store.settings.autoResume && currentItem.isInProgress ? currentItem.watchedSeconds : 0
            coordinator.initialSpeed = store.settings.defaultSpeed
            coordinator.initialSubtitleScale = store.settings.subtitleScale
            coordinator.initialSubtitleFont = store.settings.subtitleFont
            coordinator.initialSubtitleWeight = store.settings.resolvedSubtitleWeight
            coordinator.initialSubtitleColorHex = store.settings.subtitleColorHex
            coordinator.initialSubtitleShadowOffset = store.settings.subtitleShadowOffset
            coordinator.initialSubtitleBorderSize = store.settings.subtitleBorderSize
            coordinator.initialSubtitlePosition = store.settings.subtitlePosition
            coordinator.preferredLanguages = store.settings.preferredLanguage
            coordinator.hardwareDecoding = store.settings.hardwareDecoding
        }
        coordinator.onKeyAction = { action in
            handleKeyAction(action)
        }
        coordinator.onProgressTick = { newPos in
            if Date().timeIntervalSince(lastSavedAt) >= 25.0 && newPos > 2 {
                lastSavedAt = Date()
                store.updateProgress(itemId: currentItem.id, position: newPos, duration: effectiveDuration, syncWidget: false)
            }
        }
        return coordinator
    }

    // MARK: - Episode Switching & Auto-Advance
    private func handleEpisodeEOF() {
        let dur = max(effectiveDuration, effectiveTime)
        if dur > 2 {
            store.updateProgress(itemId: currentItem.id, position: dur, duration: dur, syncWidget: true)
        }
        if let nextEp = store.nextEpisode(after: currentItem) {
            switchToItem(nextEp, isAutoAdvance: true)
        }
    }

    private func switchToItem(_ next: MediaItem, isAutoAdvance: Bool) {
        if !isAutoAdvance && coordinator.currentTime > 2 {
            store.updateProgress(itemId: currentItem.id, position: coordinator.currentTime, duration: effectiveDuration, syncWidget: true)
        }
        guard let nextURL = next.playbackURL else {
            flashOverlay(icon: "exclamationmark.triangle.fill", text: "Missing Episode URL")
            return
        }

        store.preparePlaybackAccess(for: next)
        currentItem = next
        if store.selectedDetailItem != nil {
            store.selectedDetailItem = next
        }
        selectedEpisodeSeason = next.season
        lastSavedAt = Date()
        activePopover = nil

        let startTime = (!isAutoAdvance && store.settings.autoResume && next.isInProgress) ? next.watchedSeconds : 0
        coordinator.play(nextURL, startTime: startTime)
        syncRemoteNowPlaying()
        updateIdleTimer()

        if isAutoAdvance {
            let label = (next.season != nil && next.episode != nil)
                ? "Up Next: S\(next.season!) · E\(next.episode!)"
                : "Up Next: \(next.title)"
            flashOverlay(icon: "forward.end.fill", text: label)
        } else {
            scheduleAutoHide()
        }
    }

    // MARK: - Hardware Keyboard Actions
    private func handleKeyAction(_ action: PlayerKeyAction) {
        // Keyboard shortcuts work even during touch lock and 2-minute blackout without waking the backdrop image
        scheduleExternalDimIfNeeded()
        switch action {
        case .seekBackward:
            let step = Double(max(1, store.settings.keyboardSeekSeconds))
            coordinator.seekRelative(-step)
            flashOverlay(icon: "gobackward", text: "-\(Int(step))s")
        case .seekForward:
            let step = Double(max(1, store.settings.keyboardSeekSeconds))
            coordinator.seekRelative(step)
            flashOverlay(icon: "goforward", text: "+\(Int(step))s")
        case .volumeUp:
            let target = min(150.0, currentVolume + 5.0)
            currentVolume = target
            coordinator.setVolume(target)
            flashOverlay(icon: "speaker.wave.2.fill", text: "\(Int(target))%")
        case .volumeDown:
            let target = max(0.0, currentVolume - 5.0)
            currentVolume = target
            coordinator.setVolume(target)
            flashOverlay(icon: target < 1 ? "speaker.slash.fill" : "speaker.wave.2.fill", text: "\(Int(target))%")
        case .togglePause:
            let willPlay = coordinator.isPaused
            coordinator.togglePause()
            flashOverlay(icon: willPlay ? "play.fill" : "pause.fill", text: willPlay ? "Play" : "Pause")
        }
        syncRemoteNowPlaying()
        if showControls && !isScreenLocked {
            scheduleAutoHide()
        }
    }

    // MARK: - Controls Overlay
    private func controlsOverlay(width: CGFloat) -> some View {
        ZStack {
            VStack {
                LinearGradient(colors: [Color.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 110)
                Spacer()
                LinearGradient(colors: [.clear, Color.black.opacity(0.68)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 230)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            InfuseGlassContainer(spacing: 14) {
                VStack(spacing: 0) {
                    topBar
                    Spacer()

                    if let pop = activePopover {
                        HStack {
                            Spacer()
                            popoverCard(for: pop)
                                .padding(.trailing, 28)
                                .padding(.bottom, 12)
                        }
                    }

                    bottomHUD(width: width)
                }
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 14) {
            InfuseBackButton(action: exitPlayer)

            Spacer()

            HStack(spacing: 10) {
                if externalDisplay.externalDisplayConnected {
                    Button {
                        recordTouchInteraction()
                        toggleExternalMonitorOutput()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: externalDisplay.isExternalOutputActive ? "tv.fill" : "ipad.landscape")
                                .foregroundStyle(externalDisplay.isExternalOutputActive ? InfuseTheme.orange : .white)
                            Text(externalDisplay.isExternalOutputActive ? "Monitor On" : "On iPad")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .infuseGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                        Button {
                            coordinator.setSpeed(rate)
                        } label: {
                            HStack {
                                Text(String(format: "%.2g×", rate))
                                if abs(coordinator.speed - rate) < 0.01 {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(String(format: "%.2g×", coordinator.speed))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .infuseGlass(in: Capsule(), interactive: true)
                }

                Button {
                    let all = AspectRatioMode.allCases
                    let idx = all.firstIndex(of: aspectMode) ?? 0
                    aspectMode = all[(idx + 1) % all.count]
                    coordinator.setAspectMode(aspectMode)
                    flashOverlay(icon: "aspectratio", text: aspectMode.rawValue)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "aspectratio")
                        Text(aspectMode.rawValue)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .infuseGlass(in: Capsule(), interactive: true)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
    }

    private func bottomHUD(width: CGFloat) -> some View {
        let hudWidth = max(240, width - 56)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentItem.seriesTitle ?? currentItem.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if currentItem.mediaType == .episode || currentItem.resolutionBadge != nil {
                        Text(currentItem.subtitleLine)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.76))
                            .lineLimit(1)
                    }
                }

                Spacer()

                HStack(spacing: 10) {
                    if externalDisplay.isExternalOutputActive {
                        ExternalBatteryStatusPill()
                    }
                    if externalDisplay.externalDisplayConnected {
                        Button {
                            recordTouchInteraction()
                            toggleExternalMonitorOutput()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: externalDisplay.isExternalOutputActive ? "tv.fill" : "ipad.landscape")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text(externalDisplay.isExternalOutputActive ? "Monitor" : "iPad")
                                    .font(.system(size: 12.5, weight: .bold))
                            }
                            .foregroundStyle(externalDisplay.isExternalOutputActive ? .black : .white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .infuseGlass(
                                in: Capsule(),
                                interactive: true,
                                tint: externalDisplay.isExternalOutputActive ? InfuseTheme.orange : nil
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    hudCircleIcon("lock.open.fill", active: isScreenLocked) {
                        recordTouchInteraction()
                        lockScreen()
                    }
                    hudCircleIcon("captions.bubble.fill", active: activePopover == .subtitles) {
                        recordTouchInteraction()
                        togglePopover(.subtitles)
                    }
                    hudCircleIcon("waveform", active: activePopover == .audio) {
                        recordTouchInteraction()
                        togglePopover(.audio)
                    }
                    hudCircleIcon("info.circle", active: activePopover == .info) {
                        recordTouchInteraction()
                        togglePopover(.info)
                    }
                    hudCircleIcon("list.bullet", active: activePopover == .episodes) {
                        recordTouchInteraction()
                        selectedEpisodeSeason = currentItem.season
                        togglePopover(.episodes)
                    }
                }
            }

            PlayerTimelineView(
                clock: coordinator.clock,
                isScrubbing: $isScrubbing,
                scrubTime: $scrubTime,
                fallbackDuration: currentItem.duration,
                totalWidth: max(180, hudWidth - 40),
                onScrubChanged: {
                    recordTouchInteraction()
                    hideWorkItem?.cancel()
                },
                onSeek: { target in
                    recordTouchInteraction()
                    coordinator.seek(to: target)
                    scheduleAutoHide()
                }
            )

            HStack(spacing: 34) {
                Spacer()
                Button {
                    recordTouchInteraction()
                    let step = Double(store.settings.seekIntervalSeconds)
                    coordinator.seekRelative(-step)
                    scheduleAutoHide()
                } label: {
                    Image(systemName: "gobackward.\(store.settings.seekIntervalSeconds)")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }

                Button {
                    recordTouchInteraction()
                    coordinator.togglePause()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: coordinator.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 44)
                }

                Button {
                    recordTouchInteraction()
                    let step = Double(store.settings.seekIntervalSeconds)
                    coordinator.seekRelative(step)
                    scheduleAutoHide()
                } label: {
                    Image(systemName: "goforward.\(store.settings.seekIntervalSeconds)")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .infuseGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 28)
        .padding(.bottom, 22)
    }

    // MARK: - Liquid Glass Popover (Audio / Subtitles / Info / Episodes)
    private func popoverCard(for pop: ActivePopover) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch pop {
            case .audio:
                Text("AUDIO TRACKS")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                if coordinator.audioTracks.isEmpty {
                    Text("Default Audio")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                } else {
                    ForEach(coordinator.audioTracks) { track in
                        popoverTrackRow(title: track.displayName, selected: track.isSelected) {
                            coordinator.selectAudioTrack(track.id)
                        }
                    }
                }

            case .subtitles:
                Text("SUBTITLES")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                let noneSelected = !coordinator.subtitleTracks.contains(where: { $0.isSelected })
                popoverTrackRow(title: "Off", selected: noneSelected) {
                    coordinator.selectSubtitleTrack(0)
                }

                ForEach(coordinator.subtitleTracks) { track in
                    popoverTrackRow(title: track.displayName, selected: track.isSelected) {
                        coordinator.selectSubtitleTrack(track.id)
                    }
                }

                Divider().background(Color.white.opacity(0.16)).padding(.horizontal, 10)

                // Quick Size & Position Controls
                VStack(spacing: 8) {
                    HStack {
                        Text("Size")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer()
                        Button("-") {
                            store.settings.subtitleScale = max(0.5, (store.settings.subtitleScale - 0.1).rounded(to: 1))
                            store.saveSettings()
                        }
                        .frame(width: 28, height: 24)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        Text(String(format: "%.1f×", store.settings.subtitleScale))
                            .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                            .frame(width: 40)
                        Button("+") {
                            store.settings.subtitleScale = min(2.5, (store.settings.subtitleScale + 0.1).rounded(to: 1))
                            store.saveSettings()
                        }
                        .frame(width: 28, height: 24)
                        .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .foregroundStyle(.white)

                    HStack {
                        Text("Position")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer()
                        Button("↑") {
                            store.settings.subtitlePosition = max(50, store.settings.subtitlePosition - 3)
                            store.saveSettings()
                        }
                        .frame(width: 28, height: 24)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        Text("\(store.settings.subtitlePosition)%")
                            .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                            .frame(width: 40)
                        Button("↓") {
                            store.settings.subtitlePosition = min(100, store.settings.subtitlePosition + 3)
                            store.saveSettings()
                        }
                        .frame(width: 28, height: 24)
                        .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .foregroundStyle(.white)

                    HStack {
                        Text("Weight")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                        Spacer()
                        let weights = SubtitleWeight.allCases
                        let currentIdx = weights.firstIndex(of: store.settings.resolvedSubtitleWeight) ?? 1
                        Button("-") {
                            let prev = weights[max(0, currentIdx - 1)]
                            store.settings.subtitleWeight = prev.rawValue
                            store.saveSettings()
                        }
                        .frame(width: 28, height: 24)
                        .background(Color.white.opacity(0.14), in: Capsule())
                        Text(store.settings.resolvedSubtitleWeight.rawValue)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(InfuseTheme.orange)
                            .frame(width: 68)
                        Button("+") {
                            let next = weights[min(weights.count - 1, currentIdx + 1)]
                            store.settings.subtitleWeight = next.rawValue
                            store.saveSettings()
                        }
                        .frame(width: 28, height: 24)
                        .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)

                Divider().background(Color.white.opacity(0.16)).padding(.horizontal, 10)

                Button {
                    showSubImporter = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(InfuseTheme.orange)
                        Text("Load External Subtitle (.srt / .ass)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.plain)

            case .info:
                Text("MEDIA INFO")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                VStack(alignment: .leading, spacing: 6) {
                    Text(currentItem.originalFilename)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text("Size: \(currentItem.formattedFileSize)  ·  \(currentItem.resolutionBadge ?? "Video")  \(currentItem.codecBadge ?? "")")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.75))
                    Text("Engine: libmpv + MoltenVK Metal (\(store.settings.hardwareDecoding ? "VideoToolbox HW" : "Software"))")
                        .font(.system(size: 12))
                        .foregroundStyle(InfuseTheme.orange)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            case .episodes:
                episodesPopoverContent
            }
        }
        .padding(.bottom, 6)
        .frame(width: pop == .episodes ? 380 : 330)
        .infuseGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private var episodesPopoverContent: some View {
        let allEps = seriesEpisodes
        let seasons = Array(Set(allEps.compactMap { $0.season })).sorted()
        let activeSeason = selectedEpisodeSeason ?? currentItem.season ?? seasons.first ?? 1
        let visibleEps = seasons.count > 1 ? allEps.filter { ($0.season ?? 1) == activeSeason } : allEps

        Text(currentItem.seriesTitle ?? "EPISODES")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.white.opacity(0.62))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.top, 10)

        if allEps.isEmpty {
            Text("No episodes for this movie.")
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
        } else {
            if seasons.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(seasons, id: \.self) { s in
                            let selected = (s == activeSeason)
                            Button {
                                selectedEpisodeSeason = s
                            } label: {
                                Text("Season \(s)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(selected ? .black : .white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(selected ? Color.white : Color.white.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.bottom, 2)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 4) {
                        ForEach(visibleEps) { ep in
                            let isCurrent = (ep.id == currentItem.id)
                            Button {
                                if isCurrent {
                                    activePopover = nil
                                } else {
                                    switchToItem(ep, isAutoAdvance: false)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    let epLabel = (ep.season != nil && ep.episode != nil)
                                        ? "S\(ep.season!)·E\(ep.episode!)"
                                        : (ep.episode.map { "E\($0)" } ?? "EP")
                                    Text(epLabel)
                                        .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                                        .foregroundStyle(isCurrent ? .black : InfuseTheme.orange)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(
                                            isCurrent ? InfuseTheme.orange : Color.white.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: 6)
                                        )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ep.episodeTitle ?? ep.title)
                                            .font(.system(size: 13.5, weight: isCurrent ? .bold : .medium))
                                            .foregroundStyle(isCurrent ? .black : .white)
                                            .lineLimit(1)

                                        HStack(spacing: 6) {
                                            if !ep.formattedDuration.isEmpty {
                                                Text(ep.formattedDuration)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(isCurrent ? Color.black.opacity(0.65) : Color.white.opacity(0.62))
                                            }
                                            if ep.isWatched {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(isCurrent ? .black : InfuseTheme.orange)
                                            } else if ep.progress > 0.02 {
                                                InfuseProgressBar(progress: ep.progress, height: 3)
                                                    .frame(width: 48)
                                            }
                                        }
                                    }

                                    Spacer()

                                    if isCurrent {
                                        Image(systemName: "waveform")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(InfuseTheme.orange)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    isCurrent ? Color.white : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .padding(.horizontal, 6)
                            }
                            .buttonStyle(.plain)
                            .id(ep.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 330)
                .onAppear {
                    proxy.scrollTo(currentItem.id, anchor: .center)
                }
            }
        }
    }

    private func popoverTrackRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 14.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .black : .white)
                    .lineLimit(1)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(InfuseTheme.orange)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(selected ? Color.white : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 6)
        }
        .buttonStyle(.plain)
    }

    private func hudCircleIcon(_ systemName: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? InfuseTheme.orange : .white)
                .frame(width: 42, height: 42)
                .infuseGlass(in: Circle(), interactive: true, tint: active ? InfuseTheme.orange.opacity(0.28) : nil)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Touch Gestures (Seek / Brightness / Volume)
    private func playerDragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 22)
            .onChanged { value in
                guard !isScreenLocked else {
                    if dragKind == .none {
                        revealUnlockChipTemporarily()
                    }
                    return
                }
                if value.startLocation.x <= 36 && value.translation.width > 0 && abs(value.translation.width) > abs(value.translation.height) {
                    return
                }
                if dragKind == .none {
                    recordTouchInteraction()
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    if dx > dy {
                        dragKind = .horizontalSeek
                        dragStartTime = effectiveTime
                    } else if value.startLocation.x < size.width * 0.45 {
                        dragKind = .brightness
                        startBrightness = Double(currentScreen()?.brightness ?? 0.5)
                    } else {
                        dragKind = .volume
                    }
                }

                switch dragKind {
                case .horizontalSeek:
                    let delta = Double(value.translation.width / max(size.width, 1)) * 180.0
                    let target = max(0, min(effectiveDuration > 0 ? effectiveDuration : dragStartTime + delta, dragStartTime + delta))
                    isScrubbing = true
                    scrubTime = target
                    gestureOverlayIcon = delta >= 0 ? "goforward" : "gobackward"
                    gestureOverlayText = PlayerTimelineView.formatTime(target)
                case .brightness:
                    let delta = -Double(value.translation.height / 240.0)
                    let target = max(0.05, min(1.0, startBrightness + delta))
                    currentScreen()?.brightness = CGFloat(target)
                    gestureOverlayIcon = "sun.max.fill"
                    gestureOverlayText = "\(Int(target * 100))%"
                case .volume:
                    let delta = -Double(value.translation.height / 2.2)
                    let target = max(0, min(150, currentVolume + delta))
                    coordinator.setVolume(target)
                    gestureOverlayIcon = target < 1 ? "speaker.slash.fill" : "speaker.wave.2.fill"
                    gestureOverlayText = "\(Int(target))%"
                case .none:
                    break
                }
            }
            .onEnded { value in
                guard !isScreenLocked else {
                    dragKind = .none
                    return
                }
                switch dragKind {
                case .horizontalSeek:
                    let delta = Double(value.translation.width / max(size.width, 1)) * 180.0
                    let target = max(0, min(effectiveDuration > 0 ? effectiveDuration : dragStartTime + delta, dragStartTime + delta))
                    coordinator.seek(to: target)
                    isScrubbing = false
                case .volume:
                    let delta = -Double(value.translation.height / 2.2)
                    currentVolume = max(0, min(150, currentVolume + delta))
                default:
                    break
                }
                dragKind = .none
                let token = flashToken + 1
                flashToken = token
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if flashToken == token {
                        gestureOverlayText = nil
                        gestureOverlayIcon = nil
                    }
                }
            }
    }

    private func togglePopover(_ target: ActivePopover) {
        withAnimation(.easeInOut(duration: 0.18)) {
            activePopover = (activePopover == target) ? nil : target
        }
        hideWorkItem?.cancel()
        if activePopover == nil { scheduleAutoHide() }
    }

    private func scheduleAutoHide() {
        hideWorkItem?.cancel()
        guard !externalDisplay.isExternalOutputActive, !isScreenLocked else { return }
        let work = DispatchWorkItem {
            if !coordinator.isPaused && activePopover == nil && !isScrubbing && !externalDisplay.isExternalOutputActive && !isScreenLocked {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + store.settings.autoHideControlsSeconds, execute: work)
    }

    private func flashOverlay(icon: String, text: String) {
        flashToken += 1
        let expected = flashToken
        gestureOverlayIcon = icon
        gestureOverlayText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            if flashToken == expected {
                gestureOverlayText = nil
                gestureOverlayIcon = nil
            }
        }
    }

    private func updateIdleTimer() {
        let shouldStayAwake = (scenePhase == .active) && !coordinator.isPaused && !coordinator.hasError && currentItem.playbackURL != nil
        UIApplication.shared.isIdleTimerDisabled = shouldStayAwake
    }

    private func exitPlayer() {
        UIApplication.shared.isIdleTimerDisabled = false
        hideWorkItem?.cancel()
        unlockHideWorkItem?.cancel()
        externalDimWorkItem?.cancel()
        externalBackdropExpiryWorkItem?.cancel()
        externalBackdropExpiryWorkItem = nil
        restoreBrightnessFromDim()
        PlayerRemoteCommandBridge.shared.detach(coordinator: coordinator)
        if coordinator.currentTime > 2 {
            store.updateProgress(itemId: currentItem.id, position: coordinator.currentTime, duration: effectiveDuration, syncWidget: true)
        }
        coordinator.stopAndCleanup()
        onBack()
    }

    private func toggleExternalMonitorOutput() {
        if externalDisplay.preferExternalPlayback && externalDisplay.isExternalOutputActive {
            externalDisplay.setPreferExternalPlayback(false)
            flashOverlay(icon: "ipad.landscape", text: "Playing on iPad")
        } else {
            externalDisplay.setPreferExternalPlayback(true)
            if !externalDisplay.isExternalOutputActive {
                openWindow(id: "external-player")
            }
            flashOverlay(icon: "tv.fill", text: "Playing on Monitor")
        }
    }

    private func lockScreen() {
        activePopover = nil
        hideWorkItem?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            isScreenLocked = true
            showControls = false
        }
        revealUnlockChipTemporarily()
        flashOverlay(icon: "lock.fill", text: "Touch Locked · Keys Active")
    }

    private func unlockScreen() {
        unlockHideWorkItem?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            showUnlockButton = false
            isScreenLocked = false
            showControls = true
        }
        recordTouchInteraction()
        scheduleAutoHide()
    }

    private func revealUnlockChipTemporarily() {
        unlockHideWorkItem?.cancel()
        withAnimation(.easeInOut(duration: 0.18)) {
            showUnlockButton = true
        }
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.25)) {
                showUnlockButton = false
            }
        }
        unlockHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func syncRemoteNowPlaying() {
        let title = currentItem.seriesTitle ?? currentItem.title
        let sub = currentItem.mediaType == .episode ? currentItem.subtitleLine : nil
        PlayerRemoteCommandBridge.shared.attach(
            coordinator: coordinator,
            title: title,
            subtitle: sub,
            seekStepSeconds: store.settings.keyboardSeekSeconds
        )
    }

    /// Touch interactions can restore screen brightness when dimmed, but NEVER re-enable the backdrop image once expired.
    private func recordTouchInteraction() {
        restoreBrightnessFromDim()
        scheduleExternalDimIfNeeded()
    }

    /// Starts a one-shot 2-minute (120s) limit on displaying the backdrop image on external playback.
    /// Never resets on taps or keyboard shortcuts until exiting the player screen.
    private func startExternalBackdropExpiryTimerIfNeeded() {
        guard externalDisplay.isExternalOutputActive,
              !isExternalBackdropExpired,
              externalBackdropExpiryWorkItem == nil else {
            return
        }
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.9)) {
                isExternalBackdropExpired = true
            }
            if !isExternalBrightnessDimmed,
               externalDisplay.isExternalOutputActive,
               scenePhase == .active {
                if let screen = currentScreen() {
                    if savedPreDimBrightness == nil {
                        savedPreDimBrightness = screen.brightness
                    }
                    screen.brightness = 0.0
                }
                isExternalBrightnessDimmed = true
                if !isScreenLocked {
                    showControls = true
                }
            }
        }
        externalBackdropExpiryWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 120.0, execute: work)
    }

    private func scheduleExternalDimIfNeeded() {
        externalDimWorkItem?.cancel()
        guard externalDisplay.isExternalOutputActive,
              !coordinator.isPaused,
              !coordinator.hasError,
              scenePhase == .active else {
            return
        }
        let work = DispatchWorkItem {
            guard externalDisplay.isExternalOutputActive,
                  !coordinator.isPaused,
                  scenePhase == .active else { return }
            if let screen = currentScreen() {
                if savedPreDimBrightness == nil {
                    savedPreDimBrightness = screen.brightness
                }
                screen.brightness = 0.0
            }
            isExternalBrightnessDimmed = true
            if !isScreenLocked {
                withAnimation(.easeInOut(duration: 0.35)) {
                    showControls = true
                }
            }
        }
        externalDimWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 120.0, execute: work)
    }

    private func restoreBrightnessFromDim() {
        if let saved = savedPreDimBrightness, let screen = currentScreen() {
            screen.brightness = saved
        }
        savedPreDimBrightness = nil
        isExternalBrightnessDimmed = false
    }

    private func currentScreen() -> UIScreen? {
        if let iPadHostScreen {
            return iPadHostScreen
        }
        return UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.session.role == .windowApplication })?.screen
            ?? UIScreen.screens.first
    }
}

private struct PlayerHostScreenObserver: UIViewRepresentable {
    var onResolve: (UIScreen) -> Void

    func makeUIView(context: Context) -> ScreenObserverView {
        let view = ScreenObserverView()
        view.onResolve = onResolve
        return view
    }

    func updateUIView(_ uiView: ScreenObserverView, context: Context) {
        uiView.onResolve = onResolve
        if let screen = uiView.window?.windowScene?.screen {
            DispatchQueue.main.async { onResolve(screen) }
        }
    }

    final class ScreenObserverView: UIView {
        var onResolve: ((UIScreen) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let screen = window?.windowScene?.screen {
                DispatchQueue.main.async { [weak self] in
                    self?.onResolve?(screen)
                }
            }
        }
    }
}

private final class BatteryStatusMonitor: ObservableObject {
    @Published var level: Float = -1
    @Published var state: UIDevice.BatteryState = .unknown

    private var observers: [NSObjectProtocol] = []

    init() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        level = device.batteryLevel
        state = device.batteryState

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIDevice.batteryLevelDidChangeNotification, object: device, queue: .main) { [weak self, weak device] _ in
            guard let self, let device else { return }
            self.level = device.batteryLevel
        })
        observers.append(nc.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: device, queue: .main) { [weak self, weak device] _ in
            guard let self, let device else { return }
            self.state = device.batteryState
            self.level = device.batteryLevel
        })
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
        UIDevice.current.isBatteryMonitoringEnabled = false
    }
}

private struct ExternalBatteryStatusPill: View {
    @StateObject private var monitor = BatteryStatusMonitor()

    private var percentageText: String {
        guard monitor.level >= 0 else { return "--%" }
        return "\(Int((monitor.level * 100).rounded()))%"
    }

    private var symbolName: String {
        if monitor.state == .charging || monitor.state == .full {
            return "battery.100percent.bolt"
        }
        let lvl = monitor.level
        if lvl < 0 { return "battery.50percent" }
        if lvl >= 0.875 { return "battery.100percent" }
        if lvl >= 0.625 { return "battery.75percent" }
        if lvl >= 0.375 { return "battery.50percent" }
        if lvl >= 0.15 { return "battery.25percent" }
        return "battery.0percent"
    }

    private var tintColor: Color {
        if monitor.state == .charging || monitor.state == .full { return .green }
        if monitor.level >= 0 && monitor.level < 0.20 { return .red }
        return .white
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tintColor)
            Text(percentageText)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .infuseGlass(in: Capsule())
    }
}

/// Isolated timeline view observing PlayerClock at 2 Hz only when HUD controls are visible.
private struct PlayerTimelineView: View {
    @ObservedObject var clock: PlayerClock
    @Binding var isScrubbing: Bool
    @Binding var scrubTime: Double
    let fallbackDuration: Double
    let totalWidth: CGFloat
    var onScrubChanged: () -> Void
    var onSeek: (Double) -> Void

    private var activeTime: Double {
        isScrubbing ? scrubTime : clock.currentTime
    }

    private var activeDuration: Double {
        clock.duration > 0 ? clock.duration : fallbackDuration
    }

    var body: some View {
        let dur = max(1, activeDuration)
        let ratio = max(0, min(1, activeTime / dur))

        VStack(spacing: 6) {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(height: isScrubbing ? 8 : 5)

                Capsule()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: max(0, ratio * totalWidth), height: isScrubbing ? 8 : 5)

                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white)
                    .frame(width: 3, height: isScrubbing ? 18 : 13)
                    .offset(x: max(0, min(totalWidth - 3, ratio * totalWidth - 1.5)))
            }
            .frame(height: 26)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isScrubbing = true
                        let pct = max(0, min(1, value.location.x / max(totalWidth, 1)))
                        scrubTime = pct * dur
                        onScrubChanged()
                    }
                    .onEnded { value in
                        let pct = max(0, min(1, value.location.x / max(totalWidth, 1)))
                        let target = pct * dur
                        isScrubbing = false
                        onSeek(target)
                    }
            )

            HStack {
                Text(Self.formatTime(activeTime))
                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.85))
                Spacer()
                let remaining = max(0, activeDuration - activeTime)
                Text("-\(Self.formatTime(remaining))")
                    .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.85))
            }
        }
    }

    static func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "00:00" }
        let total = Int(sec)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

private extension Double {
    func rounded(to places: Int) -> Double {
        let divisor = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}
