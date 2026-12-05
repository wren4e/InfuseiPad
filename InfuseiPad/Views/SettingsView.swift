import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore

    enum Category: String, CaseIterable, Identifiable {
        case general = "General"
        case playback = "Playback"
        case subtitles = "Subtitles"
        case metadata = "Metadata & Artwork"
        case library = "Library & Cache"
        case about = "About"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .playback: return "play.circle"
            case .subtitles: return "captions.bubble"
            case .metadata: return "photo.on.rectangle"
            case .library: return "play.square.stack"
            case .about: return "info.circle"
            }
        }
    }

    private let subtitleFonts = [
        "Vazirmatn",
        "Rubik",
        "Geeza Pro",
        "SF Pro",
        "Helvetica Neue",
        "Avenir Next",
        "Georgia",
        "Menlo",
        "Arial"
    ]

    private let subtitleColors: [(name: String, hex: String)] = [
        ("White", "#FFFFFF"),
        ("Yellow", "#FFD60A"),
        ("Cyan", "#00E5FF"),
        ("Orange", "#FF9F0A"),
        ("Green", "#A8FF78")
    ]

    @State private var selectedCategory: Category = .general
    @State private var cacheSizeText = "…"

    var body: some View {
        HStack(spacing: 0) {
            leftSidebar
                .frame(width: 280)
                .background(InfuseTheme.oledBlack)

            Rectangle()
                .fill(InfuseTheme.hairline)
                .frame(width: 1)

            rightDetailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(InfuseTheme.oledBlack)
        }
        .background(InfuseTheme.oledBlack.ignoresSafeArea())
        .onAppear { refreshCacheSize() }
    }

    private var leftSidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.top, 18)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("DIM")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("PRO")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.8), lineWidth: 1))
                }
                Text("Liquid Glass · libmpv · HDR · MKV/ASS")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [InfuseTheme.orange, Color(red: 0.48, green: 0.22, blue: 0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .padding(.horizontal, 16)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(Category.allCases) { cat in
                        let selected = (selectedCategory == cat)
                        Button {
                            selectedCategory = cat
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: cat.icon)
                                    .font(.system(size: 16))
                                    .foregroundStyle(InfuseTheme.orange)
                                    .frame(width: 24)
                                Text(cat.rawValue)
                                    .font(.system(size: 16, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(.white)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(InfuseTheme.textMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(selected ? InfuseTheme.surfaceCard : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 125)
            }
        }
    }

    private var rightDetailPane: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                Text(selectedCategory.rawValue)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 18)

                Group {
                    switch selectedCategory {
                    case .general:
                        generalCard
                    case .playback:
                        playbackCard
                    case .subtitles:
                        subtitlesCard
                    case .metadata:
                        metadataCard
                    case .library:
                        libraryCard
                    case .about:
                        aboutCard
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 130)
        }
    }

    private var generalCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 0) {
                toggleRow("Show Filenames", isOn: binding(\.showFilenames))
                Divider().background(InfuseTheme.hairline).padding(.leading, 16)
                toggleRow("Watched Indicators", isOn: binding(\.showWatchedIndicators))
                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                HStack {
                    Text("Sort Order")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()
                    Picker("", selection: binding(\.sortOrder)) {
                        ForEach(SortOrderOption.allCases, id: \.rawValue) { opt in
                            Text(opt.rawValue).tag(opt.rawValue)
                        }
                    }
                    .tint(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .infuseCardSurface(cornerRadius: 14)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Theme Glossiness")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(Int((store.settings.themeGlossiness * 100).rounded()))%")
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(InfuseTheme.orange)
                }

                Slider(value: binding(\.themeGlossiness), in: 0.0...1.0, step: 0.05)
                    .tint(InfuseTheme.orange)

                HStack {
                    Text("Matte")
                        .font(.system(size: 12))
                        .foregroundStyle(InfuseTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(InfuseTheme.orange)
                        Text("Liquid Glass Preview")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .infuseGlass(in: Capsule())
                    Spacer()
                    Text("High Gloss")
                        .font(.system(size: 12))
                        .foregroundStyle(InfuseTheme.textSecondary)
                }
            }
            .padding(16)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.22, green: 0.14, blue: 0.09), Color(red: 0.11, green: 0.14, blue: 0.22), InfuseTheme.surfaceCard],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
    }

    private var playbackCard: some View {
        VStack(spacing: 0) {
            toggleRow("Auto-Resume Playback", isOn: binding(\.autoResume))
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            toggleRow("VideoToolbox Hardware Decode", isOn: binding(\.hardwareDecoding))
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)

            HStack {
                Text("Seek Interval")
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                Spacer()
                Picker("", selection: binding(\.seekIntervalSeconds)) {
                    Text("10s").tag(10)
                    Text("15s").tag(15)
                    Text("30s").tag(30)
                }
                .tint(InfuseTheme.orange)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().background(InfuseTheme.hairline).padding(.leading, 16)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text("Keyboard Seek (← / →)")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()

                    Button {
                        store.settings.keyboardSeekSeconds = max(1, store.settings.keyboardSeekSeconds - 1)
                        store.saveSettings()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 28)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 3) {
                        TextField(
                            "5",
                            value: Binding(
                                get: { store.settings.keyboardSeekSeconds },
                                set: { newVal in
                                    store.settings.keyboardSeekSeconds = max(1, min(300, newVal))
                                    store.saveSettings()
                                }
                            ),
                            format: .number
                        )
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(InfuseTheme.orange)
                        .frame(width: 44)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))

                        Text("sec")
                            .font(.system(size: 13))
                            .foregroundStyle(InfuseTheme.textSecondary)
                    }

                    Button {
                        store.settings.keyboardSeekSeconds = min(300, store.settings.keyboardSeekSeconds + 1)
                        store.saveSettings()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 28)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 8) {
                    ForEach([3, 4, 5, 10, 15, 30], id: \.self) { sec in
                        let selected = store.settings.keyboardSeekSeconds == sec
                        Button {
                            store.settings.keyboardSeekSeconds = sec
                            store.saveSettings()
                        } label: {
                            Text("\(sec)s")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(selected ? .black : .white.opacity(0.85))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(selected ? InfuseTheme.orange : Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().background(InfuseTheme.hairline).padding(.leading, 16)

            HStack {
                Text("Default Speed")
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                Spacer()
                Picker("", selection: binding(\.defaultSpeed)) {
                    Text("0.75×").tag(0.75)
                    Text("1.0×").tag(1.0)
                    Text("1.25×").tag(1.25)
                    Text("1.5×").tag(1.5)
                    Text("2.0×").tag(2.0)
                }
                .tint(InfuseTheme.orange)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .infuseCardSurface(cornerRadius: 14)
    }

    private var subtitlesCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Live Cinema Preview Box
            subtitlePreviewBox

            VStack(spacing: 0) {
                // Font Picker
                HStack {
                    Text("Font")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()
                    Picker("", selection: binding(\.subtitleFont)) {
                        ForEach(subtitleFonts, id: \.self) { font in
                            Text(fontDisplayLabel(font)).tag(font)
                        }
                    }
                    .tint(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                // Font Weight Slider (Light -> Black)
                VStack(alignment: .leading, spacing: 6) {
                    let weights = SubtitleWeight.allCases
                    let weightIdx = weights.firstIndex(of: store.settings.resolvedSubtitleWeight) ?? 1
                    HStack {
                        Text("Font Weight")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(store.settings.resolvedSubtitleWeight.displayLabel)
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(weightIdx) },
                            set: { newVal in
                                let clamped = max(0, min(weights.count - 1, Int(newVal.rounded())))
                                store.settings.subtitleWeight = weights[clamped].rawValue
                                store.saveSettings()
                            }
                        ),
                        in: 0...Double(weights.count - 1),
                        step: 1
                    )
                    .tint(InfuseTheme.orange)
                    HStack {
                        Text("Thin / Light")
                            .font(.system(size: 11.5))
                            .foregroundStyle(InfuseTheme.textSecondary)
                        Spacer()
                        Text("Black / Heavy")
                            .font(.system(size: 11.5))
                            .foregroundStyle(InfuseTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                // Size Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Size")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(String(format: "%.1f×", store.settings.subtitleScale))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                    }
                    Slider(value: binding(\.subtitleScale), in: 0.5...2.5, step: 0.1)
                        .tint(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                // Color Swatches
                HStack {
                    Text("Color")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()
                    HStack(spacing: 12) {
                        ForEach(subtitleColors, id: \.hex) { swatch in
                            let selected = store.settings.subtitleColorHex.uppercased() == swatch.hex.uppercased()
                            Button {
                                store.settings.subtitleColorHex = swatch.hex
                                store.saveSettings()
                            } label: {
                                Circle()
                                    .fill(InfuseTheme.color(fromHex: swatch.hex))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(selected ? InfuseTheme.orange : Color.white.opacity(0.25), lineWidth: selected ? 3 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                // Outline / Border Size Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Outline Thickness")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(String(format: "%.1f px", store.settings.subtitleBorderSize))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                    }
                    Slider(value: binding(\.subtitleBorderSize), in: 0.0...5.0, step: 0.5)
                        .tint(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                // Shadow Offset Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Drop Shadow")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(String(format: "%.1f px", store.settings.subtitleShadowOffset))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                    }
                    Slider(value: binding(\.subtitleShadowOffset), in: 0.0...5.0, step: 0.5)
                        .tint(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                // Vertical Position Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Vertical Position")
                            .font(.system(size: 16))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(store.settings.subtitlePosition)%")
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(InfuseTheme.orange)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(store.settings.subtitlePosition) },
                            set: { newVal in
                                store.settings.subtitlePosition = Int(newVal.rounded())
                                store.saveSettings()
                            }
                        ),
                        in: 50...100,
                        step: 1
                    )
                    .tint(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                HStack {
                    Text("Preferred Languages")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()
                    TextField("fa,en", text: binding(\.preferredLanguage))
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(InfuseTheme.orange)
                        .frame(width: 140)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .infuseCardSurface(cornerRadius: 14)

            Button {
                store.settings.subtitleScale = 1.0
                store.settings.subtitleFont = "Vazirmatn"
                store.settings.subtitleWeight = SubtitleWeight.regular.rawValue
                store.settings.subtitleColorHex = "#FFFFFF"
                store.settings.subtitleShadowOffset = 1.5
                store.settings.subtitleBorderSize = 2.0
                store.settings.subtitlePosition = 95
                store.saveSettings()
            } label: {
                HStack {
                    Text("Reset Subtitle Style to Defaults")
                        .foregroundStyle(InfuseTheme.orange)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .infuseCardSurface(cornerRadius: 14)
            }
            .buttonStyle(.plain)
        }
    }

    private var subtitlePreviewBox: some View {
        let fontSize = max(13, min(32, 18.0 * store.settings.subtitleScale))
        let color = InfuseTheme.color(fromHex: store.settings.subtitleColorHex)
        let posRatio = CGFloat(store.settings.subtitlePosition) / 100.0
        let sampleFont = store.settings.resolvedSubtitleWeight.previewFont(
            family: store.settings.subtitleFont,
            size: fontSize
        )

        return GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.16, blue: 0.28), Color(red: 0.06, green: 0.08, blue: 0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Text("زیرنویس فارسی نمونه · خانهٔ ستاره‌ها · Sample")
                    .font(sampleFont)
                    .foregroundStyle(color)
                    .shadow(
                        color: .black.opacity(store.settings.subtitleBorderSize > 0 ? 0.95 : 0),
                        radius: store.settings.subtitleBorderSize * 0.6,
                        x: 0,
                        y: 0
                    )
                    .shadow(
                        color: .black.opacity(store.settings.subtitleShadowOffset > 0 ? 0.85 : 0),
                        radius: 1.5,
                        x: store.settings.subtitleShadowOffset,
                        y: store.settings.subtitleShadowOffset
                    )
                    .position(
                        x: geo.size.width / 2,
                        y: max(28, min(geo.size.height - 20, geo.size.height * posRatio))
                    )
            }
        }
        .frame(height: 170)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
        )
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 0) {
                toggleRow("Fetch Online Artwork & Plots", isOn: binding(\.fetchOnlineMetadata))
                Divider().background(InfuseTheme.hairline).padding(.leading, 16)
                HStack {
                    Text("TMDB API Key (Optional)")
                        .font(.system(size: 16))
                        .foregroundStyle(.white)
                    Spacer()
                    TextField("Leave blank for built-in", text: binding(\.tmdbApiKey))
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(InfuseTheme.orange)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(maxWidth: 260)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .infuseCardSurface(cornerRadius: 14)

            Text("When TMDB API Key is left empty, Dim automatically fetches separate posters, transparent title logos, and 16:9 widescreen backdrops.")
                .font(.system(size: 13))
                .foregroundStyle(InfuseTheme.textSecondary)
                .padding(.horizontal, 6)
        }
    }

    private var libraryCard: some View {
        VStack(spacing: 16) {
            VStack(spacing: 0) {
                HStack {
                    Text("Indexed Items")
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(store.items.count)")
                        .foregroundStyle(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                HStack {
                    Text("Artwork Cache")
                        .foregroundStyle(.white)
                    Spacer()
                    Text(cacheSizeText)
                        .foregroundStyle(InfuseTheme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                Divider().background(InfuseTheme.hairline).padding(.leading, 16)

                Button {
                    Task {
                        await MetadataService.shared.clearCache()
                        refreshCacheSize()
                    }
                } label: {
                    HStack {
                        Text("Clear Artwork Cache")
                            .foregroundStyle(InfuseTheme.orange)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.plain)
            }
            .infuseCardSurface(cornerRadius: 14)

            VStack(spacing: 0) {
                Button {
                    if store.hasDemoItems {
                        store.clearDemoShowcase()
                    } else {
                        store.loadDemoShowcase()
                    }
                } label: {
                    HStack {
                        Text(store.hasDemoItems ? "Remove Demo Preview Titles" : "Load Demo Preview Titles")
                            .foregroundStyle(InfuseTheme.orange)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.plain)
            }
            .infuseCardSurface(cornerRadius: 14)
        }
    }

    private var aboutCard: some View {
        VStack(spacing: 0) {
            let appVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.6.0"
            infoRow("App", "Dim")
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Version", appVer)
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("UI Material", "Apple Liquid Glass (iOS 26+ Native)")
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Video Engine", "libmpv + Metal (MoltenVK gpu-next)")
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Widget App Group", DimWidgetStorage.diagnosticStatus)
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Supported Formats", "MKV, MP4, MOV, AVI, HEVC, AV1, DTS, ASS/SRT")
        }
        .infuseCardSurface(cornerRadius: 14)
    }

    private func fontDisplayLabel(_ font: String) -> String {
        switch font {
        case "Vazirmatn": return "Vazirmatn (Persian Pro)"
        case "Rubik": return "Rubik"
        default: return font
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .tint(InfuseTheme.orange)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.white)
            Spacer()
            Text(value).foregroundStyle(InfuseTheme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                store.settings[keyPath: keyPath] = newValue
                store.saveSettings()
            }
        )
    }

    private func refreshCacheSize() {
        Task {
            cacheSizeText = await MetadataService.shared.cacheSizeString()
        }
    }
}
