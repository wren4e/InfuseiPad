import SwiftUI
import UniformTypeIdentifiers

struct FilesSourcesView: View {
    @EnvironmentObject var store: LibraryStore

    enum RightPaneMode: Equatable {
        case addShare
        case browseSource(UUID)
        case recycleBin
    }

    @State private var mode: RightPaneMode = .addShare
    @State private var sharesExpanded = true

    @State private var showFolderPicker = false
    @State private var showSingleVideoPicker = false
    @State private var showWebDAVSheet = false
    @State private var showJellyfinSheet = false
    @State private var showURLSheet = false

    var body: some View {
        HStack(spacing: 12) {
            floatingSidebar
                .frame(width: 280)
                .padding(.vertical, 14)
                .padding(.leading, 14)

            rightDetailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 14)
                .padding(.trailing, 14)
        }
        .background(InfuseTheme.oledBlack.ignoresSafeArea())
        .infuseBackSwipe(isEnabled: mode != .addShare) {
            mode = .addShare
        }
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.addFolderBookmark(url) }
            }
        }
        .fileImporter(
            isPresented: $showSingleVideoPicker,
            allowedContentTypes: [.movie, .video, .item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.openSingleVideoFile(url, playImmediately: true) }
            }
        }
        .sheet(isPresented: $showWebDAVSheet) {
            AddWebDAVSheet()
        }
        .sheet(isPresented: $showJellyfinSheet) {
            AddJellyfinSheet()
        }
        .sheet(isPresented: $showURLSheet) {
            AddDirectURLSheet()
        }
    }

    // MARK: - Left Floating Sidebar (#262628 rounded card matching appstore-05-sources.jpg)
    private var floatingSidebar: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Files")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Task { await store.scanAllLocalSources() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(InfuseTheme.orange)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)

            // App Documents Quick Row
            if let docSource = store.sources.first(where: { $0.type == .appDocuments }) {
                let selected = (mode == .browseSource(docSource.id))
                Button {
                    mode = .browseSource(docSource.id)
                } label: {
                    HStack(spacing: 12) {
                        protocolIcon(text: "IPAD", color: Color(red: 0.48, green: 0.28, blue: 0.90), systemIcon: "folder.fill")
                        Text("Local Files")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(store.items(for: docSource).count)")
                            .font(.system(size: 13))
                            .foregroundStyle(InfuseTheme.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(selected ? InfuseTheme.surfaceSelected : Color.clear)
                }
                .buttonStyle(.plain)
            }

            // Recycle Bin Row
            let isTrashSelected = (mode == .recycleBin)
            Button {
                mode = .recycleBin
            } label: {
                HStack(spacing: 12) {
                    protocolIcon(text: "BIN", color: Color(red: 0.72, green: 0.18, blue: 0.24), systemIcon: "trash.fill")
                    Text("Recycle Bin")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("\(store.trashedItems.count)")
                        .font(.system(size: 13))
                        .foregroundStyle(InfuseTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(isTrashSelected ? InfuseTheme.surfaceSelected : Color.clear)
            }
            .buttonStyle(.plain)

            Divider().background(InfuseTheme.hairline)

            // Saved Shares Collapsible Header
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { sharesExpanded.toggle() }
            } label: {
                HStack {
                    Text("Saved Shares")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(InfuseTheme.textSecondary)
                    Spacer()
                    Image(systemName: sharesExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(InfuseTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)

            if sharesExpanded {
                // Active "Add..." row
                Button {
                    mode = .addShare
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(InfuseTheme.orange)
                            .frame(width: 26, height: 26)
                        Text("Add...")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(mode == .addShare ? InfuseTheme.surfaceSelected : Color.clear)
                }
                .buttonStyle(.plain)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(store.sources.filter { $0.type != .appDocuments }) { src in
                            let selected = (mode == .browseSource(src.id))
                            HStack(spacing: 8) {
                                Button {
                                    mode = .browseSource(src.id)
                                } label: {
                                    HStack(spacing: 12) {
                                        sourceBadge(for: src.type)
                                        Text(src.name)
                                            .font(.system(size: 15))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.removeSource(src)
                                    if mode == .browseSource(src.id) { mode = .addShare }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 12))
                                        .foregroundStyle(InfuseTheme.textMuted)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(selected ? InfuseTheme.surfaceSelected : Color.clear)

                            Divider().background(InfuseTheme.hairline).padding(.leading, 54)
                        }
                    }
                }
            }

            Spacer(minLength: 10)

            // Bottom Storage Meter Box (matching appstore-05-sources.jpg)
            let storage = store.deviceStorageInfo
            VStack(alignment: .leading, spacing: 6) {
                Text(storage.availableText)
                    .font(.system(size: 12))
                    .foregroundStyle(InfuseTheme.textSecondary)
                InfuseProgressBar(progress: storage.usedRatio, height: 4)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.bottom, 94)
        }
        .infuseGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Right Detail Pane
    @ViewBuilder
    private var rightDetailPane: some View {
        switch mode {
        case .addShare:
            addSharePane
        case .browseSource(let sourceId):
            if let source = store.sources.first(where: { $0.id == sourceId }) {
                sourceBrowserPane(source: source)
            } else {
                addSharePane
            }
        case .recycleBin:
            recycleBinPane
        }
    }

    private var recycleBinPane: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Recycle Bin")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if !store.trashedItems.isEmpty {
                    Button {
                        store.emptyRecycleBin()
                    } label: {
                        Label("Empty Bin", systemImage: "trash.slash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .infuseGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)

            if store.trashedItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "trash")
                        .font(.system(size: 42))
                        .foregroundStyle(InfuseTheme.textMuted)
                    Text("Recycle Bin is empty")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(InfuseTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(store.trashedItems) { record in
                            HStack(spacing: 14) {
                                Image(systemName: record.item.mediaType == .episode ? "tv" : "film")
                                    .font(.system(size: 20))
                                    .foregroundStyle(InfuseTheme.textSecondary)
                                    .frame(width: 44, height: 44)
                                    .background(InfuseTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.item.seriesTitle ?? record.item.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text("\(record.item.originalFilename) · \(record.movedToSystemTrash ? "Files → Recently Deleted" : "Dim Recycle Bin")")
                                        .font(.system(size: 12))
                                        .foregroundStyle(InfuseTheme.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Button("Restore") {
                                    store.restoreFromRecycleBin(record)
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(InfuseTheme.orange)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(InfuseTheme.orange.opacity(0.14), in: Capsule())
                                .buttonStyle(.plain)

                                Button {
                                    store.permanentlyDeleteFromRecycleBin(record)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().background(InfuseTheme.hairline).padding(.leading, 74)
                        }
                    }
                    .infuseCardSurface(cornerRadius: 14)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 130)
                }
            }
        }
    }

    private var addSharePane: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                Text("Add Share")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 10)

                // Local iPad Files Section
                VStack(alignment: .leading, spacing: 8) {
                    Text("Local Storage")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(InfuseTheme.textSecondary)
                        .padding(.leading, 12)

                    VStack(spacing: 0) {
                        addRowButton(
                            title: "Add Files Folder",
                            subtitle: "Select a folder from iPadOS Files (persisted)",
                            badge: "FILES",
                            color: Color(red: 0.45, green: 0.28, blue: 0.92),
                            systemIcon: "folder.badge.plus"
                        ) { showFolderPicker = true }

                        Divider().background(InfuseTheme.hairline).padding(.leading, 58)

                        addRowButton(
                            title: "Open Single Video",
                            subtitle: "Play MKV, MP4, HEVC, AVI directly from Files",
                            badge: "PLAY",
                            color: InfuseTheme.orange,
                            systemIcon: "play.rectangle.fill"
                        ) { showSingleVideoPicker = true }
                    }
                    .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                // Network & Media Servers Section
                VStack(alignment: .leading, spacing: 8) {
                    Text("Media Servers & Network")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(InfuseTheme.textSecondary)
                        .padding(.leading, 12)

                    VStack(spacing: 0) {
                        addRowButton(
                            title: "Add WebDAV",
                            subtitle: "Browse and stream directly from any WebDAV server",
                            badge: "DAV",
                            color: Color(red: 0.14, green: 0.56, blue: 0.94),
                            systemIcon: "server.rack"
                        ) { showWebDAVSheet = true }

                        Divider().background(InfuseTheme.hairline).padding(.leading, 58)

                        addRowButton(
                            title: "Add Jellyfin",
                            subtitle: "Connect to your Jellyfin server with posters & resume",
                            badge: "JF",
                            color: Color(red: 0.48, green: 0.25, blue: 0.85),
                            systemIcon: "play.tv"
                        ) { showJellyfinSheet = true }

                        Divider().background(InfuseTheme.hairline).padding(.leading, 58)

                        addRowButton(
                            title: "Add Direct Stream URL",
                            subtitle: "Paste HTTP / HTTPS / HLS / direct video link",
                            badge: "URL",
                            color: Color(red: 0.16, green: 0.68, blue: 0.36),
                            systemIcon: "link"
                        ) { showURLSheet = true }
                    }
                    .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Text("Tip: You can also drop movies directly into the \"Dim\" folder inside the iPadOS Files app.")
                    .font(.system(size: 13))
                    .foregroundStyle(InfuseTheme.textSecondary)
                    .padding(.horizontal, 12)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 130)
        }
    }

    private func sourceBrowserPane(source: SavedSource) -> some View {
        let sourceItems = store.items(for: source)
        return VStack(spacing: 14) {
            HStack {
                Text(source.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if source.type == .appDocuments || source.type == .localFolder {
                    Button {
                        Task { await store.scanFolderSource(source) }
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(InfuseTheme.orange)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .infuseGlass(in: Capsule(), interactive: true)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)

            if sourceItems.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "folder")
                        .font(.system(size: 42))
                        .foregroundStyle(InfuseTheme.textMuted)
                    Text("No video files found in this source")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(InfuseTheme.textSecondary)
                    if source.type == .appDocuments {
                        Text("Copy MKV/MP4 files into On My iPad → Dim in the Files app, then tap Rescan.")
                            .font(.system(size: 13))
                            .foregroundStyle(InfuseTheme.textMuted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 400)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(sourceItems) { item in
                            HStack(spacing: 14) {
                                Button {
                                    store.selectedDetailItem = item
                                } label: {
                                    HStack(spacing: 14) {
                                        ArtworkImageView(item: item, isBackdrop: true)
                                            .frame(width: 72, height: 42)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(store.settings.showFilenames ? item.originalFilename : item.title)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text("\(item.subtitleLine) · \(item.formattedFileSize)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(InfuseTheme.textSecondary)
                                        }
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.playItem(item)
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 26))
                                        .foregroundStyle(InfuseTheme.orange)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            Divider().background(InfuseTheme.hairline).padding(.leading, 102)
                        }
                    }
                    .background(InfuseTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 24)
                    .padding(.bottom, 130)
                }
            }
        }
    }

    private func addRowButton(title: String, subtitle: String, badge: String, color: Color, systemIcon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                protocolIcon(text: badge, color: color, systemIcon: systemIcon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(InfuseTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(InfuseTheme.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func protocolIcon(text: String, color: Color, systemIcon: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color)
                .frame(width: 28, height: 28)
            Image(systemName: systemIcon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private func sourceBadge(for type: MediaSourceType) -> some View {
        let color: Color = {
            switch type {
            case .appDocuments: return Color(red: 0.48, green: 0.28, blue: 0.90)
            case .localFolder: return Color(red: 0.45, green: 0.28, blue: 0.92)
            case .singleFile: return InfuseTheme.orange
            case .webdav: return Color(red: 0.14, green: 0.56, blue: 0.94)
            case .jellyfin: return Color(red: 0.48, green: 0.25, blue: 0.85)
            case .directURL: return Color(red: 0.16, green: 0.68, blue: 0.36)
            }
        }()
        return Text(type.badgeText)
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

// MARK: - Connection Sheets
private struct AddWebDAVSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = "WebDAV Server"
    @State private var url = "https://"
    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("Name", text: $name)
                    TextField("URL (http:// or https://)", text: $url)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section("Credentials (Optional)") {
                    TextField("Username", text: $username)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    SecureField("Password", text: $password)
                }
                if let errorMsg {
                    Section { Text(errorMsg).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Add WebDAV")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isLoading ? "Connecting…" : "Connect") {
                        isLoading = true
                        errorMsg = nil
                        Task {
                            do {
                                try await store.addWebDAVSource(name: name, urlString: url, username: username, password: password)
                                dismiss()
                            } catch {
                                errorMsg = error.localizedDescription
                            }
                            isLoading = false
                        }
                    }
                    .disabled(isLoading || url.count < 8)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct AddJellyfinSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Jellyfin"
    @State private var serverURL = "http://"
    @State private var username = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Jellyfin Server") {
                    TextField("Name", text: $name)
                    TextField("Server URL (e.g. http://192.168.1.10:8096)", text: $serverURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section("Account") {
                    TextField("Username", text: $username)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    SecureField("Password", text: $password)
                }
                if let errorMsg {
                    Section { Text(errorMsg).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Add Jellyfin")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isLoading ? "Signing in…" : "Connect") {
                        isLoading = true
                        errorMsg = nil
                        Task {
                            do {
                                try await store.addJellyfinSource(name: name, serverURL: serverURL, username: username, password: password)
                                dismiss()
                            } catch {
                                errorMsg = error.localizedDescription
                            }
                            isLoading = false
                        }
                    }
                    .disabled(isLoading || username.isEmpty || serverURL.count < 8)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct AddDirectURLSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Stream"
    @State private var urlString = "https://"

    var body: some View {
        NavigationStack {
            Form {
                Section("Video Stream") {
                    TextField("Title", text: $name)
                    TextField("Stream URL (.mp4, .mkv, .m3u8)", text: $urlString)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
            }
            .navigationTitle("Add Stream URL")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        store.addDirectStreamURL(name: name, urlString: urlString)
                        dismiss()
                    }
                    .disabled(urlString.count < 8)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
