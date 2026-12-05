import Foundation
import SwiftUI

@MainActor
final class LibraryStore: ObservableObject {
    @Published var items: [MediaItem] = []
    @Published var sources: [SavedSource] = []
    @Published var trashedItems: [TrashedMediaItem] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var isScanning: Bool = false
    @Published var statusMessage: String?

    @Published var activeTab: AppTab = .home
    @Published var selectedDetailItem: MediaItem?
    @Published var activePlaybackItem: MediaItem?
    @Published private(set) var unifiedEntries: [LibraryEntry] = []
    @Published private(set) var prioritizedSliderEntries: [LibraryEntry] = []

    private let settingsKey = "infuseipad_settings_v2"
    private let migratedVazirmatnKey = "didMigrateVazirmatnDefault_091"
    private let ioQueue = DispatchQueue(label: "dim.librarystore.io", qos: .utility)
    private var activeScopedURLs: [URL] = []
    private var widgetSyncTask: Task<Void, Never>?
    private var lastForegroundScanAt: Date = .distantPast
    private var pendingDeepLink: (host: String, itemId: String?, title: String?)?
    private var deepLinkPlayTask: Task<Void, Never>?

    private var storeURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("InfuseiPad", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("library_v2.json")
    }

    private var appDocumentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    private var recycleBinDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("InfuseiPad/RecycleBin", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private struct PersistedState: Codable {
        var items: [MediaItem]
        var sources: [SavedSource]
        var trashedItems: [TrashedMediaItem] = []

        init(items: [MediaItem], sources: [SavedSource], trashedItems: [TrashedMediaItem]) {
            self.items = items
            self.sources = sources
            self.trashedItems = trashedItems
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = try c.decodeIfPresent([MediaItem].self, forKey: .items) ?? []
            sources = try c.decodeIfPresent([SavedSource].self, forKey: .sources) ?? []
            trashedItems = try c.decodeIfPresent([TrashedMediaItem].self, forKey: .trashedItems) ?? []
        }
    }

    init() {
        loadSettings()
        loadState()
        ensureAppDocumentsSource()
        rebuildDerivedEntries()
        scheduleWidgetSync(delayNanoseconds: 500_000_000)
        Task(priority: .utility) {
            await scanAllLocalSources()
            attemptPendingDeepLink()
            await prefetchCachedArtwork()
            await backfillMissingLogos()
            scheduleWidgetSync(delayNanoseconds: 500_000_000)
        }
    }

    func refreshLocalFilesOnForeground() {
        let now = Date()
        guard !isScanning, now.timeIntervalSince(lastForegroundScanAt) >= 3.0 else { return }
        lastForegroundScanAt = now
        Task(priority: .utility) {
            await scanAllLocalSources()
        }
    }

    // MARK: - Persistence
    func loadSettings() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        }
        if !UserDefaults.standard.bool(forKey: migratedVazirmatnKey) {
            UserDefaults.standard.set(true, forKey: migratedVazirmatnKey)
            if settings.subtitleFont == "Geeza Pro" || settings.subtitleFont == "Rubik" {
                settings.subtitleFont = "Vazirmatn"
                if let encoded = try? JSONEncoder().encode(settings) {
                    UserDefaults.standard.set(encoded, forKey: settingsKey)
                }
            }
        }
    }

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
        rebuildDerivedEntries()
    }

    func loadState() {
        guard let data = try? Data(contentsOf: storeURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        items = state.items
        sources = state.sources
        trashedItems = state.trashedItems
        rebuildDerivedEntries()
    }

    func saveState(syncWidget: Bool = true) {
        rebuildDerivedEntries()
        persistStateQuietly()
        if syncWidget {
            scheduleWidgetSync(delayNanoseconds: 600_000_000)
        }
    }

    private func persistStateQuietly() {
        let state = PersistedState(items: items, sources: sources, trashedItems: trashedItems)
        let targetURL = storeURL
        if let data = try? JSONEncoder().encode(state) {
            ioQueue.async {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    func scheduleWidgetSync(delayNanoseconds: UInt64 = 250_000_000) {
        widgetSyncTask?.cancel()
        let orderedEntries = prioritizedSliderEntries
        widgetSyncTask = Task {
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
                if Task.isCancelled { return }
            }
            await WidgetSyncService.sync(entries: orderedEntries)
        }
    }

    func handleDeepLink(host: String? = "detail", itemId: String?, fallbackTitle: String? = nil) {
        let normalizedHost = (host?.isEmpty == false ? host! : "detail").lowercased()
        if normalizedHost == "home" {
            pendingDeepLink = nil
            deepLinkPlayTask?.cancel()
            activePlaybackItem = nil
            selectedDetailItem = nil
            activeTab = .home
            return
        }
        pendingDeepLink = (normalizedHost, itemId, fallbackTitle)
        attemptPendingDeepLink()
    }

    private func attemptPendingDeepLink() {
        guard let pending = pendingDeepLink,
              let resolved = resolveDeepLinkItem(itemId: pending.itemId, fallbackTitle: pending.title) else {
            return
        }
        pendingDeepLink = nil
        deepLinkPlayTask?.cancel()
        activeTab = .home
        selectedDetailItem = resolved

        guard pending.host == "play" else {
            activePlaybackItem = nil
            return
        }

        if activePlaybackItem != nil && activePlaybackItem?.id != resolved.id {
            activePlaybackItem = nil
        }

        deepLinkPlayTask = Task { @MainActor [weak self] in
            // Allow SwiftUI's window hierarchy to attach on cold launch before presenting fullScreenCover
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            let fresh = self.items.first(where: { $0.id == resolved.id }) ?? resolved
            self.playItem(fresh)
        }
    }

    private func resolveDeepLinkItem(itemId: String?, fallbackTitle: String?) -> MediaItem? {
        if let itemId, !itemId.isEmpty {
            if let exact = items.first(where: { $0.id == itemId }) {
                return exact
            }
            // Handle local file container UUID drift across reinstalls/refreshes
            if itemId.hasPrefix("local_") {
                let rawPath = String(itemId.dropFirst("local_".count))
                let filename = URL(fileURLWithPath: rawPath).lastPathComponent
                if !filename.isEmpty,
                   let matched = items.first(where: { $0.originalFilename == filename }) {
                    return matched
                }
            }
        }
        if let title = fallbackTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            if let entryMatch = unifiedEntries.first(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) {
                return entryMatch.primaryItem
            }
            if let itemMatch = items.first(where: { ($0.seriesTitle ?? $0.title).caseInsensitiveCompare(title) == .orderedSame }) {
                return itemMatch
            }
        }
        return nil
    }

    private func ensureAppDocumentsSource() {
        if let idx = sources.firstIndex(where: { $0.type == .appDocuments }) {
            if sources[idx].name == "On My iPad · InfuseiPad" {
                sources[idx].name = "On My iPad · Dim"
                saveState()
            }
        } else {
            let src = SavedSource(name: "On My iPad · Dim", type: .appDocuments, urlString: appDocumentsURL.absoluteString)
            sources.insert(src, at: 0)
            saveState()
        }
    }

    // MARK: - Unified Entries (Memoized to avoid sorting/grouping on every render)
    func rebuildDerivedEntries() {
        let entries = buildUnifiedEntries(from: items)
        unifiedEntries = entries
        let cutoff = Date().addingTimeInterval(-3 * 24 * 60 * 60)
        let recent = entries.filter { $0.dateAdded >= cutoff }.sorted { $0.dateAdded > $1.dateAdded }
        let older = entries.filter { $0.dateAdded < cutoff }
        prioritizedSliderEntries = recent + older
    }

    func orderedSliderIDs(existingOrder: [String], forceReshuffle: Bool) -> [String] {
        let cutoff = Date().addingTimeInterval(-3 * 24 * 60 * 60)
        let all = unifiedEntries
        guard !all.isEmpty else { return [] }

        let recentIDs = all
            .filter { $0.dateAdded >= cutoff }
            .sorted { $0.dateAdded > $1.dateAdded }
            .map(\.id)
        let recentSet = Set(recentIDs)

        let olderIDs = all
            .filter { !recentSet.contains($0.id) }
            .map(\.id)
        let olderSet = Set(olderIDs)

        let orderedOlder: [String]
        if forceReshuffle || existingOrder.isEmpty {
            orderedOlder = olderIDs.shuffled()
        } else {
            let keptOlder = existingOrder.filter { olderSet.contains($0) }
            let keptSet = Set(keptOlder)
            let newOlder = olderIDs.filter { !keptSet.contains($0) }.shuffled()
            orderedOlder = keptOlder + newOlder
        }

        return recentIDs + orderedOlder
    }

    func buildUnifiedEntries(from sourceItems: [MediaItem]) -> [LibraryEntry] {
        var movies: [LibraryEntry] = []
        var seriesBuckets: [String: [MediaItem]] = [:]

        for item in sourceItems {
            if item.mediaType == .episode {
                let rawKey = (item.seriesTitle ?? item.title)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let key = rawKey.isEmpty ? item.id : rawKey
                seriesBuckets[key, default: []].append(item)
            } else {
                movies.append(.movie(item))
            }
        }

        let seriesEntries: [LibraryEntry] = seriesBuckets.map { key, eps in
            let sortedEps = eps.sorted { ($0.season ?? 0, $0.episode ?? 0, $0.originalFilename) < ($1.season ?? 0, $1.episode ?? 0, $1.originalFilename) }
            let displayTitle = sortedEps.first?.seriesTitle ?? sortedEps.first?.title ?? "Series"
            return .series(SeriesGroup(id: key, title: displayTitle, episodes: sortedEps))
        }

        return sortedEntries(movies + seriesEntries)
    }

    func sortedEntries(_ list: [LibraryEntry]) -> [LibraryEntry] {
        switch settings.sortOrder {
        case SortOrderOption.dateAdded.rawValue:
            return list.sorted { $0.dateAdded > $1.dateAdded }
        case SortOrderOption.year.rawValue:
            return list.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
        default:
            return list.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    var allGenres: [String] {
        let set = Set(items.flatMap { $0.genres })
        if set.isEmpty {
            return ["Action", "Adventure", "Animation", "Comedy", "Drama", "Sci-Fi", "Thriller"]
        }
        return set.sorted()
    }

    func episodesForSeries(of item: MediaItem) -> [MediaItem] {
        let key = (item.seriesTitle ?? item.title).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items
            .filter { $0.mediaType == .episode && ($0.seriesTitle ?? $0.title).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }
            .sorted { ($0.season ?? 0, $0.episode ?? 0, $0.originalFilename) < ($1.season ?? 0, $1.episode ?? 0, $1.originalFilename) }
    }

    func nextEpisode(after item: MediaItem) -> MediaItem? {
        guard item.mediaType == .episode else { return nil }
        let eps = episodesForSeries(of: item)
        guard let idx = eps.firstIndex(where: { $0.id == item.id }),
              idx + 1 < eps.count else {
            return nil
        }
        return eps[idx + 1]
    }

    func items(for source: SavedSource) -> [MediaItem] {
        items.filter { $0.sourceId == source.id }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    // MARK: - Storage Gauge
    var deviceStorageInfo: (availableText: String, usedRatio: Double) {
        do {
            let attrs = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
            let total = (attrs[.systemSize] as? NSNumber)?.doubleValue ?? 1
            let free = (attrs[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0
            let availStr = ByteCountFormatter.string(fromByteCount: Int64(free), countStyle: .file)
            let ratio = max(0.05, min(1.0, (total - free) / max(total, 1)))
            return ("\(availStr) available", ratio)
        } catch {
            return ("Storage ready", 0.35)
        }
    }

    // MARK: - Actions on Items
    func toggleWatched(_ id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isWatched.toggle()
        if items[idx].isWatched { items[idx].watchedSeconds = items[idx].duration }
        else { items[idx].watchedSeconds = 0 }
        refreshSelectedIfNeeded(items[idx])
        saveState()
    }

    func toggleFavorite(_ id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isFavorite.toggle()
        refreshSelectedIfNeeded(items[idx])
        saveState()
    }

    func toggleBookmark(_ id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isBookmarked.toggle()
        refreshSelectedIfNeeded(items[idx])
        saveState()
    }

    func updateProgress(itemId: String, position: Double, duration: Double, syncWidget: Bool = false) {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        let wasWatched = items[idx].isWatched
        if duration > 5 { items[idx].duration = duration }
        items[idx].watchedSeconds = max(0, position)
        items[idx].lastPlayed = Date()
        if items[idx].duration > 10 && position / items[idx].duration >= 0.94 {
            items[idx].isWatched = true
        }
        refreshSelectedIfNeeded(items[idx])
        if syncWidget || wasWatched != items[idx].isWatched {
            saveState(syncWidget: syncWidget)
        } else {
            persistStateQuietly()
        }
    }

    private func refreshSelectedIfNeeded(_ updated: MediaItem) {
        if selectedDetailItem?.id == updated.id {
            selectedDetailItem = updated
        }
    }

    func preparePlaybackAccess(for item: MediaItem) {
        // Re-activate security-scoped access for local folders if needed
        if let srcId = item.sourceId, let src = sources.first(where: { $0.id == srcId }),
           let data = src.bookmarkData {
            var stale = false
            if let folderURL = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
                if folderURL.startAccessingSecurityScopedResource() {
                    activeScopedURLs.append(folderURL)
                }
            }
        }
        if let local = item.localFileURLString, let u = URL(string: local), u.isFileURL {
            _ = u.startAccessingSecurityScopedResource()
        }
    }

    func playItem(_ item: MediaItem) {
        preparePlaybackAccess(for: item)
        activePlaybackItem = item
    }

    // MARK: - Importing Local Files & Folders
    func addFolderBookmark(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            let name = url.lastPathComponent.isEmpty ? "Local Folder" : url.lastPathComponent
            let src = SavedSource(name: name, type: .localFolder, bookmarkData: bookmark, urlString: url.absoluteString)
            sources.append(src)
            saveState()
            await scanFolderSource(src)
        } catch {
            statusMessage = "Could not save folder bookmark: \(error.localizedDescription)"
        }
    }

    func openSingleVideoFile(_ url: URL, playImmediately: Bool = true) async {
        _ = url.startAccessingSecurityScopedResource()
        let item = buildMediaItem(from: url, sourceId: nil)
        upsertItems([item])
        saveState()
        if playImmediately {
            activePlaybackItem = item
        }
        await enrichItemMetadata(itemId: item.id)
    }

    func scanAllLocalSources() async {
        isScanning = true
        lastForegroundScanAt = Date()
        defer { isScanning = false }

        for src in sources where src.type == .appDocuments || src.type == .localFolder {
            await scanFolderSource(src)
        }
    }

    func scanFolderSource(_ source: SavedSource) async {
        var targetURL: URL?
        var needStop = false

        if source.type == .appDocuments {
            targetURL = appDocumentsURL
        } else if let data = source.bookmarkData {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
                needStop = resolved.startAccessingSecurityScopedResource()
                targetURL = resolved
            }
        }

        guard let folder = targetURL else { return }
        defer { if needStop { folder.stopAccessingSecurityScopedResource() } }

        // Only prune missing files once we verify the folder itself is currently mounted & readable
        let folderIsReachable = FileManager.default.fileExists(atPath: folder.path)
            && ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil)

        var found: [MediaItem] = []
        var didEnumerate = false
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        if folderIsReachable,
           let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
            didEnumerate = true
            while let fileURL = enumerator.nextObject() as? URL {
                if FilenameParser.isVideoFile(fileURL) {
                    found.append(buildMediaItem(from: fileURL, sourceId: source.id))
                }
            }
        }

        if folderIsReachable && didEnumerate {
            pruneMissingItems(for: source, found: found)
        }

        upsertItems(found)
        if let idx = sources.firstIndex(where: { $0.id == source.id }) {
            sources[idx].itemCount = items(for: sources[idx]).count
        }
        saveState()

        // Enrich any items missing artwork or missing a 16:9 backdrop frame
        let missing = items.filter { $0.posterURLString == nil && $0.backdropPath == nil }
        for item in missing.prefix(40) {
            await enrichItemMetadata(itemId: item.id)
        }
        let missingBackdrop = items.filter { $0.backdropURLString == nil && $0.backdropPath == nil }
        for item in missingBackdrop.prefix(12) {
            await ensureFallbackBackdropFrame(itemId: item.id)
        }
        await prefetchCachedArtwork()
    }

    private func pruneMissingItems(for source: SavedSource, found: [MediaItem]) {
        let foundIDs = Set(found.map(\.id))
        let foundStandardPaths: Set<String> = Set(found.compactMap {
            guard let s = $0.localFileURLString, let u = URL(string: s) else { return nil }
            return u.standardizedFileURL.path
        })
        let foundDocRelPaths: Set<String> = source.type == .appDocuments
            ? Set(found.compactMap { documentsRelativeSubpath($0.localFileURLString) })
            : []

        var removedItems: [MediaItem] = []
        items.removeAll { existing in
            guard !existing.isDemo else { return false }
            let belongsToSource: Bool = {
                if existing.sourceId == source.id { return true }
                if source.type == .appDocuments, existing.sourceId == nil,
                   documentsRelativeSubpath(existing.localFileURLString) != nil {
                    return true
                }
                return false
            }()
            guard belongsToSource else { return false }
            guard existing.localFileURLString != nil else { return false }

            if foundIDs.contains(existing.id) { return false }
            if let s = existing.localFileURLString, let u = URL(string: s),
               foundStandardPaths.contains(u.standardizedFileURL.path) {
                return false
            }
            if source.type == .appDocuments,
               let rel = documentsRelativeSubpath(existing.localFileURLString),
               foundDocRelPaths.contains(rel) {
                return false
            }

            removedItems.append(existing)
            return true
        }

        if let sel = selectedDetailItem, removedItems.contains(where: { $0.id == sel.id }) {
            if sel.mediaType == .episode {
                let remaining = episodesForSeries(of: sel)
                selectedDetailItem = remaining.first
            } else {
                selectedDetailItem = nil
            }
        }
    }

    private func documentsRelativeSubpath(_ urlString: String?) -> String? {
        guard let urlString, let url = URL(string: urlString), url.isFileURL else { return nil }
        let path = url.standardizedFileURL.path
        if let range = path.range(of: "/Documents/") {
            return String(path[range.upperBound...])
        }
        let docPath = appDocumentsURL.standardizedFileURL.path
        if path.hasPrefix(docPath + "/") {
            return String(path.dropFirst(docPath.count + 1))
        }
        return nil
    }

    // MARK: - Network Sources (WebDAV / Jellyfin / Direct URL)
    func addWebDAVSource(name: String, urlString: String, username: String, password: String) async throws {
        let entries = try await NetworkSourceService.listWebDAV(urlString: urlString, username: username, password: password)
        let src = SavedSource(name: name, type: .webdav, urlString: urlString, username: username, password: password, itemCount: entries.filter { !$0.isDirectory }.count)
        sources.append(src)
        let mapped = entries.filter { !$0.isDirectory }.map { entry in
            buildRemoteMediaItem(entry: entry, sourceId: src.id)
        }
        upsertItems(mapped)
        saveState()
        for item in mapped.prefix(16) {
            await enrichItemMetadata(itemId: item.id)
        }
    }

    func addJellyfinSource(name: String, serverURL: String, username: String, password: String) async throws {
        let auth = try await NetworkSourceService.authenticateJellyfin(serverURL: serverURL, username: username, password: password)
        let entries = try await NetworkSourceService.fetchJellyfinLibrary(serverURL: serverURL, userId: auth.userId, token: auth.token)
        let src = SavedSource(name: name, type: .jellyfin, username: username, serverURL: serverURL, userId: auth.userId, accessToken: auth.token, itemCount: entries.count)
        sources.append(src)
        let mapped = entries.map { buildRemoteMediaItem(entry: $0, sourceId: src.id) }
        upsertItems(mapped)
        saveState()
    }

    func addDirectStreamURL(name: String, urlString: String) {
        let src = SavedSource(name: name, type: .directURL, urlString: urlString, itemCount: 1)
        sources.append(src)
        let parsed = FilenameParser.parse(name)
        let item = MediaItem(
            id: "url_\(urlString)",
            sourceId: src.id,
            title: parsed.title.isEmpty ? name : parsed.title,
            originalFilename: name,
            mediaType: parsed.mediaType,
            resolutionBadge: parsed.resolutionBadge,
            codecBadge: parsed.codecBadge,
            streamURLString: urlString
        )
        upsertItems([item])
        saveState()
    }

    func removeSource(_ source: SavedSource) {
        sources.removeAll { $0.id == source.id }
        items.removeAll { $0.sourceId == source.id }
        saveState()
    }

    // MARK: - Recycle Bin (iPadOS Trash / In-App Recycle Bin)
    @discardableResult
    func moveToRecycleBin(_ targets: [MediaItem]) -> Bool {
        var movedAny = false
        for target in targets {
            var trashedURLString: String? = nil
            var usedSystemTrash = false

            if let localStr = target.localFileURLString, let fileURL = URL(string: localStr), fileURL.isFileURL {
                let folderScope = startFolderScope(for: target)
                let fileScope = fileURL.startAccessingSecurityScopedResource()
                defer {
                    if fileScope { fileURL.stopAccessingSecurityScopedResource() }
                    if let folderScope { folderScope.stopAccessingSecurityScopedResource() }
                }

                if FileManager.default.fileExists(atPath: fileURL.path) {
                    var resultingURL: NSURL?
                    do {
                        try FileManager.default.trashItem(at: fileURL, resultingItemURL: &resultingURL)
                        usedSystemTrash = true
                        trashedURLString = (resultingURL as URL?)?.absoluteString
                        movedAny = true
                    } catch {
                        let dest = recycleBinDirectory.appendingPathComponent("\(UUID().uuidString)_\(fileURL.lastPathComponent)")
                        do {
                            try FileManager.default.moveItem(at: fileURL, to: dest)
                            trashedURLString = dest.absoluteString
                            movedAny = true
                        } catch {
                            statusMessage = "Could not delete file: \(error.localizedDescription)"
                            continue
                        }
                    }
                } else {
                    movedAny = true
                }
            } else {
                movedAny = true
            }

            let record = TrashedMediaItem(
                item: target,
                trashedFileURLString: trashedURLString,
                movedToSystemTrash: usedSystemTrash,
                deletedAt: Date()
            )
            trashedItems.insert(record, at: 0)
            items.removeAll { $0.id == target.id }
            if selectedDetailItem?.id == target.id {
                selectedDetailItem = nil
            }
        }

        for idx in sources.indices {
            sources[idx].itemCount = items(for: sources[idx]).count
        }
        saveState()
        return movedAny
    }

    func restoreFromRecycleBin(_ record: TrashedMediaItem) {
        if let trashedStr = record.trashedFileURLString,
           let trashedURL = URL(string: trashedStr),
           trashedURL.isFileURL,
           FileManager.default.fileExists(atPath: trashedURL.path),
           let origStr = record.item.localFileURLString,
           let origURL = URL(string: origStr),
           origURL.isFileURL {
            let folderScope = startFolderScope(for: record.item)
            defer { if let folderScope { folderScope.stopAccessingSecurityScopedResource() } }
            try? FileManager.default.moveItem(at: trashedURL, to: origURL)
        }
        if !items.contains(where: { $0.id == record.item.id }) {
            items.append(record.item)
        }
        trashedItems.removeAll { $0.id == record.id }
        for idx in sources.indices {
            sources[idx].itemCount = items(for: sources[idx]).count
        }
        saveState()
    }

    func permanentlyDeleteFromRecycleBin(_ record: TrashedMediaItem) {
        if let trashedStr = record.trashedFileURLString,
           let trashedURL = URL(string: trashedStr),
           trashedURL.isFileURL,
           !record.movedToSystemTrash {
            try? FileManager.default.removeItem(at: trashedURL)
        }
        trashedItems.removeAll { $0.id == record.id }
        saveState()
    }

    func emptyRecycleBin() {
        for record in trashedItems {
            if let trashedStr = record.trashedFileURLString,
               let trashedURL = URL(string: trashedStr),
               trashedURL.isFileURL,
               !record.movedToSystemTrash {
                try? FileManager.default.removeItem(at: trashedURL)
            }
        }
        trashedItems.removeAll()
        saveState()
    }

    private func startFolderScope(for item: MediaItem) -> URL? {
        guard let srcId = item.sourceId,
              let src = sources.first(where: { $0.id == srcId }),
              let data = src.bookmarkData else { return nil }
        var stale = false
        guard let folderURL = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
              folderURL.startAccessingSecurityScopedResource() else {
            return nil
        }
        return folderURL
    }

    // MARK: - Demo Preview Showcase (optional for immediate UI inspection)
    var hasDemoItems: Bool {
        items.contains(where: { $0.isDemo })
    }

    func loadDemoShowcase() {
        clearDemoShowcase()
        let sampleStream = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4"
        var demos: [MediaItem] = []

        for ep in 1...10 {
            demos.append(MediaItem(
                id: "demo_madmen_s1e\(ep)",
                title: "Mad Men",
                originalFilename: String(format: "Mad.Men.S01E%02d.1080p.HEVC.mkv", ep),
                mediaType: .episode,
                seriesTitle: "Mad Men",
                season: 1,
                episode: ep,
                year: 2007,
                genres: ["Drama"],
                duration: 2880,
                watchedSeconds: ep == 1 ? 2880 : (ep == 2 ? 99 : 0),
                isWatched: ep == 1,
                isFavorite: true,
                resolutionBadge: "1080p",
                codecBadge: "HEVC · DTS",
                contentRating: "TV-14",
                ratingText: "8.7",
                streamURLString: sampleStream,
                fileSizeBytes: 2_350_000_000,
                lastPlayed: ep == 2 ? Date() : nil,
                isDemo: true
            ))
        }

        demos.append(contentsOf: [
            MediaItem(
                id: "demo_dune",
                title: "Dune: Part Two",
                originalFilename: "Dune.Part.Two.2024.2160p.HDR.Atmos.mkv",
                mediaType: .movie,
                year: 2024,
                overview: "Paul Atreides unites with Chani and the Fremen while seeking revenge against the conspirators who destroyed his family. Facing a choice between the love of his life and the fate of the universe.",
                genres: ["Sci-Fi", "Adventure"],
                duration: 9960,
                watchedSeconds: 3120,
                isFavorite: true,
                resolutionBadge: "4K",
                codecBadge: "HEVC · HDR · Atmos",
                contentRating: "PG-13",
                ratingText: "8.5",
                streamURLString: sampleStream,
                fileSizeBytes: 42_300_000_000,
                lastPlayed: Date().addingTimeInterval(-3600),
                isDemo: true
            ),
            MediaItem(
                id: "demo_bladerunner",
                title: "Blade Runner 2049",
                originalFilename: "Blade.Runner.2049.2017.2160p.DV.DTS.mkv",
                mediaType: .movie,
                year: 2017,
                overview: "Young Blade Runner K's discovery of a long-buried secret leads him to track down former Blade Runner Rick Deckard, who's been missing for thirty years.",
                genres: ["Sci-Fi", "Thriller"],
                duration: 9840,
                watchedSeconds: 6100,
                isFavorite: true,
                isBookmarked: true,
                resolutionBadge: "4K",
                codecBadge: "DV · DTS-HD",
                contentRating: "R",
                ratingText: "8.0",
                streamURLString: sampleStream,
                fileSizeBytes: 58_700_000_000,
                lastPlayed: Date().addingTimeInterval(-7200),
                isDemo: true
            ),
            MediaItem(
                id: "demo_inception",
                title: "Inception",
                originalFilename: "Inception.2010.1080p.BluRay.x264.mkv",
                mediaType: .movie,
                year: 2010,
                overview: "A thief who steals corporate secrets through the use of dream-sharing technology is given the inverse task of planting an idea into the mind of a C.E.O.",
                genres: ["Action", "Sci-Fi", "Thriller"],
                duration: 8880,
                watchedSeconds: 0,
                isWatched: false,
                resolutionBadge: "1080p",
                codecBadge: "H.264 · DTS",
                contentRating: "PG-13",
                ratingText: "8.8",
                streamURLString: sampleStream,
                fileSizeBytes: 14_800_000_000,
                isDemo: true
            ),
            MediaItem(
                id: "demo_spiderverse",
                title: "Spider-Man: Across the Spider-Verse",
                originalFilename: "Spider.Man.Across.The.Spider.Verse.2023.2160p.HDR.mkv",
                mediaType: .movie,
                year: 2023,
                overview: "Miles Morales catapults across the Multiverse, where he encounters a team of Spider-People charged with protecting its very existence.",
                genres: ["Animation", "Action", "Adventure"],
                duration: 8400,
                watchedSeconds: 1927,
                isFavorite: true,
                resolutionBadge: "4K",
                codecBadge: "HEVC · Dolby",
                contentRating: "PG",
                ratingText: "8.6",
                streamURLString: sampleStream,
                fileSizeBytes: 28_400_000_000,
                lastPlayed: Date().addingTimeInterval(-10000),
                isDemo: true
            ),
            MediaItem(
                id: "demo_interstellar",
                title: "Interstellar",
                originalFilename: "Interstellar.2014.2160p.IMAX.HDR.mkv",
                mediaType: .movie,
                year: 2014,
                overview: "A team of explorers travel through a wormhole in space in an attempt to ensure humanity's survival.",
                genres: ["Sci-Fi", "Drama"],
                duration: 10140,
                watchedSeconds: 10140,
                isWatched: true,
                resolutionBadge: "4K",
                codecBadge: "HEVC · HDR",
                contentRating: "PG-13",
                ratingText: "8.7",
                streamURLString: sampleStream,
                fileSizeBytes: 61_200_000_000,
                isDemo: true
            )
        ])
        upsertItems(demos)
        saveState()
        Task {
            for d in demos {
                await enrichItemMetadata(itemId: d.id)
            }
        }
    }

    func clearDemoShowcase() {
        items.removeAll { $0.isDemo }
        saveState()
    }

    // MARK: - Helpers
    private func buildMediaItem(from url: URL, sourceId: UUID?) -> MediaItem {
        let filename = url.lastPathComponent
        var parentFolders: [String] = []
        let parent = url.deletingLastPathComponent()
        let grandParent = parent.deletingLastPathComponent()
        if !grandParent.lastPathComponent.isEmpty && grandParent.lastPathComponent != "/" {
            parentFolders.append(grandParent.lastPathComponent)
        }
        if !parent.lastPathComponent.isEmpty && parent.lastPathComponent != "/" {
            parentFolders.append(parent.lastPathComponent)
        }

        let parsed = FilenameParser.parse(filename, parentFolders: parentFolders)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        return MediaItem(
            id: "local_\(url.path)",
            sourceId: sourceId,
            title: parsed.title,
            originalFilename: filename,
            mediaType: parsed.mediaType,
            seriesTitle: parsed.mediaType == .episode ? parsed.title : nil,
            season: parsed.season,
            episode: parsed.episode,
            episodeTitle: parsed.episodeTitle,
            year: parsed.year,
            resolutionBadge: parsed.resolutionBadge,
            codecBadge: parsed.codecBadge,
            localFileURLString: url.absoluteString,
            fileSizeBytes: size
        )
    }

    private func buildRemoteMediaItem(entry: RemoteMediaEntry, sourceId: UUID) -> MediaItem {
        let parsed = FilenameParser.parse(entry.name)
        return MediaItem(
            id: "remote_\(entry.urlString)",
            sourceId: sourceId,
            title: parsed.title,
            originalFilename: entry.name,
            mediaType: parsed.mediaType,
            seriesTitle: parsed.mediaType == .episode ? parsed.title : nil,
            season: parsed.season,
            episode: parsed.episode,
            year: entry.year ?? parsed.year,
            overview: entry.overview,
            duration: entry.duration,
            resolutionBadge: parsed.resolutionBadge,
            codecBadge: parsed.codecBadge,
            posterURLString: entry.posterURLString,
            backdropURLString: entry.backdropURLString,
            streamURLString: entry.urlString,
            streamHeaders: entry.headers,
            fileSizeBytes: entry.sizeBytes
        )
    }

    private func upsertItems(_ newItems: [MediaItem]) {
        for item in newItems {
            let matchIdx = items.firstIndex(where: { $0.id == item.id }) ?? items.firstIndex(where: {
                $0.sourceId == item.sourceId &&
                $0.originalFilename == item.originalFilename &&
                $0.fileSizeBytes == item.fileSizeBytes
            })
            if let idx = matchIdx {
                // Keep user progress/flags and previously enriched metadata across launches
                let old = items[idx]
                var updated = item
                updated.title = old.title.isEmpty ? item.title : old.title
                updated.seriesTitle = old.seriesTitle ?? item.seriesTitle
                updated.episodeTitle = old.episodeTitle ?? item.episodeTitle
                updated.year = old.year ?? item.year
                updated.contentRating = old.contentRating ?? item.contentRating
                updated.ratingText = old.ratingText ?? item.ratingText
                updated.dateAdded = old.dateAdded
                updated.watchedSeconds = old.watchedSeconds
                updated.isWatched = old.isWatched
                updated.isFavorite = old.isFavorite
                updated.isBookmarked = old.isBookmarked
                updated.lastPlayed = old.lastPlayed
                updated.overview = old.overview ?? item.overview
                updated.posterURLString = old.posterURLString ?? item.posterURLString
                updated.backdropURLString = old.backdropURLString ?? item.backdropURLString
                updated.episodeStillURLString = old.episodeStillURLString ?? item.episodeStillURLString
                updated.logoURLString = old.logoURLString ?? item.logoURLString
                updated.posterPath = old.posterPath ?? item.posterPath
                updated.backdropPath = old.backdropPath ?? item.backdropPath
                updated.seasonPosterURLStrings = old.seasonPosterURLStrings ?? item.seasonPosterURLStrings
                updated.seasonBackdropURLStrings = old.seasonBackdropURLStrings ?? item.seasonBackdropURLStrings
                updated.posterCandidates = old.posterCandidates ?? item.posterCandidates
                updated.backdropCandidates = old.backdropCandidates ?? item.backdropCandidates
                updated.hasCustomPoster = old.hasCustomPoster
                updated.hasCustomBackdrop = old.hasCustomBackdrop
                if old.duration > 0 { updated.duration = old.duration }
                if !old.genres.isEmpty { updated.genres = old.genres }
                items[idx] = updated
            } else {
                items.append(item)
            }
        }
    }

    func prefetchCachedArtwork() async {
        let urls = items.flatMap { [$0.posterURLString, $0.backdropURLString, $0.episodeStillURLString, $0.logoURLString] }
        await ArtworkCache.shared.prefetch(urlStrings: urls)
    }

    func backfillMissingLogos() async {
        guard settings.fetchOnlineMetadata else { return }
        var seenTitles = Set<String>()
        var updatedAny = false

        for idx in items.indices {
            if items[idx].logoURLString != nil { continue }
            let lookup = (items[idx].seriesTitle ?? items[idx].title).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !lookup.isEmpty else { continue }
            let key = "\(lookup.lowercased())_\(items[idx].mediaType == .episode)"
            if seenTitles.contains(key) { continue }
            seenTitles.insert(key)

            let snapshot = items[idx]
            if let logo = await MetadataService.shared.resolveLogoURL(
                title: lookup,
                year: snapshot.year,
                isTV: snapshot.mediaType == .episode,
                tmdbApiKey: settings.tmdbApiKey
            ) {
                for j in items.indices {
                    let t = (items[j].seriesTitle ?? items[j].title).trimmingCharacters(in: .whitespacesAndNewlines)
                    if t.caseInsensitiveCompare(lookup) == .orderedSame && items[j].logoURLString == nil {
                        items[j].logoURLString = logo
                    }
                }
                if let url = URL(string: logo) {
                    _ = await ArtworkCache.shared.image(for: url)
                }
                updatedAny = true
            }
        }
        if updatedAny {
            if let sel = selectedDetailItem, let refreshed = items.first(where: { $0.id == sel.id }) {
                selectedDetailItem = refreshed
            }
            saveState()
        }
    }

    func ensureFallbackBackdropFrame(itemId: String) async {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        let snapshot = items[idx]
        guard snapshot.backdropURLString == nil && snapshot.backdropPath == nil else { return }
        if let path = await MetadataService.shared.extractEarlyRandomFrameIfNeeded(for: snapshot) {
            guard let currentIdx = items.firstIndex(where: { $0.id == itemId }) else { return }
            items[currentIdx].backdropPath = path
            refreshSelectedIfNeeded(items[currentIdx])
            saveState()
        }
    }

    func enrichItemMetadata(itemId: String, forceRefresh: Bool = false) async {
        guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
        let snapshot = items[idx]
        let meta = await MetadataService.shared.enrich(
            item: snapshot,
            fetchOnline: settings.fetchOnlineMetadata,
            tmdbApiKey: settings.tmdbApiKey,
            forceRefresh: forceRefresh
        )
        await ArtworkCache.shared.prefetch(urlStrings: [
            meta.posterURLString,
            meta.backdropURLString,
            meta.episodeStillURLString,
            meta.logoURLString
        ])
        guard let currentIdx = items.firstIndex(where: { $0.id == itemId }) else { return }
        if meta.duration > 0 { items[currentIdx].duration = meta.duration }
        if let t = meta.title, !t.isEmpty {
            if items[currentIdx].mediaType == .episode {
                items[currentIdx].seriesTitle = t
            }
            items[currentIdx].title = t
        }
        if let epTitle = meta.episodeTitle, !epTitle.isEmpty {
            items[currentIdx].episodeTitle = epTitle
        }
        if let o = meta.overview, items[currentIdx].overview == nil { items[currentIdx].overview = o }
        if !meta.genres.isEmpty && items[currentIdx].genres.isEmpty { items[currentIdx].genres = meta.genres }
        if let cr = meta.contentRating, items[currentIdx].contentRating == nil { items[currentIdx].contentRating = cr }
        if let rt = meta.ratingText, items[currentIdx].ratingText == nil { items[currentIdx].ratingText = rt }
        if !items[currentIdx].hasCustomPoster, let p = meta.posterURLString { items[currentIdx].posterURLString = p }
        if !items[currentIdx].hasCustomBackdrop, let b = meta.backdropURLString { items[currentIdx].backdropURLString = b }
        if let es = meta.episodeStillURLString { items[currentIdx].episodeStillURLString = es }
        if let logo = meta.logoURLString { items[currentIdx].logoURLString = logo }
        if !items[currentIdx].hasCustomBackdrop, let bp = meta.backdropPath { items[currentIdx].backdropPath = bp }
        if !meta.posterCandidates.isEmpty { items[currentIdx].posterCandidates = meta.posterCandidates }
        if !meta.backdropCandidates.isEmpty { items[currentIdx].backdropCandidates = meta.backdropCandidates }
        if !meta.seasonPosters.isEmpty {
            var merged = items[currentIdx].seasonPosterURLStrings ?? [:]
            for (k, v) in meta.seasonPosters where merged[k] == nil { merged[k] = v }
            items[currentIdx].seasonPosterURLStrings = merged
        }
        if !meta.seasonBackdrops.isEmpty {
            var merged = items[currentIdx].seasonBackdropURLStrings ?? [:]
            for (k, v) in meta.seasonBackdrops where merged[k] == nil { merged[k] = v }
            items[currentIdx].seasonBackdropURLStrings = merged
        }
        if let y = meta.year, items[currentIdx].year == nil { items[currentIdx].year = y }
        refreshSelectedIfNeeded(items[currentIdx])
        saveState()
    }

    // MARK: - Artwork Gallery & Season Artwork Selection
    func mergeArtworkGallery(_ gallery: ArtworkGalleryResult, for target: MediaItem) {
        let isSeries = (target.mediaType == .episode)
        let targetKey = (target.seriesTitle ?? target.title).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for idx in items.indices {
            let matches: Bool
            if isSeries {
                let k = (items[idx].seriesTitle ?? items[idx].title).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                matches = (items[idx].mediaType == .episode && k == targetKey)
            } else {
                matches = (items[idx].id == target.id)
            }
            guard matches else { continue }

            if !gallery.posters.isEmpty {
                items[idx].posterCandidates = gallery.posters
            }
            if !gallery.backdrops.isEmpty {
                items[idx].backdropCandidates = gallery.backdrops
            }
            if !gallery.seasonPosters.isEmpty {
                var sp = items[idx].seasonPosterURLStrings ?? [:]
                for (s, url) in gallery.seasonPosters where sp[s] == nil {
                    sp[s] = url
                }
                items[idx].seasonPosterURLStrings = sp
            }
            if !gallery.seasonBackdrops.isEmpty {
                var sb = items[idx].seasonBackdropURLStrings ?? [:]
                for (s, url) in gallery.seasonBackdrops where sb[s] == nil {
                    sb[s] = url
                }
                items[idx].seasonBackdropURLStrings = sb
            }
        }
        if let sel = selectedDetailItem, let updatedSel = items.first(where: { $0.id == sel.id }) {
            selectedDetailItem = updatedSel
        }
        saveState()
    }

    func applyCustomArtwork(
        for target: MediaItem,
        season: Int?,
        posterURL: String?,
        backdropURL: String?,
        applyToAllSeasons: Bool
    ) async {
        var toPrefetch: [String?] = [posterURL, backdropURL]
        let isSeries = (target.mediaType == .episode)
        let targetKey = (target.seriesTitle ?? target.title).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        for idx in items.indices {
            let matches: Bool
            if isSeries {
                let k = (items[idx].seriesTitle ?? items[idx].title).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                matches = (items[idx].mediaType == .episode && k == targetKey)
            } else {
                matches = (items[idx].id == target.id)
            }
            guard matches else { continue }

            if let p = posterURL {
                if isSeries, let s = season, !applyToAllSeasons {
                    var sp = items[idx].seasonPosterURLStrings ?? [:]
                    sp[s] = p
                    items[idx].seasonPosterURLStrings = sp
                    if (items[idx].season ?? 1) == s {
                        items[idx].posterURLString = p
                        items[idx].posterPath = nil
                        items[idx].hasCustomPoster = true
                    }
                } else {
                    items[idx].posterURLString = p
                    items[idx].posterPath = nil
                    items[idx].hasCustomPoster = true
                    if isSeries, let s = season {
                        var sp = items[idx].seasonPosterURLStrings ?? [:]
                        sp[s] = p
                        items[idx].seasonPosterURLStrings = sp
                    }
                }
            }

            if let b = backdropURL {
                if isSeries, let s = season, !applyToAllSeasons {
                    var sb = items[idx].seasonBackdropURLStrings ?? [:]
                    sb[s] = b
                    items[idx].seasonBackdropURLStrings = sb
                    if (items[idx].season ?? 1) == s {
                        items[idx].backdropURLString = b
                        items[idx].backdropPath = nil
                        items[idx].hasCustomBackdrop = true
                    }
                } else {
                    items[idx].backdropURLString = b
                    items[idx].backdropPath = nil
                    items[idx].hasCustomBackdrop = true
                    if isSeries, let s = season {
                        var sb = items[idx].seasonBackdropURLStrings ?? [:]
                        sb[s] = b
                        items[idx].seasonBackdropURLStrings = sb
                    }
                }
            }
        }

        toPrefetch.removeAll { $0 == nil }
        await ArtworkCache.shared.prefetch(urlStrings: toPrefetch)

        if let sel = selectedDetailItem, let updatedSel = items.first(where: { $0.id == sel.id }) {
            selectedDetailItem = updatedSel
        }
        saveState(syncWidget: true)
    }

    func seasonArtworkDisplayItem(from episodes: [MediaItem], season: Int, fallback: MediaItem) -> MediaItem {
        let seasonEps = episodes.filter { ($0.season ?? 1) == season }
        var base = seasonEps.first(where: { $0.isInProgress })
            ?? seasonEps.first(where: { !$0.isWatched })
            ?? seasonEps.first
            ?? fallback

        // Prefer season-specific artwork when available or explicitly customized for this season
        let allSeasonPosters = episodes.compactMap(\.seasonPosterURLStrings).reduce(into: [Int: String]()) { acc, dict in
            for (k, v) in dict where acc[k] == nil { acc[k] = v }
        }
        let allSeasonBackdrops = episodes.compactMap(\.seasonBackdropURLStrings).reduce(into: [Int: String]()) { acc, dict in
            for (k, v) in dict where acc[k] == nil { acc[k] = v }
        }

        if !base.hasCustomPoster, let sp = allSeasonPosters[season] {
            base.posterURLString = sp
        }
        if !base.hasCustomBackdrop {
            if let sb = allSeasonBackdrops[season] {
                base.backdropURLString = sb
            } else if let seasonStill = seasonEps.compactMap(\.episodeStillURLString).first {
                base.backdropURLString = seasonStill
            }
        }
        return base
    }
}
