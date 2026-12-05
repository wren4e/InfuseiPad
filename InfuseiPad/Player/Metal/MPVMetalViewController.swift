import Foundation
import UIKit
import Libmpv

enum PlayerRenderPath: String {
    case gpuNextVulkan = "gpu-next/moltenvk"
    case gpuVulkan = "gpu/moltenvk"
    case gpuNoHwdec = "gpu/moltenvk-sw"
}

final class MPVMetalViewController: UIViewController {
    var metalLayer = MetalLayer()
    var mpv: OpaquePointer?
    var playDelegate: MPVPlayerDelegate?
    lazy var queue = DispatchQueue(label: "mpv", qos: .userInitiated)
    private var isCleanedUp = false
    private var pendingURL: URL?
    private var pendingStartTime: Double = 0
    private var didLoadPending = false
    private var shouldResumeOnForeground = false
    private var lastTimePosDispatch: TimeInterval = 0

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
    var hdrAvailable: Bool = false

    /// Reports human readable player state back to SwiftUI so failures are visible, not silent.
    var onStatus: ((String, Bool) -> Void)?

    private var activePath: PlayerRenderPath = .gpuNextVulkan
    private var lastErrorMessage: String = ""

    override var prefersPointerLocked: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black
        metalLayer.frame = view.bounds
        metalLayer.contentsScale = currentScreenScale()
        metalLayer.framebufferOnly = true
        metalLayer.backgroundColor = UIColor.black.cgColor
        view.layer.addSublayer(metalLayer)

        pendingURL = playUrl
        pendingStartTime = initialStartTime

        setupMpv()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        metalLayer.frame = view.bounds
        let scale = currentScreenScale()
        if abs(metalLayer.contentsScale - scale) > 0.01 {
            metalLayer.contentsScale = scale
        }
        if metalLayer.bounds.width > 1 && metalLayer.bounds.height > 1 {
            metalLayer.drawableSize = CGSize(
                width: metalLayer.bounds.width * metalLayer.contentsScale,
                height: metalLayer.bounds.height * metalLayer.contentsScale
            )
        }
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    private func currentScreenScale() -> CGFloat {
        view.window?.windowScene?.screen.scale ?? UIScreen.main.nativeScale
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        loadPendingIfPossible()
    }

    deinit {
        cleanup()
    }

    func cleanup() {
        guard !isCleanedUp else { return }
        isCleanedUp = true
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        NotificationCenter.default.removeObserver(self)
        guard let handle = mpv else { return }
        mpv = nil
        mpv_set_wakeup_callback(handle, nil, nil)
        queue.async {
            mpv_terminate_destroy(handle)
        }
    }

    // MARK: - Setup with automatic render-path fallback
    private func setupMpv() {
        let attempts: [(PlayerRenderPath, Bool)] = [
            (.gpuNextVulkan, hardwareDecoding),
            (.gpuVulkan, false),
            (.gpuNoHwdec, false)
        ]
        var initialized = false
        for (path, hwdec) in attempts {
            if createContext(path: path, hwdecEnabled: hwdec) {
                activePath = path
                initialized = true
                break
            }
        }
        guard initialized else {
            onStatus?("Video engine unavailable: \(lastErrorMessage)", true)
            return
        }
        onStatus?("Ready", false)
    }

    private func applyRenderOptions(_ handle: OpaquePointer, path: PlayerRenderPath, hwdecEnabled: Bool) {
        switch path {
        case .gpuNextVulkan:
            checkError(mpv_set_option_string(handle, "vo", "gpu-next"))
            checkError(mpv_set_option_string(handle, "gpu-api", "vulkan"))
            checkError(mpv_set_option_string(handle, "gpu-context", "moltenvk"))
            checkError(mpv_set_option_string(handle, "hwdec", "videotoolbox"))
        case .gpuVulkan:
            checkError(mpv_set_option_string(handle, "vo", "gpu"))
            checkError(mpv_set_option_string(handle, "gpu-api", "vulkan"))
            checkError(mpv_set_option_string(handle, "gpu-context", "moltenvk"))
            checkError(mpv_set_option_string(handle, "hwdec", "no"))
        case .gpuNoHwdec:
            checkError(mpv_set_option_string(handle, "vo", "gpu"))
            checkError(mpv_set_option_string(handle, "hwdec", "no"))
            checkError(mpv_set_option_string(handle, "gpu-api", "vulkan"))
        }
    }

    private func createContext(path: PlayerRenderPath, hwdecEnabled: Bool) -> Bool {
        let handle = mpv_create()
        guard let handle else {
            lastErrorMessage = "mpv_create failed"
            return false
        }

        checkError(mpv_request_log_messages(handle, "error"))

        var layerPtr: UInt64 = UInt64(UInt(bitPattern: Unmanaged.passUnretained(metalLayer).toOpaque()))
        checkError(mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &layerPtr))

        checkError(mpv_set_option_string(handle, "terminal", "no"))
        checkError(mpv_set_option_string(handle, "config", "no"))
        checkError(mpv_set_option_string(handle, "keep-open", "yes"))
        checkError(mpv_set_option_string(handle, "idle", "yes"))
        checkError(mpv_set_option_string(handle, "video-rotate", "no"))
        checkError(mpv_set_option_string(handle, "vd-lavc-dr", "yes"))
        checkError(mpv_set_option_string(handle, "cache", "yes"))
        checkError(mpv_set_option_string(handle, "demuxer-max-bytes", "67108864"))
        checkError(mpv_set_option_string(handle, "demuxer-max-back-bytes", "16777216"))
        checkError(mpv_set_option_string(handle, "subs-match-os-language", "yes"))
        checkError(mpv_set_option_string(handle, "subs-fallback", "yes"))
        checkError(mpv_set_option_string(handle, "sub-codepage", "auto"))
        checkError(mpv_set_option_string(handle, "sub-ass-shaper", "complex"))
        checkError(mpv_set_option_string(handle, "sub-vsfilter-bidi-compat", "no"))
        checkError(mpv_set_option_string(handle, "sub-ass-override", "yes"))
        if !preferredLanguages.isEmpty {
            checkError(mpv_set_option_string(handle, "slang", preferredLanguages))
            checkError(mpv_set_option_string(handle, "alang", preferredLanguages))
        }
        if let resourcePath = Bundle.main.resourcePath {
            checkError(mpv_set_option_string(handle, "sub-fonts-dir", resourcePath))
        }
        checkError(mpv_set_option_string(handle, "sub-scale", String(format: "%.2f", initialSubtitleScale)))
        checkError(mpv_set_option_string(handle, "sub-font", initialSubtitleWeight.mpvFontName(for: initialSubtitleFont)))
        checkError(mpv_set_option_string(handle, "sub-bold", initialSubtitleWeight.mpvSubBold(for: initialSubtitleFont) ? "yes" : "no"))
        checkError(mpv_set_option_string(handle, "sub-color", initialSubtitleColorHex))
        checkError(mpv_set_option_string(handle, "sub-shadow-offset", String(format: "%.2f", initialSubtitleShadowOffset)))
        checkError(mpv_set_option_string(handle, "sub-shadow-color", "#99000000"))
        checkError(mpv_set_option_string(handle, "sub-border-size", String(format: "%.2f", initialSubtitleBorderSize)))
        checkError(mpv_set_option_string(handle, "sub-border-color", "#FF000000"))
        checkError(mpv_set_option_string(handle, "sub-pos", "\(max(0, min(100, initialSubtitlePosition)))"))

        applyRenderOptions(handle, path: path, hwdecEnabled: hwdecEnabled)

        let status = mpv_initialize(handle)
        if status < 0 {
            lastErrorMessage = String(cString: mpv_error_string(status))
            print("[mpv] initialize failed on \(path.rawValue): \(lastErrorMessage)")
            mpv_terminate_destroy(handle)
            return false
        }

        mpv = handle

        if initialSpeed != 1.0 {
            var sp = initialSpeed
            mpv_set_property(handle, MPVProperty.speed, MPV_FORMAT_DOUBLE, &sp)
        }

        mpv_observe_property(handle, 0, MPVProperty.videoParamsSigPeak, MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, MPVProperty.pausedForCache, MPV_FORMAT_FLAG)
        mpv_observe_property(handle, 0, MPVProperty.pause, MPV_FORMAT_FLAG)
        mpv_observe_property(handle, 0, MPVProperty.timePos, MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, MPVProperty.duration, MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, MPVProperty.speed, MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, MPVProperty.trackList, MPV_FORMAT_STRING)
        mpv_observe_property(handle, 0, "video-params/w", MPV_FORMAT_INT64)

        mpv_set_wakeup_callback(handle, { ctx in
            guard let ctx else { return }
            let client = Unmanaged<MPVMetalViewController>.fromOpaque(ctx).takeUnretainedValue()
            client.readEvents()
        }, Unmanaged.passUnretained(self).toOpaque())

        setupNotification()
        print("[mpv] initialized OK with \(path.rawValue)")
        return true
    }

    public func setupNotification() {
        NotificationCenter.default.removeObserver(self)
        NotificationCenter.default.addObserver(self, selector: #selector(enterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(enterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    @objc public func enterBackground() {
        shouldResumeOnForeground = !isPaused()
        pause()
    }

    @objc public func enterForeground() {
        if shouldResumeOnForeground {
            setFlag(MPVProperty.pause, false)
            shouldResumeOnForeground = false
        }
    }

    // MARK: - Loading
    private func loadPendingIfPossible() {
        guard !didLoadPending, let url = pendingURL else { return }
        guard view.bounds.width > 1, view.bounds.height > 1 else { return }
        didLoadPending = true
        loadFile(url, startTime: pendingStartTime)
    }

    func loadFile(_ url: URL, startTime: Double = 0) {
        pendingURL = url
        pendingStartTime = startTime
        lastTimePosDispatch = 0
        guard let mpv else { return }
        didLoadPending = true
        let target: String
        if url.isFileURL {
            target = url.path
        } else {
            target = url.absoluteString
        }
        if startTime > 3 {
            mpv_set_property_string(mpv, "start", "\(Int(startTime))")
        } else {
            mpv_set_property_string(mpv, "start", "none")
        }
        print("[mpv] loadfile -> \(target)")
        command("loadfile", args: [target, "replace"], checkForErrors: false)
        setFlag(MPVProperty.pause, false)
    }

    func togglePause() {
        getFlag(MPVProperty.pause) ? play() : pause()
    }

    func play() { setFlag(MPVProperty.pause, false) }
    func pause() { setFlag(MPVProperty.pause, true) }
    func isPaused() -> Bool { getFlag(MPVProperty.pause) }

    func seek(to seconds: Double) {
        lastTimePosDispatch = 0
        command("seek", args: [String(format: "%.2f", max(0, seconds)), "absolute"], checkForErrors: false)
    }

    func seekRelative(_ delta: Double) {
        lastTimePosDispatch = 0
        command("seek", args: [String(format: "%.2f", delta), "relative"], checkForErrors: false)
    }

    func setSpeed(_ speed: Double) {
        guard let mpv else { return }
        var val = speed
        mpv_set_property(mpv, MPVProperty.speed, MPV_FORMAT_DOUBLE, &val)
    }

    func setVolume(_ volume: Double) {
        guard let mpv else { return }
        var val = max(0, min(150, volume))
        mpv_set_property(mpv, MPVProperty.volume, MPV_FORMAT_DOUBLE, &val)
    }

    func setAudioTrack(_ id: Int) {
        guard let mpv else { return }
        mpv_set_property_string(mpv, "aid", "\(id)")
        refreshTracksAsync()
    }

    func setSubtitleTrack(_ id: Int) {
        guard let mpv else { return }
        mpv_set_property_string(mpv, "sid", id <= 0 ? "no" : "\(id)")
        refreshTracksAsync()
    }

    func addSubtitle(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        let loadPath = prepareUTF8SubtitlePathIfNeeded(from: url) ?? (url.isFileURL ? url.path : url.absoluteString)
        command("sub-add", args: [loadPath, "select"], checkForErrors: false)
        if scoped {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                url.stopAccessingSecurityScopedResource()
            }
        }
        refreshTracksAsync()
    }

    /// Ensures external text subtitles (including Windows-1256 / ANSI Persian files) are clean UTF-8
    /// and free of broken Arabic Presentation-Form `ه` or CRLF artifacts before libass shapes them.
    private func prepareUTF8SubtitlePathIfNeeded(from url: URL) -> String? {
        guard url.isFileURL else { return nil }
        let ext = url.pathExtension.lowercased()
        let textExtensions: Set<String> = ["srt", "vtt", "sub", "txt", "ass", "ssa"]
        guard textExtensions.contains(ext),
              let rawData = try? Data(contentsOf: url),
              !rawData.isEmpty else {
            return nil
        }

        let cp1256Encoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
            )
        )
        let decoded: String
        if let utf8 = String(data: rawData, encoding: .utf8) {
            decoded = utf8
        } else if let utf16 = String(data: rawData, encoding: .utf16) {
            decoded = utf16
        } else if let cp1256 = String(data: rawData, encoding: cp1256Encoding) {
            decoded = cp1256
        } else {
            return nil
        }

        var normalized = decoded
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        if ext != "ass" && ext != "ssa" {
            // Normalize standalone presentation forms of Heh back to standard U+0647 so HarfBuzz joins contextual forms
            normalized = normalized
                .replacingOccurrences(of: "\u{FEE9}", with: "\u{0647}")
                .replacingOccurrences(of: "\u{FEEA}", with: "\u{0647}")
                .replacingOccurrences(of: "\u{FEEB}", with: "\u{0647}")
                .replacingOccurrences(of: "\u{FEEC}", with: "\u{0647}")
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DimSubtitles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = "\(UUID().uuidString).\(ext)"
        let outURL = dir.appendingPathComponent(safeName)
        guard let utf8Out = normalized.data(using: .utf8),
              (try? utf8Out.write(to: outURL, options: .atomic)) != nil else {
            return nil
        }
        return outURL.path
    }

    func setSubtitleScale(_ scale: Double) {
        guard let mpv else { return }
        mpv_set_property_string(mpv, "sub-scale", String(format: "%.2f", scale))
    }

    func applySubtitleStyle(
        scale: Double,
        font: String,
        weight: SubtitleWeight,
        colorHex: String,
        shadowOffset: Double,
        borderSize: Double,
        position: Int
    ) {
        guard let mpv else { return }
        mpv_set_property_string(mpv, "sub-scale", String(format: "%.2f", scale))
        mpv_set_property_string(mpv, "sub-font", weight.mpvFontName(for: font))
        mpv_set_property_string(mpv, "sub-bold", weight.mpvSubBold(for: font) ? "yes" : "no")
        mpv_set_property_string(mpv, "sub-color", colorHex)
        mpv_set_property_string(mpv, "sub-shadow-offset", String(format: "%.2f", shadowOffset))
        mpv_set_property_string(mpv, "sub-border-size", String(format: "%.2f", borderSize))
        mpv_set_property_string(mpv, "sub-pos", "\(max(0, min(100, position)))")
    }

    func setAspectMode(_ mode: AspectRatioMode) {
        guard let mpv else { return }
        switch mode {
        case .fit:
            mpv_set_property_string(mpv, "panscan", "0.0")
            mpv_set_property_string(mpv, "video-aspect-override", "-1")
        case .fill:
            mpv_set_property_string(mpv, "panscan", "1.0")
            mpv_set_property_string(mpv, "video-aspect-override", "-1")
        case .wide16x9:
            mpv_set_property_string(mpv, "panscan", "0.0")
            mpv_set_property_string(mpv, "video-aspect-override", "16:9")
        }
    }

    private func refreshTracksAsync() {
        queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, let mpv = self.mpv else { return }
            if let json = self.getString(MPVProperty.trackList) {
                let parsed = Self.parseTrackList(json)
                DispatchQueue.main.async {
                    self.playDelegate?.propertyChange(mpv: mpv, propertyName: MPVProperty.trackList, data: parsed)
                }
            }
        }
    }

    private func getString(_ name: String) -> String? {
        guard let mpv else { return nil }
        guard let cstr = mpv_get_property_string(mpv, name) else { return nil }
        let str = String(cString: cstr)
        mpv_free(cstr)
        return str
    }

    private func getFlag(_ name: String) -> Bool {
        guard let mpv else { return false }
        var data: Int32 = 0
        mpv_get_property(mpv, name, MPV_FORMAT_FLAG, &data)
        return data != 0
    }

    private func setFlag(_ name: String, _ flag: Bool) {
        guard let mpv else { return }
        var data: Int32 = flag ? 1 : 0
        mpv_set_property(mpv, name, MPV_FORMAT_FLAG, &data)
    }

    func command(_ command: String, args: [String?] = [], checkForErrors: Bool = true) {
        guard let mpv else { return }
        var cargs: [UnsafePointer<CChar>?] = []
        for arg in [command] + args {
            if let arg {
                cargs.append(UnsafePointer<CChar>(strdup(arg)))
            } else {
                cargs.append(nil)
            }
        }
        cargs.append(nil)
        defer {
            for ptr in cargs where ptr != nil {
                free(UnsafeMutablePointer(mutating: ptr!))
            }
        }
        let status = mpv_command(mpv, &cargs)
        if checkForErrors && status < 0 {
            lastErrorMessage = String(cString: mpv_error_string(status))
            print("[mpv] command '\(command)' failed: \(lastErrorMessage)")
        }
    }

    func readEvents() {
        queue.async { [weak self] in
            guard let self else { return }
            while let mpv = self.mpv {
                guard let event = mpv_wait_event(mpv, 0) else { break }
                if event.pointee.event_id == MPV_EVENT_NONE { break }

                switch event.pointee.event_id {
                case MPV_EVENT_LOG_MESSAGE:
                    if let dataOpaque = event.pointee.data,
                       let logMsg = UnsafePointer<mpv_event_log_message>(OpaquePointer(dataOpaque))?.pointee,
                       let textPtr = logMsg.text, let prefixPtr = logMsg.prefix {
                        let text = String(cString: textPtr).trimmingCharacters(in: .whitespacesAndNewlines)
                        let prefix = String(cString: prefixPtr)
                        if !text.isEmpty {
                            print("[mpv/\(prefix)] \(text)")
                        }
                    }

                case MPV_EVENT_FILE_LOADED:
                    self.refreshTracksAsync()
                    DispatchQueue.main.async { [weak self] in
                        self?.onStatus?("Playing", false)
                    }

                case MPV_EVENT_END_FILE:
                    if let dataOpaque = event.pointee.data,
                       let endFile = UnsafePointer<mpv_event_end_file>(OpaquePointer(dataOpaque))?.pointee {
                        if endFile.reason == MPV_END_FILE_REASON_ERROR {
                            let message = String(cString: mpv_error_string(endFile.error))
                            self.lastErrorMessage = message
                            print("[mpv] end-file error: \(message)")
                            DispatchQueue.main.async { [weak self] in
                                self?.onStatus?("Cannot play this file: \(message)", true)
                            }
                        } else if endFile.reason == MPV_END_FILE_REASON_EOF {
                            DispatchQueue.main.async { [weak self] in
                                guard let self, let mpv = self.mpv else { return }
                                self.playDelegate?.propertyChange(mpv: mpv, propertyName: MPVProperty.pause, data: true)
                                self.playDelegate?.propertyChange(mpv: mpv, propertyName: MPVProperty.eofReached, data: true)
                            }
                        }
                    }

                case MPV_EVENT_PROPERTY_CHANGE:
                    guard let dataOpaque = event.pointee.data,
                          let property = UnsafePointer<mpv_event_property>(OpaquePointer(dataOpaque))?.pointee else { continue }
                    let propertyName = String(cString: property.name)
                    switch propertyName {
                    case MPVProperty.videoParamsSigPeak:
                        if property.format == MPV_FORMAT_DOUBLE,
                           let sigPeak = UnsafePointer<Double>(OpaquePointer(property.data))?.pointee {
                            DispatchQueue.main.async { [weak self] in
                                guard let self, let mpv = self.mpv else { return }
                                let maxEDR = self.view.window?.windowScene?.screen.potentialEDRHeadroom ?? 1.0
                                self.hdrAvailable = maxEDR > 1.0 && sigPeak > 1.0
                                self.playDelegate?.propertyChange(mpv: mpv, propertyName: propertyName, data: sigPeak)
                            }
                        }
                    case MPVProperty.pausedForCache, MPVProperty.pause:
                        if property.format == MPV_FORMAT_FLAG,
                           let flag = UnsafePointer<Int32>(OpaquePointer(property.data))?.pointee {
                            let val = flag != 0
                            DispatchQueue.main.async { [weak self] in
                                guard let self, let mpv = self.mpv else { return }
                                self.playDelegate?.propertyChange(mpv: mpv, propertyName: propertyName, data: val)
                            }
                        }
                    case MPVProperty.timePos, MPVProperty.duration, MPVProperty.speed:
                        if property.format == MPV_FORMAT_DOUBLE,
                           let val = UnsafePointer<Double>(OpaquePointer(property.data))?.pointee {
                            if propertyName == MPVProperty.timePos {
                                let now = CFAbsoluteTimeGetCurrent()
                                if (now - self.lastTimePosDispatch) < 0.45 && val >= 0.6 {
                                    continue
                                }
                                self.lastTimePosDispatch = now
                            }
                            DispatchQueue.main.async { [weak self] in
                                guard let self, let mpv = self.mpv else { return }
                                self.playDelegate?.propertyChange(mpv: mpv, propertyName: propertyName, data: val)
                            }
                        }
                    case "video-params/w":
                        if property.format == MPV_FORMAT_INT64,
                           let w = UnsafePointer<Int64>(OpaquePointer(property.data))?.pointee, w > 1 {
                            DispatchQueue.main.async { [weak self] in
                                self?.onStatus?("Playing", false)
                            }
                        }
                    case MPVProperty.trackList:
                        if property.format == MPV_FORMAT_STRING,
                           let ptr = UnsafePointer<UnsafePointer<CChar>?>(OpaquePointer(property.data))?.pointee {
                            let jsonStr = String(cString: ptr)
                            let parsed = Self.parseTrackList(jsonStr)
                            DispatchQueue.main.async { [weak self] in
                                guard let self, let mpv = self.mpv else { return }
                                self.playDelegate?.propertyChange(mpv: mpv, propertyName: propertyName, data: parsed)
                            }
                        }
                    default:
                        break
                    }

                case MPV_EVENT_SHUTDOWN:
                    self.mpv = nil
                    return

                default:
                    break
                }
            }
        }
    }

    private static func parseTrackList(_ jsonStr: String) -> ([MPVTrackItem], [MPVTrackItem]) {
        guard let data = jsonStr.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return ([], [])
        }
        var audio: [MPVTrackItem] = []
        var subs: [MPVTrackItem] = []

        for entry in arr {
            guard let id = entry["id"] as? Int,
                  let type = entry["type"] as? String else { continue }
            let item = MPVTrackItem(
                id: id,
                type: type,
                title: (entry["title"] as? String) ?? "",
                lang: entry["lang"] as? String,
                codec: entry["codec"] as? String,
                isSelected: (entry["selected"] as? Bool) ?? false,
                isDefault: (entry["default"] as? Bool) ?? false
            )
            if type == "audio" { audio.append(item) }
            else if type == "sub" { subs.append(item) }
        }
        return (audio, subs)
    }

    private func checkError(_ status: CInt) {
        if status < 0 {
            lastErrorMessage = String(cString: mpv_error_string(status))
            print("[mpv] API error: \(lastErrorMessage)")
        }
    }
}
