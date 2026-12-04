import Foundation
import AVFoundation
import UIKit

struct EnrichedMetadata {
    var title: String?
    var year: Int?
    var overview: String?
    var genres: [String] = []
    var contentRating: String?
    var ratingText: String?
    var episodeTitle: String?
    var posterURLString: String?
    var backdropURLString: String?
    var episodeStillURLString: String?
    var logoURLString: String?
    var posterPath: String?
    var backdropPath: String?
    var duration: Double = 0
}

actor MetadataService {
    static let shared = MetadataService()

    private var showCache: [String: TVMazeShowResult] = [:]
    private var logoCache: [String: String] = [:]
    private var missTimestamps: [String: TimeInterval] = [:]
    private var didLoadMissCache = false
    private let missTTL: TimeInterval = 7 * 24 * 60 * 60

    private var missCacheURL: URL {
        ArtworkCache.shared.cacheDirectory.appendingPathComponent("metadata_miss_cache.json")
    }

    private func loadMissCacheIfNeeded() {
        guard !didLoadMissCache else { return }
        didLoadMissCache = true
        guard let data = try? Data(contentsOf: missCacheURL),
              let raw = try? JSONDecoder().decode([String: TimeInterval].self, from: data) else { return }
        let now = Date().timeIntervalSince1970
        missTimestamps = raw.filter { (now - $0.value) < missTTL }
    }

    private func isRecentlyMissed(_ key: String) -> Bool {
        loadMissCacheIfNeeded()
        guard let ts = missTimestamps[key] else { return false }
        return (Date().timeIntervalSince1970 - ts) < missTTL
    }

    private func recordMiss(_ key: String) {
        loadMissCacheIfNeeded()
        missTimestamps[key] = Date().timeIntervalSince1970
        saveMissCache()
    }

    private func clearMiss(_ key: String) {
        loadMissCacheIfNeeded()
        if missTimestamps.removeValue(forKey: key) != nil {
            saveMissCache()
        }
    }

    private func saveMissCache() {
        guard let data = try? JSONEncoder().encode(missTimestamps) else { return }
        try? data.write(to: missCacheURL, options: .atomic)
    }

    func clearCache() async {
        showCache.removeAll()
        logoCache.removeAll()
        missTimestamps.removeAll()
        didLoadMissCache = true
        try? FileManager.default.removeItem(at: missCacheURL)
        await ArtworkCache.shared.clearCache()
    }

    func cacheSizeString() async -> String {
        await ArtworkCache.shared.cacheSizeString()
    }

    func enrich(item: MediaItem, fetchOnline: Bool, tmdbApiKey: String, forceRefresh: Bool = false) async -> EnrichedMetadata {
        var meta = EnrichedMetadata()

        // 1. Local AVAsset probe (duration + cached early random frame thumbnail)
        if let localStr = item.localFileURLString, let url = URL(string: localStr), url.isFileURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            let asset = AVURLAsset(url: url)
            if let dur = try? await asset.load(.duration) {
                let sec = CMTimeGetSeconds(dur)
                if sec.isFinite && sec > 0 {
                    meta.duration = sec
                }
            }

            let key = safeKey(item.id)
            let thumbFile = ArtworkCache.shared.thumbnailFileURL(forKey: key)
            if FileManager.default.fileExists(atPath: thumbFile.path) {
                meta.backdropPath = thumbFile.path
            } else if let savedPath = await extractEarlyRandomFrame(asset: asset, duration: meta.duration, key: key) {
                meta.backdropPath = savedPath
            }
        }

        guard fetchOnline else { return meta }

        let lookupTitle = item.seriesTitle ?? item.title
        let enrichMissKey = "enrich_\(lookupTitle.lowercased())_\(item.year ?? 0)_\(item.mediaType == .episode)"
        if !forceRefresh && isRecentlyMissed(enrichMissKey) {
            return meta
        }

        // 2. TMDB if user provided key
        let trimmedKey = tmdbApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            if let tmdb = await fetchTMDB(title: lookupTitle, year: item.year, isTV: item.mediaType == .episode, apiKey: trimmedKey) {
                if let o = tmdb.overview, !o.isEmpty { meta.overview = o }
                if !tmdb.genres.isEmpty { meta.genres = tmdb.genres }
                if let r = tmdb.ratingText { meta.ratingText = r }
                if let p = tmdb.posterURLString { meta.posterURLString = p }
                if let b = tmdb.backdropURLString { meta.backdropURLString = b }
                meta.logoURLString = tmdb.logoURLString
                if meta.logoURLString == nil {
                    meta.logoURLString = await resolveLogoURL(title: lookupTitle, year: item.year, isTV: item.mediaType == .episode, tmdbApiKey: "", forceRefresh: forceRefresh)
                }
                clearMiss(enrichMissKey)
                return meta
            }
        }

        // 3. TV Shows -> TVMaze (Poster + Widescreen Background + Episode Stills + Genres + Rating + Summary)
        if item.mediaType == .episode {
            if let tv = await fetchTVMaze(showTitle: lookupTitle, season: item.season, episode: item.episode) {
                meta.title = tv.showName
                meta.year = tv.year
                meta.overview = tv.episodeSummary ?? tv.showSummary
                meta.genres = tv.genres
                meta.ratingText = tv.rating
                meta.episodeTitle = tv.episodeTitle
                meta.posterURLString = tv.posterURL
                meta.backdropURLString = tv.backdropURL
                meta.episodeStillURLString = tv.episodeStillURL
                meta.logoURLString = tv.logoURL
                if meta.posterURLString != nil && meta.backdropURLString != nil {
                    if meta.logoURLString == nil {
                        meta.logoURLString = await resolveLogoURL(title: tv.showName, year: tv.year, isTV: true, tmdbApiKey: trimmedKey, forceRefresh: forceRefresh)
                    }
                    clearMiss(enrichMissKey)
                    return meta
                }
            }
        }

        // 4. JustWatch GraphQL (Zero-key Poster + Separate 16:9 Widescreen Backdrop + Plot + Genres + IMDb Rating)
        if let jw = await fetchJustWatch(title: lookupTitle, year: item.year, isTV: item.mediaType == .episode) {
            if meta.title == nil { meta.title = jw.title }
            if meta.year == nil { meta.year = jw.year }
            if meta.overview == nil { meta.overview = jw.overview }
            if meta.genres.isEmpty { meta.genres = jw.genres }
            if meta.ratingText == nil { meta.ratingText = jw.ratingText }
            if meta.posterURLString == nil { meta.posterURLString = jw.posterURLString }
            if meta.backdropURLString == nil { meta.backdropURLString = jw.backdropURLString }
            if meta.posterURLString != nil && meta.backdropURLString != nil {
                if meta.logoURLString == nil {
                    meta.logoURLString = await resolveLogoURL(title: meta.title ?? lookupTitle, year: meta.year ?? item.year, isTV: item.mediaType == .episode, tmdbApiKey: trimmedKey, forceRefresh: forceRefresh)
                }
                clearMiss(enrichMissKey)
                return meta
            }
        }

        // 5. IMDb Public Suggestion API (Poster + IMDb ID for transparent ClearLogo)
        if meta.posterURLString == nil || meta.logoURLString == nil {
            if let imdb = await fetchIMDbSuggestion(title: lookupTitle, year: item.year, preferTV: item.mediaType == .episode) {
                meta.title = meta.title ?? imdb.title
                meta.year = meta.year ?? imdb.year
                if meta.posterURLString == nil { meta.posterURLString = imdb.posterURLString }
                if meta.logoURLString == nil { meta.logoURLString = imdb.logoURLString }
            }
        }

        // 6. Wikipedia Search + Summary (Plot overview fallback)
        if meta.overview == nil || meta.posterURLString == nil {
            if let wiki = await fetchWikipediaSummary(title: lookupTitle, year: meta.year ?? item.year, isTV: item.mediaType == .episode) {
                if meta.overview == nil { meta.overview = wiki.overview }
                if meta.posterURLString == nil { meta.posterURLString = wiki.posterURLString }
            }
        }

        if meta.posterURLString == nil && meta.backdropURLString == nil && meta.overview == nil {
            recordMiss(enrichMissKey)
        } else {
            clearMiss(enrichMissKey)
        }
        return meta
    }

    func resolveLogoURL(title: String, year: Int?, isTV: Bool, tmdbApiKey: String, forceRefresh: Bool = false) async -> String? {
        let key = "\(title.lowercased())_\(year ?? 0)_\(isTV)"
        if !forceRefresh {
            if let cached = logoCache[key] {
                return cached.isEmpty ? nil : cached
            }
            if isRecentlyMissed("logo_\(key)") {
                return nil
            }
        }
        let trimmedKey = tmdbApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty, let tmdb = await fetchTMDB(title: title, year: year, isTV: isTV, apiKey: trimmedKey), let logo = tmdb.logoURLString {
            logoCache[key] = logo
            clearMiss("logo_\(key)")
            return logo
        }
        if isTV, let tv = await fetchTVMaze(showTitle: title, season: nil, episode: nil), let logo = tv.logoURL {
            logoCache[key] = logo
            clearMiss("logo_\(key)")
            return logo
        }
        if let imdb = await fetchIMDbSuggestion(title: title, year: year, preferTV: isTV), let logo = imdb.logoURLString {
            logoCache[key] = logo
            clearMiss("logo_\(key)")
            return logo
        }
        logoCache[key] = ""
        recordMiss("logo_\(key)")
        return nil
    }

    private func fetchTMDB(title: String, year: Int?, isTV: Bool, apiKey: String) async -> EnrichedMetadata? {
        let kind = isTV ? "tv" : "movie"
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        var urlStr = "https://api.themoviedb.org/3/search/\(kind)?api_key=\(apiKey)&query=\(encoded)"
        if let year, !isTV { urlStr += "&year=\(year)" }
        guard let url = URL(string: urlStr) else { return nil }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  let first = results.first else { return nil }
            var res = EnrichedMetadata()
            res.overview = first["overview"] as? String
            if let vote = first["vote_average"] as? Double, vote > 0 {
                res.ratingText = String(format: "%.1f", vote)
            }
            if let poster = first["poster_path"] as? String {
                res.posterURLString = "https://image.tmdb.org/t/p/w500\(poster)"
            }
            if let backdrop = first["backdrop_path"] as? String {
                res.backdropURLString = "https://image.tmdb.org/t/p/w1280\(backdrop)"
            }
            if let tmdbId = first["id"] as? Int,
               let imgURL = URL(string: "https://api.themoviedb.org/3/\(kind)/\(tmdbId)/images?api_key=\(apiKey)&include_image_language=en,null"),
               let (imgData, _) = try? await URLSession.shared.data(from: imgURL),
               let imgJson = try? JSONSerialization.jsonObject(with: imgData) as? [String: Any],
               let logos = imgJson["logos"] as? [[String: Any]] {
                let pngLogo = logos.first(where: { (($0["file_path"] as? String) ?? "").lowercased().hasSuffix(".png") }) ?? logos.first
                if let filePath = pngLogo?["file_path"] as? String {
                    res.logoURLString = "https://image.tmdb.org/t/p/w500\(filePath)"
                }
            }
            return res
        } catch {
            return nil
        }
    }

    // MARK: - TVMaze
    private struct TVMazeEpisodeInfo {
        let season: Int
        let number: Int
        let name: String
        let summary: String?
        let stillURL: String?
    }

    private struct TVMazeShowResult {
        let showName: String
        let year: Int?
        let genres: [String]
        let rating: String?
        let summary: String?
        let posterURL: String?
        let backdropURL: String?
        let logoURL: String?
        let episodes: [TVMazeEpisodeInfo]
    }

    private struct TVMazeResolved {
        let showName: String
        let year: Int?
        let genres: [String]
        let rating: String?
        let showSummary: String?
        let posterURL: String?
        let backdropURL: String?
        let logoURL: String?
        let episodeTitle: String?
        let episodeSummary: String?
        let episodeStillURL: String?
    }

    private func fetchTVMaze(showTitle: String, season: Int?, episode: Int?) async -> TVMazeResolved? {
        let key = showTitle.lowercased()
        let show: TVMazeShowResult?
        if let cached = showCache[key] {
            show = cached
        } else {
            show = await loadTVMazeShow(title: showTitle)
            if let show { showCache[key] = show }
        }
        guard let show else { return nil }

        let matchedEp = show.episodes.first { $0.season == (season ?? -1) && $0.number == (episode ?? -1) }
        return TVMazeResolved(
            showName: show.showName,
            year: show.year,
            genres: show.genres,
            rating: show.rating,
            showSummary: show.summary,
            posterURL: show.posterURL,
            backdropURL: show.backdropURL,
            logoURL: show.logoURL,
            episodeTitle: matchedEp?.name,
            episodeSummary: matchedEp?.summary,
            episodeStillURL: matchedEp?.stillURL
        )
    }

    private func loadTVMazeShow(title: String) async -> TVMazeShowResult? {
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.tvmaze.com/singlesearch/shows?q=\(encoded)&embed[]=episodes&embed[]=images") else { return nil }
        do {
            var req = URLRequest(url: url)
            req.setValue("Dim/0.6", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let name = json["name"] as? String else { return nil }

            let premiered = json["premiered"] as? String
            let year = premiered.flatMap { $0.count >= 4 ? Int($0.prefix(4)) : nil }
            let genres = (json["genres"] as? [String]) ?? []
            let ratingVal = (json["rating"] as? [String: Any])?["average"] as? Double
            let rating = ratingVal.map { String(format: "%.1f", $0) }
            let summary = stripHTML(json["summary"] as? String)
            let imdbId = (json["externals"] as? [String: Any])?["imdb"] as? String
            let logoURL = imdbId.flatMap { $0.hasPrefix("tt") ? "https://images.metahub.space/logo/medium/\($0)/img" : nil }

            let imageObj = json["image"] as? [String: Any]
            var posterURL = (imageObj?["original"] as? String) ?? (imageObj?["medium"] as? String)
            var backdropURL: String?

            let embedded = json["_embedded"] as? [String: Any]
            if let images = embedded?["images"] as? [[String: Any]] {
                for img in images {
                    let type = (img["type"] as? String) ?? ""
                    let resolutions = img["resolutions"] as? [String: Any]
                    let origURL = (resolutions?["original"] as? [String: Any])?["url"] as? String
                    if type == "background", backdropURL == nil { backdropURL = origURL }
                    if type == "poster", posterURL == nil { posterURL = origURL }
                }
            }

            var eps: [TVMazeEpisodeInfo] = []
            if let epArr = embedded?["episodes"] as? [[String: Any]] {
                for ep in epArr {
                    guard let s = ep["season"] as? Int,
                          let n = ep["number"] as? Int,
                          let epName = ep["name"] as? String else { continue }
                    let epImg = ((ep["image"] as? [String: Any])?["original"] as? String)
                        ?? ((ep["image"] as? [String: Any])?["medium"] as? String)
                    eps.append(TVMazeEpisodeInfo(
                        season: s,
                        number: n,
                        name: epName,
                        summary: stripHTML(ep["summary"] as? String),
                        stillURL: epImg
                    ))
                }
            }

            return TVMazeShowResult(
                showName: name,
                year: year,
                genres: genres,
                rating: rating,
                summary: summary,
                posterURL: posterURL,
                backdropURL: backdropURL,
                logoURL: logoURL,
                episodes: eps
            )
        } catch {
            return nil
        }
    }

    // MARK: - JustWatch GraphQL (Zero-key Poster + Separate Widescreen 16:9 Backdrop)
    private func fetchJustWatch(title: String, year: Int?, isTV: Bool) async -> EnrichedMetadata? {
        guard let url = URL(string: "https://apis.justwatch.com/graphql") else { return nil }
        let query = """
        query GetSuggestedTitles($country: Country!, $language: Language!, $first: Int!, $filter: TitleFilter) {
          popularTitles(country: $country, first: $first, filter: $filter) {
            edges {
              node {
                objectType
                content(country: $country, language: $language) {
                  title
                  posterUrl
                  backdrops { backdropUrl }
                  shortDescription
                  genres { translation(language: $language) }
                  originalReleaseYear
                  scoring { imdbScore }
                }
              }
            }
          }
        }
        """
        let payload: [String: Any] = [
            "query": query,
            "variables": [
                "country": "US",
                "language": "en",
                "first": 4,
                "filter": ["searchQuery": title]
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = body

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataObj = json["data"] as? [String: Any],
                  let pop = dataObj["popularTitles"] as? [String: Any],
                  let edges = pop["edges"] as? [[String: Any]], !edges.isEmpty else { return nil }

            let desiredType = isTV ? "SHOW" : "MOVIE"
            let pickedNode = edges.compactMap { $0["node"] as? [String: Any] }.first { node in
                let objType = (node["objectType"] as? String) ?? ""
                let content = node["content"] as? [String: Any]
                let relYear = content?["originalReleaseYear"] as? Int
                if objType != desiredType { return false }
                if let year, let relYear { return abs(year - relYear) <= 1 }
                return true
            } ?? (edges.first?["node"] as? [String: Any])

            guard let content = pickedNode?["content"] as? [String: Any] else { return nil }
            var res = EnrichedMetadata()
            res.title = content["title"] as? String
            res.year = content["originalReleaseYear"] as? Int
            res.overview = content["shortDescription"] as? String
            if let genres = content["genres"] as? [[String: Any]] {
                res.genres = genres.compactMap { $0["translation"] as? String }
            }
            if let scoring = content["scoring"] as? [String: Any],
               let imdb = scoring["imdbScore"] as? Double, imdb > 0 {
                res.ratingText = String(format: "%.1f", imdb)
            }
            if let posterTmpl = content["posterUrl"] as? String {
                let p = posterTmpl
                    .replacingOccurrences(of: "{profile}", with: "s718")
                    .replacingOccurrences(of: "{format}", with: "jpg")
                res.posterURLString = "https://images.justwatch.com\(p)"
            }
            if let bds = content["backdrops"] as? [[String: Any]],
               let bdTmpl = bds.first?["backdropUrl"] as? String {
                let b = bdTmpl
                    .replacingOccurrences(of: "{profile}", with: "s1920")
                    .replacingOccurrences(of: "{format}", with: "jpg")
                res.backdropURLString = "https://images.justwatch.com\(b)"
            }
            return res
        } catch {
            return nil
        }
    }

    // MARK: - IMDb Suggestion API
    private func fetchIMDbSuggestion(title: String, year: Int?, preferTV: Bool) async -> EnrichedMetadata? {
        let cleaned = title.lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://v3.sg.media-imdb.com/suggestion/x/\(encoded).json") else { return nil }

        do {
            var req = URLRequest(url: url)
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["d"] as? [[String: Any]] else { return nil }

            let candidates = results.filter { item in
                let qid = (item["qid"] as? String) ?? ""
                return preferTV ? (qid == "tvSeries" || qid == "tvMiniSeries" || qid == "movie")
                                : (qid == "movie" || qid == "tvMovie" || qid == "tvSeries")
            }
            let best = candidates.first(where: { item in
                if let year, let y = item["y"] as? Int { return y == year }
                return (item["i"] as? [String: Any])?["imageUrl"] != nil
            }) ?? candidates.first ?? results.first

            guard let match = best else { return nil }
            var res = EnrichedMetadata()
            res.title = match["l"] as? String
            res.year = match["y"] as? Int
            if let imdbId = match["id"] as? String, imdbId.hasPrefix("tt") {
                res.logoURLString = "https://images.metahub.space/logo/medium/\(imdbId)/img"
            }
            if let rawImg = (match["i"] as? [String: Any])?["imageUrl"] as? String {
                res.posterURLString = rawImg.replacingOccurrences(of: "._V1_.jpg", with: "._V1_UX800_.jpg")
            }
            return res
        } catch {
            return nil
        }
    }

    // MARK: - Wikipedia Search + Summary
    private func fetchWikipediaSummary(title: String, year: Int?, isTV: Bool) async -> EnrichedMetadata? {
        let query = year.map { "\(title) \($0) \(isTV ? "TV series" : "film")" } ?? "\(title) \(isTV ? "TV series" : "film")"
        guard let encodedQ = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=\(encodedQ)&srlimit=1&format=json") else { return nil }

        do {
            var req = URLRequest(url: searchURL)
            req.setValue("Dim/0.6", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let queryObj = json["query"] as? [String: Any],
                  let hits = queryObj["search"] as? [[String: Any]],
                  let pageTitle = hits.first?["title"] as? String,
                  let encodedTitle = pageTitle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let sumURL = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encodedTitle)") else { return nil }

            var req2 = URLRequest(url: sumURL)
            req2.setValue("Dim/0.6", forHTTPHeaderField: "User-Agent")
            let (sData, _) = try await URLSession.shared.data(for: req2)
            guard let sJson = try JSONSerialization.jsonObject(with: sData) as? [String: Any] else { return nil }

            var res = EnrichedMetadata()
            res.overview = sJson["extract"] as? String
            res.posterURLString = ((sJson["originalimage"] as? [String: Any])?["source"] as? String)
                ?? ((sJson["thumbnail"] as? [String: Any])?["source"] as? String)
            return res
        } catch {
            return nil
        }
    }

    private func stripHTML(_ html: String?) -> String? {
        guard let html, !html.isEmpty else { return nil }
        return html
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Generates and caches a random frame strictly from the beginning of a video when no online cover exists.
    func extractEarlyRandomFrameIfNeeded(for item: MediaItem) async -> String? {
        let key = safeKey(item.id)
        let thumbFile = ArtworkCache.shared.thumbnailFileURL(forKey: key)
        if FileManager.default.fileExists(atPath: thumbFile.path) {
            return thumbFile.path
        }
        guard let url = item.playbackURL else { return nil }
        let scoped = url.isFileURL ? url.startAccessingSecurityScopedResource() : false
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let asset: AVURLAsset
        if let headers = item.streamHeaders, !headers.isEmpty, !url.isFileURL {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        } else {
            asset = AVURLAsset(url: url)
        }
        var duration = item.duration
        if duration <= 0, let dur = try? await asset.load(.duration) {
            let sec = CMTimeGetSeconds(dur)
            if sec.isFinite && sec > 0 { duration = sec }
        }
        return await extractEarlyRandomFrame(asset: asset, duration: duration, key: key)
    }

    private func extractEarlyRandomFrame(asset: AVURLAsset, duration: Double, key: String) async -> String? {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1280, height: 720)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)

        let upperBound: Double
        let lowerBound: Double
        if duration > 25 {
            lowerBound = 3.0
            upperBound = min(90.0, max(12.0, duration * 0.12))
        } else if duration > 3 {
            lowerBound = 0.8
            upperBound = max(1.5, duration * 0.30)
        } else {
            lowerBound = 0.0
            upperBound = max(0.5, duration * 0.5)
        }
        let randomSec = Double.random(in: lowerBound...max(lowerBound, upperBound))
        let targetTime = CMTime(seconds: randomSec, preferredTimescale: 600)

        guard let cgImage = try? await gen.image(at: targetTime).image else { return nil }
        let uiImage = UIImage(cgImage: cgImage)
        guard let data = uiImage.jpegData(compressionQuality: 0.85) else { return nil }
        return ArtworkCache.shared.storeLocalThumbnail(data, forKey: key)
    }

    private func safeKey(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.prefix(80))
    }
}
