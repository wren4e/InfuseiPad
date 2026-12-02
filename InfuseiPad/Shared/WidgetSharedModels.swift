import Foundation

enum DimWidgetConstants {
    static let appGroupID = "group.com.sadegh.infuseipad"
    static let widgetKind = "DimHeroSliderWidget"
    static let slidesFilename = "widget_slides.json"
    static let artworkFolderName = "widget_artwork"
    static let indexKey = "dim_widget_slide_index"
    static let urlScheme = "dim"
}

struct WidgetSlideItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var playButtonLabel: String
    var progress: Double
    var backdropFilename: String?
    var logoFilename: String?
    var dateAdded: Date
}

enum DimWidgetStorage {
    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: DimWidgetConstants.appGroupID)
    }

    static var slidesFileURL: URL? {
        containerURL?.appendingPathComponent(DimWidgetConstants.slidesFilename)
    }

    static var artworkDirectory: URL? {
        guard let base = containerURL else { return nil }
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
        guard let url = slidesFileURL,
              let data = try? JSONEncoder().encode(slides) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func currentIndex(count: Int) -> Int {
        guard count > 0 else { return 0 }
        let defaults = UserDefaults(suiteName: DimWidgetConstants.appGroupID)
        let raw = defaults?.integer(forKey: DimWidgetConstants.indexKey) ?? 0
        return ((raw % count) + count) % count
    }

    static func setCurrentIndex(_ index: Int) {
        let defaults = UserDefaults(suiteName: DimWidgetConstants.appGroupID)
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
              let dir = artworkDirectory else { return nil }
        let url = dir.appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func deepLinkURL(for itemId: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = DimWidgetConstants.urlScheme
        comps.host = "play"
        comps.queryItems = [URLQueryItem(name: "id", value: itemId)]
        return comps.url
    }
}
