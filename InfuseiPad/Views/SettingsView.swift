import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore

    enum Category: String, CaseIterable, Identifiable {
        case general = "General"
        case playback = "Playback"
        case metadata = "Metadata & Artwork"
        case library = "Library & Cache"
        case about = "About"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .playback: return "play.circle"
            case .metadata: return "photo.on.rectangle"
            case .library: return "play.square.stack"
            case .about: return "info.circle"
            }
        }
    }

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

            // INFUSE PRO Gradient Banner Card (matching appstore-06-profile.jpg)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("INFUSEiPAD")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("PRO")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.8), lineWidth: 1))
                }
                Text("libmpv · Metal · HDR · MKV/ASS")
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

            // Category Rows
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
                .padding(.bottom, 100)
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
            .padding(.bottom, 110)
        }
    }

    private var generalCard: some View {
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
        .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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

            Divider().background(InfuseTheme.hairline).padding(.leading, 16)

            HStack {
                Text("Subtitle Scale")
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                Spacer()
                Text(String(format: "%.1f×", store.settings.subtitleScale))
                    .foregroundStyle(InfuseTheme.orange)
                Stepper("", value: binding(\.subtitleScale), in: 0.6...1.8, step: 0.1)
                    .labelsHidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider().background(InfuseTheme.hairline).padding(.leading, 16)

            HStack {
                Text("Preferred Sub/Audio Langs")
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
        .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
            .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text("When TMDB API Key is left empty, InfuseiPad automatically falls back to built-in movie lookup + local video frame thumbnails.")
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
            .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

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
            .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var aboutCard: some View {
        VStack(spacing: 0) {
            infoRow("App", "InfuseiPad")
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Version", "0.2.0")
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Video Engine", "libmpv + Metal (MoltenVK gpu-next)")
            Divider().background(InfuseTheme.hairline).padding(.leading, 16)
            infoRow("Supported Formats", "MKV, MP4, MOV, AVI, HEVC, AV1, DTS, ASS/SRT")
        }
        .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
