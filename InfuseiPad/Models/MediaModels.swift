import Foundation

enum AppTab: String, CaseIterable, Identifiable {
    case home, search, files, settings
    var id: String { rawValue }
}

enum MediaType: String, Codable {
    case movie
    case episode
    case video
}

enum MediaSourceType: String, Codable, CaseIterable {
    case appDocuments = "Local App Folder"
    case localFolder = "Files Folder"
    case singleFile = "Single Video"
    case webdav = "WebDAV"
    case jellyfin = "Jellyfin"
    case directURL = "Stream URL"

    var badgeText: String {
        switch self {
        case .appDocuments: return "IPAD"
        case .localFolder: return "FILES"
        case .singleFile: return "FILE"
        case .webdav: return "DAV"
        case .jellyfin: return "JF"
        case .directURL: return "URL"
        }
    }
}

struct SavedSource: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var type: MediaSourceType
    var bookmarkData: Data?
    var urlString: String?
    var username: String?
    var password: String?
    var serverURL: String?
    var userId: String?
    var accessToken: String?
    var dateAdded: Date = Date()
    var itemCount: Int = 0
}

struct MediaItem: Identifiable, Codable, Equatable {
    var id: String
    var sourceId: UUID?
    var title: String
    var originalFilename: String
    var mediaType: MediaType = .movie
    var seriesTitle: String?
    var season: Int?
    var episode: Int?
    var episodeTitle: String?
    var year: Int?
    var overview: String?
    var genres: [String] = []
    var duration: Double = 0
    var watchedSeconds: Double = 0
    var isWatched: Bool = false
    var isFavorite: Bool = false
    var isBookmarked: Bool = false
    var resolutionBadge: String?
    var codecBadge: String?
    var contentRating: String?
    var ratingText: String?
    var posterPath: String?
    var backdropPath: String?
    var posterURLString: String?
    var backdropURLString: String?
    var episodeStillURLString: String?
    var logoURLString: String?
    var seasonPosterURLStrings: [Int: String]? = nil
    var seasonBackdropURLStrings: [Int: String]? = nil
    var posterCandidates: [String]? = nil
    var backdropCandidates: [String]? = nil
    var hasCustomPoster: Bool = false
    var hasCustomBackdrop: Bool = false
    var localFileURLString: String?
    var streamURLString: String?
    var streamHeaders: [String: String]?
    var fileSizeBytes: Int64 = 0
    var dateAdded: Date = Date()
    var lastPlayed: Date?
    var isDemo: Bool = false

    init(
        id: String,
        sourceId: UUID? = nil,
        title: String,
        originalFilename: String,
        mediaType: MediaType = .movie,
        seriesTitle: String? = nil,
        season: Int? = nil,
        episode: Int? = nil,
        episodeTitle: String? = nil,
        year: Int? = nil,
        overview: String? = nil,
        genres: [String] = [],
        duration: Double = 0,
        watchedSeconds: Double = 0,
        isWatched: Bool = false,
        isFavorite: Bool = false,
        isBookmarked: Bool = false,
        resolutionBadge: String? = nil,
        codecBadge: String? = nil,
        contentRating: String? = nil,
        ratingText: String? = nil,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        posterURLString: String? = nil,
        backdropURLString: String? = nil,
        episodeStillURLString: String? = nil,
        logoURLString: String? = nil,
        seasonPosterURLStrings: [Int: String]? = nil,
        seasonBackdropURLStrings: [Int: String]? = nil,
        posterCandidates: [String]? = nil,
        backdropCandidates: [String]? = nil,
        hasCustomPoster: Bool = false,
        hasCustomBackdrop: Bool = false,
        localFileURLString: String? = nil,
        streamURLString: String? = nil,
        streamHeaders: [String: String]? = nil,
        fileSizeBytes: Int64 = 0,
        dateAdded: Date = Date(),
        lastPlayed: Date? = nil,
        isDemo: Bool = false
    ) {
        self.id = id
        self.sourceId = sourceId
        self.title = title
        self.originalFilename = originalFilename
        self.mediaType = mediaType
        self.seriesTitle = seriesTitle
        self.season = season
        self.episode = episode
        self.episodeTitle = episodeTitle
        self.year = year
        self.overview = overview
        self.genres = genres
        self.duration = duration
        self.watchedSeconds = watchedSeconds
        self.isWatched = isWatched
        self.isFavorite = isFavorite
        self.isBookmarked = isBookmarked
        self.resolutionBadge = resolutionBadge
        self.codecBadge = codecBadge
        self.contentRating = contentRating
        self.ratingText = ratingText
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.posterURLString = posterURLString
        self.backdropURLString = backdropURLString
        self.episodeStillURLString = episodeStillURLString
        self.logoURLString = logoURLString
        self.seasonPosterURLStrings = seasonPosterURLStrings
        self.seasonBackdropURLStrings = seasonBackdropURLStrings
        self.posterCandidates = posterCandidates
        self.backdropCandidates = backdropCandidates
        self.hasCustomPoster = hasCustomPoster
        self.hasCustomBackdrop = hasCustomBackdrop
        self.localFileURLString = localFileURLString
        self.streamURLString = streamURLString
        self.streamHeaders = streamHeaders
        self.fileSizeBytes = fileSizeBytes
        self.dateAdded = dateAdded
        self.lastPlayed = lastPlayed
        self.isDemo = isDemo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        sourceId = try c.decodeIfPresent(UUID.self, forKey: .sourceId)
        title = try c.decode(String.self, forKey: .title)
        originalFilename = try c.decode(String.self, forKey: .originalFilename)
        mediaType = try c.decodeIfPresent(MediaType.self, forKey: .mediaType) ?? .movie
        seriesTitle = try c.decodeIfPresent(String.self, forKey: .seriesTitle)
        season = try c.decodeIfPresent(Int.self, forKey: .season)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        episodeTitle = try c.decodeIfPresent(String.self, forKey: .episodeTitle)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        overview = try c.decodeIfPresent(String.self, forKey: .overview)
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        watchedSeconds = try c.decodeIfPresent(Double.self, forKey: .watchedSeconds) ?? 0
        isWatched = try c.decodeIfPresent(Bool.self, forKey: .isWatched) ?? false
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        isBookmarked = try c.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        resolutionBadge = try c.decodeIfPresent(String.self, forKey: .resolutionBadge)
        codecBadge = try c.decodeIfPresent(String.self, forKey: .codecBadge)
        contentRating = try c.decodeIfPresent(String.self, forKey: .contentRating)
        ratingText = try c.decodeIfPresent(String.self, forKey: .ratingText)
        posterPath = try c.decodeIfPresent(String.self, forKey: .posterPath)
        backdropPath = try c.decodeIfPresent(String.self, forKey: .backdropPath)
        posterURLString = try c.decodeIfPresent(String.self, forKey: .posterURLString)
        backdropURLString = try c.decodeIfPresent(String.self, forKey: .backdropURLString)
        episodeStillURLString = try c.decodeIfPresent(String.self, forKey: .episodeStillURLString)
        logoURLString = try c.decodeIfPresent(String.self, forKey: .logoURLString)
        seasonPosterURLStrings = try c.decodeIfPresent([Int: String].self, forKey: .seasonPosterURLStrings)
        seasonBackdropURLStrings = try c.decodeIfPresent([Int: String].self, forKey: .seasonBackdropURLStrings)
        posterCandidates = try c.decodeIfPresent([String].self, forKey: .posterCandidates)
        backdropCandidates = try c.decodeIfPresent([String].self, forKey: .backdropCandidates)
        hasCustomPoster = try c.decodeIfPresent(Bool.self, forKey: .hasCustomPoster) ?? false
        hasCustomBackdrop = try c.decodeIfPresent(Bool.self, forKey: .hasCustomBackdrop) ?? false
        localFileURLString = try c.decodeIfPresent(String.self, forKey: .localFileURLString)
        streamURLString = try c.decodeIfPresent(String.self, forKey: .streamURLString)
        streamHeaders = try c.decodeIfPresent([String: String].self, forKey: .streamHeaders)
        fileSizeBytes = try c.decodeIfPresent(Int64.self, forKey: .fileSizeBytes) ?? 0
        dateAdded = try c.decodeIfPresent(Date.self, forKey: .dateAdded) ?? Date()
        lastPlayed = try c.decodeIfPresent(Date.self, forKey: .lastPlayed)
        isDemo = try c.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
    }

    var progress: Double {
        guard duration > 10, watchedSeconds > 0 else { return 0 }
        return min(1.0, max(0.0, watchedSeconds / duration))
    }

    var isInProgress: Bool {
        watchedSeconds > 15 && !isWatched && (duration <= 0 || progress < 0.94)
    }

    var subtitleLine: String {
        if mediaType == .episode, let s = season, let e = episode {
            let epTitle = episodeTitle.map { " - \($0)" } ?? ""
            return "S\(s) · E\(e)\(epTitle)"
        }
        var parts: [String] = []
        if let year { parts.append("\(year)") }
        if let resolutionBadge { parts.append(resolutionBadge) }
        if parts.isEmpty, let firstGenre = genres.first { parts.append(firstGenre) }
        return parts.isEmpty ? "Video" : parts.joined(separator: " · ")
    }

    var formattedDuration: String {
        guard duration > 0 else { return "" }
        let total = Int(duration)
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(max(1, m)) min"
    }

    var formattedFileSize: String {
        guard fileSizeBytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var playbackURL: URL? {
        if let local = localFileURLString, let u = URL(string: local) { return u }
        if let stream = streamURLString, let u = URL(string: stream) { return u }
        return nil
    }
}

struct TrashedMediaItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var item: MediaItem
    var trashedFileURLString: String?
    var movedToSystemTrash: Bool = false
    var deletedAt: Date = Date()
}

struct SeriesGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let episodes: [MediaItem]

    var seasons: [Int] {
        Array(Set(episodes.compactMap { $0.season })).sorted()
    }

    var episodeCount: Int { episodes.count }

    var unwatchedCount: Int {
        episodes.filter { !$0.isWatched }.count
    }

    var isWatched: Bool {
        unwatchedCount == 0
    }

    var isFavorite: Bool {
        episodes.contains(where: { $0.isFavorite })
    }

    var representative: MediaItem {
        if let inProg = episodes
            .filter({ $0.isInProgress })
            .sorted(by: { ($0.lastPlayed ?? $0.dateAdded) > ($1.lastPlayed ?? $1.dateAdded) })
            .first {
            return inProg
        }
        if let nextUnwatched = episodes.first(where: { !$0.isWatched }) {
            return nextUnwatched
        }
        return episodes[0]
    }

    var year: Int? {
        episodes.compactMap { $0.year }.first
    }

    var dateAdded: Date {
        episodes.map { $0.dateAdded }.max() ?? Date()
    }

    var genres: [String] {
        Array(Set(episodes.flatMap { $0.genres })).sorted()
    }

    var subtitleLine: String {
        let sCount = max(1, seasons.count)
        let sWord = sCount == 1 ? "Season" : "Seasons"
        let eWord = episodes.count == 1 ? "Episode" : "Episodes"
        return "\(sCount) \(sWord) · \(episodes.count) \(eWord)"
    }
}

enum LibraryEntry: Identifiable, Equatable {
    case movie(MediaItem)
    case series(SeriesGroup)

    var id: String {
        switch self {
        case .movie(let m): return m.id
        case .series(let s): return "series_\(s.id)"
        }
    }

    var title: String {
        switch self {
        case .movie(let m): return m.title
        case .series(let s): return s.title
        }
    }

    var subtitleLine: String {
        switch self {
        case .movie(let m): return m.subtitleLine
        case .series(let s): return s.subtitleLine
        }
    }

    var year: Int? {
        switch self {
        case .movie(let m): return m.year
        case .series(let s): return s.year
        }
    }

    var dateAdded: Date {
        switch self {
        case .movie(let m): return m.dateAdded
        case .series(let s): return s.dateAdded
        }
    }

    var isWatched: Bool {
        switch self {
        case .movie(let m): return m.isWatched
        case .series(let s): return s.isWatched
        }
    }

    var isFavorite: Bool {
        switch self {
        case .movie(let m): return m.isFavorite
        case .series(let s): return s.isFavorite
        }
    }

    var genres: [String] {
        switch self {
        case .movie(let m): return m.genres
        case .series(let s): return s.genres
        }
    }

    var primaryItem: MediaItem {
        switch self {
        case .movie(let m): return m
        case .series(let s): return s.representative
        }
    }

    var episodeCountBadge: Int? {
        switch self {
        case .movie: return nil
        case .series(let s): return s.episodeCount
        }
    }
}

struct MPVTrackItem: Identifiable, Equatable {
    let id: Int
    let type: String // "audio" or "sub"
    let title: String
    let lang: String?
    let codec: String?
    let isSelected: Bool
    let isDefault: Bool

    var displayName: String {
        var parts: [String] = []
        if !title.isEmpty {
            parts.append(title)
        } else if let lang, !lang.isEmpty {
            parts.append(Locale.current.localizedString(forLanguageCode: lang)?.capitalized ?? lang.uppercased())
        } else {
            parts.append("Track \(id)")
        }
        if let lang, !lang.isEmpty, !title.localizedCaseInsensitiveContains(lang) {
            parts.append(lang.uppercased())
        }
        if let codec, !codec.isEmpty {
            parts.append(codec.uppercased())
        }
        if isDefault {
            parts.append("(Default)")
        }
        return parts.joined(separator: " · ")
    }
}

enum AspectRatioMode: String, CaseIterable, Identifiable {
    case fit = "Fit"
    case fill = "Fill"
    case wide16x9 = "16:9"

    var id: String { rawValue }
}

enum SubtitleWeight: String, CaseIterable, Codable, Identifiable {
    case light = "Light"
    case regular = "Regular"
    case medium = "Medium"
    case semiBold = "SemiBold"
    case bold = "Bold"
    case extraBold = "ExtraBold"
    case black = "Black"

    var id: String { rawValue }

    var numericValue: Int {
        switch self {
        case .light: return 300
        case .regular: return 400
        case .medium: return 500
        case .semiBold: return 600
        case .bold: return 700
        case .extraBold: return 800
        case .black: return 900
        }
    }

    var displayLabel: String {
        "\(rawValue) (\(numericValue))"
    }

    var rubikPostScriptName: String {
        "Rubik-\(rawValue)"
    }

    func bundledPostScriptName(for family: String) -> String? {
        guard family == "Vazirmatn" || family == "Rubik" else { return nil }
        return "\(family)-\(rawValue)"
    }

    func mpvFontName(for baseFont: String) -> String {
        guard baseFont == "Vazirmatn" || baseFont == "Rubik" else { return baseFont }
        switch self {
        case .light: return "\(baseFont) Light"
        case .regular, .bold: return baseFont
        case .medium: return "\(baseFont) Medium"
        case .semiBold: return "\(baseFont) SemiBold"
        case .extraBold: return "\(baseFont) ExtraBold"
        case .black: return "\(baseFont) Black"
        }
    }

    func mpvSubBold(for baseFont: String) -> Bool {
        if baseFont == "Vazirmatn" || baseFont == "Rubik" {
            return self == .bold
        }
        return numericValue >= 600
    }
}

struct AppSettings: Codable, Equatable {
    var autoResume: Bool = true
    var hardwareDecoding: Bool = true
    var defaultSpeed: Double = 1.0
    var seekIntervalSeconds: Int = 15
    var keyboardSeekSeconds: Int = 5
    var autoHideControlsSeconds: Double = 4.0
    var subtitleScale: Double = 1.0
    var subtitleFont: String = "Vazirmatn"
    var subtitleWeight: String = SubtitleWeight.regular.rawValue
    var subtitleColorHex: String = "#FFFFFF"
    var subtitleShadowOffset: Double = 1.5
    var subtitleBorderSize: Double = 2.0
    var subtitlePosition: Int = 95
    var preferredLanguage: String = "fa,en"
    var fetchOnlineMetadata: Bool = true
    var tmdbApiKey: String = ""
    var showFilenames: Bool = false
    var showWatchedIndicators: Bool = true
    var sortOrder: String = "Title"
    var themeGlossiness: Double = 0.65

    var resolvedSubtitleWeight: SubtitleWeight {
        SubtitleWeight(rawValue: subtitleWeight) ?? .regular
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        autoResume = try c.decodeIfPresent(Bool.self, forKey: .autoResume) ?? d.autoResume
        hardwareDecoding = try c.decodeIfPresent(Bool.self, forKey: .hardwareDecoding) ?? d.hardwareDecoding
        defaultSpeed = try c.decodeIfPresent(Double.self, forKey: .defaultSpeed) ?? d.defaultSpeed
        seekIntervalSeconds = try c.decodeIfPresent(Int.self, forKey: .seekIntervalSeconds) ?? d.seekIntervalSeconds
        keyboardSeekSeconds = try c.decodeIfPresent(Int.self, forKey: .keyboardSeekSeconds) ?? d.keyboardSeekSeconds
        autoHideControlsSeconds = try c.decodeIfPresent(Double.self, forKey: .autoHideControlsSeconds) ?? d.autoHideControlsSeconds
        subtitleScale = try c.decodeIfPresent(Double.self, forKey: .subtitleScale) ?? d.subtitleScale
        subtitleFont = try c.decodeIfPresent(String.self, forKey: .subtitleFont) ?? d.subtitleFont
        subtitleWeight = try c.decodeIfPresent(String.self, forKey: .subtitleWeight) ?? d.subtitleWeight
        subtitleColorHex = try c.decodeIfPresent(String.self, forKey: .subtitleColorHex) ?? d.subtitleColorHex
        subtitleShadowOffset = try c.decodeIfPresent(Double.self, forKey: .subtitleShadowOffset) ?? d.subtitleShadowOffset
        subtitleBorderSize = try c.decodeIfPresent(Double.self, forKey: .subtitleBorderSize) ?? d.subtitleBorderSize
        subtitlePosition = try c.decodeIfPresent(Int.self, forKey: .subtitlePosition) ?? d.subtitlePosition
        preferredLanguage = try c.decodeIfPresent(String.self, forKey: .preferredLanguage) ?? d.preferredLanguage
        fetchOnlineMetadata = try c.decodeIfPresent(Bool.self, forKey: .fetchOnlineMetadata) ?? d.fetchOnlineMetadata
        tmdbApiKey = try c.decodeIfPresent(String.self, forKey: .tmdbApiKey) ?? d.tmdbApiKey
        showFilenames = try c.decodeIfPresent(Bool.self, forKey: .showFilenames) ?? d.showFilenames
        showWatchedIndicators = try c.decodeIfPresent(Bool.self, forKey: .showWatchedIndicators) ?? d.showWatchedIndicators
        sortOrder = try c.decodeIfPresent(String.self, forKey: .sortOrder) ?? d.sortOrder
        themeGlossiness = try c.decodeIfPresent(Double.self, forKey: .themeGlossiness) ?? d.themeGlossiness
    }
}

enum SortOrderOption: String, CaseIterable {
    case title = "Title"
    case dateAdded = "Date Added"
    case year = "Release Year"
}
