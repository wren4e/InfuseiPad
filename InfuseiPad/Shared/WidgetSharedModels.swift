import Foundation

enum DimWidgetConstants {
    static let appGroupID = "group.com.sadegh.infuseipad"
    static let widgetKind = "DimHeroSliderWidget"
    static let slidesFilename = "widget_slides.json"
    static let indexFilename = "widget_index.txt"
    static let artworkFolderName = "widget_artwork"
    static let indexKey = "dim_widget_slide_index"
    static let urlScheme = "dim"
}

struct WidgetSlideItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var originalFilename: String?
    var seriesTitle: String?
    var playButtonLabel: String
    var progress: Double
    var backdropFilename: String?
    var logoFilename: String?
    var dateAdded: Date

    init(
        id: String,
        title: String,
        originalFilename: String? = nil,
        seriesTitle: String? = nil,
        playButtonLabel: String,
        progress: Double,
        backdropFilename: String? = nil,
        logoFilename: String? = nil,
        dateAdded: Date
    ) {
        self.id = id
        self.title = title
        self.originalFilename = originalFilename
        self.seriesTitle = seriesTitle
        self.playButtonLabel = playButtonLabel
        self.progress = progress
        self.backdropFilename = backdropFilename
        self.logoFilename = logoFilename
        self.dateAdded = dateAdded
    }
}

enum DimWidgetStorage {
    private static let cachedCandidates: [String] = computeCandidateAppGroupIDs()

    /// Resolves candidate App Group identifiers dynamically across Xcode builds,
    /// AltStore / SideStore / iLoader (`ALTAppGroups`), and `embedded.mobileprovision`.
    static func candidateAppGroupIDs() -> [String] {
        cachedCandidates
    }

    private static func computeCandidateAppGroupIDs() -> [String] {
        var candidates: [String] = []
        var seen = Set<String>()

        func append(_ raw: String?) {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  !trimmed.contains("*"),
                  seen.insert(trimmed).inserted else { return }
            candidates.append(trimmed)
        }

        // 1. Provisioned entitlements inside current bundle's embedded.mobileprovision
        for gid in appGroupsFromProvision(in: Bundle.main.bundleURL) {
            append(gid)
        }

        // 2. ALTAppGroups rewritten/injected by AltStore / SideStore / iLoader in Info.plist
        appendALTAppGroups(from: Bundle.main.infoDictionary, append: append)

        // 3. When running inside DimWidget.appex, also inspect host .app bundle
        if Bundle.main.bundleURL.pathExtension.lowercased() == "appex" {
            let hostURL = Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            for gid in appGroupsFromProvision(in: hostURL) {
                append(gid)
            }
            if let hostPlist = NSDictionary(contentsOf: hostURL.appendingPathComponent("Info.plist")) as? [String: Any] {
                appendALTAppGroups(from: hostPlist, append: append)
            }
        }

        // 4. Derived group.<rewritten_bundle_id> fallback used by some signers
        if let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty {
            let baseID = bundleID.hasSuffix(".widget")
                ? String(bundleID.dropLast(".widget".count))
                : bundleID
            append("group.\(baseID)")
        }

        // 5. Compiled fallback identifier
        append(DimWidgetConstants.appGroupID)

        return candidates
    }

    private static func appendALTAppGroups(from info: [String: Any]?, append: (String?) -> Void) {
        guard let info else { return }
        if let arr = info["ALTAppGroups"] as? [String] {
            arr.forEach { append($0) }
        } else if let single = info["ALTAppGroups"] as? String {
            append(single)
        }
    }

    private static func appGroupsFromProvision(in bundleURL: URL) -> [String] {
        let provisionURL = bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: provisionURL),
              let startRange = data.range(of: Data("<plist".utf8)),
              let endRange = data.range(of: Data("</plist>".utf8), options: [], in: startRange.lowerBound..<data.endIndex) else {
            return []
        }
        let plistData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let dict = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any],
              let entitlements = dict["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else {
            return []
        }
        return groups
    }

    private static func resolvedContainer(preferExistingSlides: Bool = false, verifyWritable: Bool = false) -> (groupID: String, url: URL)? {
        var firstReadable: (groupID: String, url: URL)?

        for gid in candidateAppGroupIDs() {
            guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gid) else {
                continue
            }
            if firstReadable == nil && !verifyWritable {
                firstReadable = (gid, url)
            }
            if preferExistingSlides {
                let slidesURL = url.appendingPathComponent(DimWidgetConstants.slidesFilename)
                if FileManager.default.fileExists(atPath: slidesURL.path) {
                    return (gid, url)
                }
            }
            if verifyWritable {
                let probe = url.appendingPathComponent(".dim_rw_probe")
                if (try? Data("ok".utf8).write(to: probe, options: .atomic)) != nil {
                    try? FileManager.default.removeItem(at: probe)
                    return (gid, url)
                }
            } else if !preferExistingSlides {
                return (gid, url)
            }
        }
        return firstReadable
    }

    static var activeGroupID: String? {
        resolvedContainer(preferExistingSlides: true)?.groupID
            ?? resolvedContainer()?.groupID
    }

    static var containerURL: URL? {
        resolvedContainer(preferExistingSlides: true)?.url
            ?? resolvedContainer()?.url
    }

    static var writableContainerURL: URL? {
        resolvedContainer(verifyWritable: true)?.url
    }

    static var diagnosticStatus: String {
        if let rw = resolvedContainer(verifyWritable: true) {
            return "Active (\(rw.groupID))"
        }
        if let ro = resolvedContainer() {
            return "Read-Only (\(ro.groupID))"
        }
        return "Unavailable (App Group not provisioned)"
    }

    static var slidesFileURL: URL? {
        containerURL?.appendingPathComponent(DimWidgetConstants.slidesFilename)
    }

    static var writableSlidesFileURL: URL? {
        (writableContainerURL ?? containerURL)?.appendingPathComponent(DimWidgetConstants.slidesFilename)
    }

    static var indexFileURL: URL? {
        containerURL?.appendingPathComponent(DimWidgetConstants.indexFilename)
    }

    static var artworkDirectory: URL? {
        guard let base = writableContainerURL ?? containerURL else { return nil }
        let dir = base.appendingPathComponent(DimWidgetConstants.artworkFolderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func loadSlides() -> [WidgetSlideItem] {
        guard let url = slidesFileURL,
              let data = try? Data(contentsOf: url),
              let slides = try? JSONDecoder().decode([WidgetSlideItem].self, from: data) else {
            return []
        }
        return slides
    }

    static func saveSlides(_ slides: [WidgetSlideItem]) {
        guard let url = writableSlidesFileURL,
              let data = try? JSONEncoder().encode(slides) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func currentIndex(count: Int) -> Int {
        guard count > 0 else { return 0 }
        if let idxURL = indexFileURL,
           let rawText = try? String(contentsOf: idxURL, encoding: .utf8),
           let parsed = Int(rawText.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return ((parsed % count) + count) % count
        }
        let groupID = activeGroupID ?? DimWidgetConstants.appGroupID
        let defaults = UserDefaults(suiteName: groupID)
        let raw = defaults?.integer(forKey: DimWidgetConstants.indexKey) ?? 0
        return ((raw % count) + count) % count
    }

    static func setCurrentIndex(_ index: Int) {
        if let idxURL = (writableContainerURL ?? containerURL)?.appendingPathComponent(DimWidgetConstants.indexFilename) {
            try? Data("\(index)".utf8).write(to: idxURL, options: .atomic)
        }
        let groupID = activeGroupID ?? DimWidgetConstants.appGroupID
        let defaults = UserDefaults(suiteName: groupID)
        defaults?.set(index, forKey: DimWidgetConstants.indexKey)
    }

    static func stepIndex(delta: Int) {
        let count = loadSlides().count
        guard count > 0 else { return }
        let next = ((currentIndex(count: count) + delta) % count + count) % count
        setCurrentIndex(next)
    }

    static func artworkFileURL(filename: String?) -> URL? {
        guard let filename, !filename.isEmpty,
              let base = containerURL else { return nil }
        let url = base
            .appendingPathComponent(DimWidgetConstants.artworkFolderName, isDirectory: true)
            .appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func deepLinkURL(for slide: WidgetSlideItem, action: String = "detail") -> URL? {
        var comps = URLComponents()
        comps.scheme = DimWidgetConstants.urlScheme
        comps.host = action
        comps.queryItems = [
            URLQueryItem(name: "id", value: slide.id),
            URLQueryItem(name: "title", value: slide.title)
        ]
        return comps.url
    }

    static func deepLinkURL(for itemId: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = DimWidgetConstants.urlScheme
        comps.host = "play"
        comps.queryItems = [URLQueryItem(name: "id", value: itemId)]
        return comps.url
    }
}
