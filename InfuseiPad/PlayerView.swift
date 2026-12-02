import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct PlayerView: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.scenePhase) private var scenePhase
    let item: MediaItem
    var onBack: () -> Void

    @StateObject private var coordinator = MPVMetalPlayerView.Coordinator()

    enum ActivePopover {
        case audio, subtitles, info
    }

    @State private var showControls = true
    @State private var activePopover: ActivePopover?
    @State private var aspectMode: AspectRatioMode = .fit
    @State private var showSubImporter = false

    // Seeking & Gesture state
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var gestureOverlayText: String?
    @State private var gestureOverlayIcon: String?
    @State private var dragStartTime: Double = 0
    @State private var dragKind: DragKind = .none
    @State private var currentVolume: Double = 100
    @State private var startBrightness: Double = 0.6
    @State private var hideWorkItem: DispatchWorkItem?
    @State private var lastSavedAt: Date = .distantPast

    enum DragKind { case none, horizontalSeek, brightness, volume }

    private var effectiveTime: Double {
        isScrubbing ? scrubTime : coordinator.currentTime
    }

    private var effectiveDuration: Double {
        coordinator.duration > 0 ? coordinator.duration : item.duration
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                if let url = item.playbackURL {
                    MPVMetalPlayerView(coordinator: configureCoordinator(url: url))
                        .ignoresSafeArea()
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

                // Gesture capture layer
                Color.clear
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { location in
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
                                if let url = item.playbackURL {
                                    coordinator.play(url)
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
                } else if coordinator.currentTime < 0.5 && !coordinator.isPaused {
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

                // Liquid Glass Transient Gesture Feedback Pill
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
                if showControls {
                    controlsOverlay(width: geo.size.width)
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(!showControls)
        .infuseBackSwipe(isEnabled: true, edgeThreshold: 36) {
            exitPlayer()
        }
        .onAppear {
            scheduleAutoHide()
            updateIdleTimer()
        }
        .onChange(of: coordinator.isPaused) { _, _ in
            updateIdleTimer()
        }
        .onChange(of: coordinator.hasError) { _, _ in
            updateIdleTimer()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                updateIdleTimer()
            } else {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        .onChange(of: coordinator.currentTime) { _, newPos in
            if Date().timeIntervalSince(lastSavedAt) >= 5.0 && newPos > 2 {
                lastSavedAt = Date()
                store.updateProgress(itemId: item.id, position: newPos, duration: effectiveDuration)
            }
        }
        .onChange(of: store.settings) { _, updated in
            coordinator.applySubtitleSettings(updated)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideWorkItem?.cancel()
            if coordinator.currentTime > 2 {
                store.updateProgress(itemId: item.id, position: coordinator.currentTime, duration: effectiveDuration)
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
        coordinator.playUrl = url
        coordinator.initialStartTime = store.settings.autoResume && item.isInProgress ? item.watchedSeconds : 0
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
        return coordinator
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
                    Text(item.seriesTitle ?? item.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if item.mediaType == .episode || item.resolutionBadge != nil {
                        Text(item.subtitleLine)
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.76))
                            .lineLimit(1)
                    }
                }

                Spacer()

                HStack(spacing: 12) {
                    hudCircleIcon("captions.bubble.fill", active: activePopover == .subtitles) {
                        togglePopover(.subtitles)
                    }
                    hudCircleIcon("waveform", active: activePopover == .audio) {
                        togglePopover(.audio)
                    }
                    hudCircleIcon("info.circle", active: activePopover == .info) {
                        togglePopover(.info)
                    }
                }
            }

            VStack(spacing: 6) {
                seekBar(totalWidth: max(180, hudWidth - 40))
                HStack {
                    Text(formatTime(effectiveTime))
                        .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.85))
                    Spacer()
                    let remaining = max(0, effectiveDuration - effectiveTime)
                    Text("-\(formatTime(remaining))")
                        .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.85))
                }
            }

            HStack(spacing: 34) {
                Spacer()
                Button {
                    let step = Double(store.settings.seekIntervalSeconds)
                    coordinator.seekRelative(-step)
                    scheduleAutoHide()
                } label: {
                    Image(systemName: "gobackward.\(store.settings.seekIntervalSeconds)")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white)
                }

                Button {
                    coordinator.togglePause()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: coordinator.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 44)
                }

                Button {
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

    private func seekBar(totalWidth: CGFloat) -> some View {
        let dur = max(1, effectiveDuration)
        let ratio = max(0, min(1, effectiveTime / dur))

        return ZStack(alignment: .leading) {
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
                    hideWorkItem?.cancel()
                }
                .onEnded { value in
                    let pct = max(0, min(1, value.location.x / max(totalWidth, 1)))
                    let target = pct * dur
                    coordinator.seek(to: target)
                    isScrubbing = false
                    scheduleAutoHide()
                }
        )
    }

    // MARK: - Liquid Glass Popover (Audio / Subtitles / Info)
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
                    Text(item.originalFilename)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text("Size: \(item.formattedFileSize)  ·  \(item.resolutionBadge ?? "Video")  \(item.codecBadge ?? "")")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.75))
                    Text("Engine: libmpv + MoltenVK Metal (\(store.settings.hardwareDecoding ? "VideoToolbox HW" : "Software"))")
                        .font(.system(size: 12))
                        .foregroundStyle(InfuseTheme.orange)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
        .padding(.bottom, 6)
        .frame(width: 330)
        .infuseGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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
                if value.startLocation.x <= 36 && value.translation.width > 0 && abs(value.translation.width) > abs(value.translation.height) {
                    return
                }
                if dragKind == .none {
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
                    gestureOverlayText = formatTime(target)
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    gestureOverlayText = nil
                    gestureOverlayIcon = nil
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
        let work = DispatchWorkItem {
            if !coordinator.isPaused && activePopover == nil && !isScrubbing {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + store.settings.autoHideControlsSeconds, execute: work)
    }

    private func flashOverlay(icon: String, text: String) {
        gestureOverlayIcon = icon
        gestureOverlayText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            if gestureOverlayText == text {
                gestureOverlayText = nil
                gestureOverlayIcon = nil
            }
        }
    }

    private func updateIdleTimer() {
        let shouldStayAwake = (scenePhase == .active) && !coordinator.isPaused && !coordinator.hasError && item.playbackURL != nil
        UIApplication.shared.isIdleTimerDisabled = shouldStayAwake
    }

    private func exitPlayer() {
        UIApplication.shared.isIdleTimerDisabled = false
        if coordinator.currentTime > 2 {
            store.updateProgress(itemId: item.id, position: coordinator.currentTime, duration: effectiveDuration)
        }
        coordinator.stopAndCleanup()
        onBack()
    }

    private func currentScreen() -> UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
    }

    private func formatTime(_ sec: Double) -> String {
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
