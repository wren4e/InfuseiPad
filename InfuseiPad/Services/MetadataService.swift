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
    var posterURLString: String?
    var backdropURLString: String?
    var posterPath: String?
    var backdropPath: String?
    var duration: Double = 0
}

actor MetadataService {
    static let shared = MetadataService()

    private let cacheDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("InfuseArtwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDir)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func cacheSizeString() -> String {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "0 MB"
        }
        let total = urls.reduce(Int64(0)) { sum, u in
            let s = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return sum + Int64(s)
        }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }

    func enrich(item: MediaItem, fetchOnline: Bool, tmdbApiKey: String) async -> EnrichedMetadata {
        var meta = EnrichedMetadata()

        // 1. Local AVAsset probe (duration + frame thumbnail for AVFoundation-compatible files)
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

            let thumbFile = cacheDir.appendingPathComponent("\(safeKey(item.id))_thumb.jpg")
            if FileManager.default.fileExists(atPath: thumbFile.path) {
                meta.backdropPath = thumbFile.path
            } else {
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 960, height: 540)
                let targetTime = CMTime(seconds: min(max(meta.duration * 0.15, 5), 60), preferredTimescale: 600)
                if let cgImage = try? await gen.image(at: targetTime).image {
                    let uiImage = UIImage(cgImage: cgImage)
                    if let data = uiImage.jpegData(compressionQuality: 0.82) {
                        try? data.write(to: thumbFile)
                        meta.backdropPath = thumbFile.path
                    }
                }
            }
        }

        guard fetchOnline else { return meta }

        // 2. TMDB if user provided key, otherwise zero-key iTunes Search API
        let trimmedKey = tmdbApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            if let tmdb = await fetchTMDB(title: item.seriesTitle ?? item.title, year: item.year, isTV: item.mediaType == .episode, apiKey: trimmedKey) {
                if let o = tmdb.overview, !o.isEmpty { meta.overview = o }
                if !tmdb.genres.isEmpty { meta.genres = tmdb.genres }
                if let r = tmdb.ratingText { meta.ratingText = r }
                if let p = tmdb.posterURLString { meta.posterURLString = p }
                if let b = tmdb.backdropURLString { meta.backdropURLString = b }
                return meta
            }
        }

        if let itunes = await fetchITunes(title: item.seriesTitle ?? item.title, isTV: item.mediaType == .episode) {
            if let o = itunes.overview, !o.isEmpty { meta.overview = o }
            if !itunes.genres.isEmpty { meta.genres = itunes.genres }
            if let r = itunes.contentRating { meta.contentRating = r }
            if let p = itunes.posterURLString { meta.posterURLString = p }
            if meta.backdropURLString == nil { meta.backdropURLString = itunes.posterURLString }
            if meta.year == nil { meta.year = itunes.year }
        }

        return meta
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
            return res
        } catch {
            return nil
        }
    }

    private func fetchITunes(title: String, isTV: Bool) async -> EnrichedMetadata? {
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        let media = isTV ? "tvShow" : "movie"
        guard let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&media=\(media)&limit=1") else { return nil }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  let first = results.first else { return nil }
            var res = EnrichedMetadata()
            res.overview = (first["longDescription"] as? String) ?? (first["shortDescription"] as? String)
            if let genre = first["primaryGenreName"] as? String {
                res.genres = [genre]
            }
            res.contentRating = first["contentAdvisoryRating"] as? String
            if let release = first["releaseDate"] as? String, release.count >= 4 {
                res.year = Int(release.prefix(4))
            }
            if let art = first["artworkUrl100"] as? String {
                res.posterURLString = art
                    .replacingOccurrences(of: "100x100bb", with: "600x900bb")
                    .replacingOccurrences(of: "100x100", with: "600x900")
            }
            return res
        } catch {
            return nil
        }
    }

    private func safeKey(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.prefix(80))
    }
}
