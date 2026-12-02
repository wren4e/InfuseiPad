import Foundation

struct ParsedFilename {
    let title: String
    let year: Int?
    let season: Int?
    let episode: Int?
    let episodeTitle: String?
    let resolutionBadge: String?
    let codecBadge: String?
    let mediaType: MediaType
}

enum FilenameParser {
    static let videoExtensions: Set<String> = [
        "mp4", "mkv", "mov", "m4v", "avi", "webm", "ts", "m2ts", "flv", "wmv", "mpg", "mpeg", "3gp", "ogv"
    ]

    static func isVideoFile(_ url: URL) -> Bool {
        videoExtensions.contains(url.pathExtension.lowercased())
    }

    static func parse(_ filename: String, parentFolders: [String] = []) -> ParsedFilename {
        let base = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        let normalized = normalizeString(base)
        let upper = normalized.uppercased()

        var resBadge: String?
        if upper.contains("2160P") || upper.contains("4K") || upper.contains("UHD") {
            resBadge = "4K"
        } else if upper.contains("1080P") || upper.contains("FHD") {
            resBadge = "1080p"
        } else if upper.contains("720P") {
            resBadge = "720p"
        }

        var codecParts: [String] = []
        if upper.contains("HEVC") || upper.contains("X265") || upper.contains("H265") || upper.contains("H 265") {
            codecParts.append("HEVC")
        } else if upper.contains("X264") || upper.contains("H264") || upper.contains("H 264") {
            codecParts.append("H.264")
        }
        if upper.contains("HDR") { codecParts.append("HDR") }
        if upper.contains("DV") || upper.contains("DOLBY VISION") { codecParts.append("DV") }
        if upper.contains("ATMOS") { codecParts.append("Atmos") }
        else if upper.contains("DTS") { codecParts.append("DTS") }
        else if upper.contains("AC3") || upper.contains("DDP") { codecParts.append("Dolby") }
        let codecBadge = codecParts.isEmpty ? nil : codecParts.prefix(2).joined(separator: " · ")

        var season: Int?
        var episode: Int?
        var mediaType: MediaType = .movie
        var workingTitle = normalized

        // Pattern 1: S01E02 or S01 E02
        if let regex = try? NSRegularExpression(pattern: #"(?i)\bS(\d{1,2})\s*E(\d{1,3})\b"#),
           let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
           let sRange = Range(match.range(at: 1), in: normalized),
           let eRange = Range(match.range(at: 2), in: normalized),
           let fullRange = Range(match.range, in: normalized) {
            season = Int(normalized[sRange])
            episode = Int(normalized[eRange])
            mediaType = .episode
            workingTitle = String(normalized[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Pattern 2: 1x02
        else if let regex = try? NSRegularExpression(pattern: #"(?i)\b(\d{1,2})x(\d{1,3})\b"#),
                let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
                let sRange = Range(match.range(at: 1), in: normalized),
                let eRange = Range(match.range(at: 2), in: normalized),
                let fullRange = Range(match.range, in: normalized) {
            season = Int(normalized[sRange])
            episode = Int(normalized[eRange])
            mediaType = .episode
            workingTitle = String(normalized[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Pattern 3: E02 / Episode 02 / 02 inside a Season folder
        else if let folderSeason = detectSeasonFromFolders(parentFolders) {
            if let regex = try? NSRegularExpression(pattern: #"(?i)(?:\bE|Episode\s*|^)(\d{1,3})\b"#),
               let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
               let eRange = Range(match.range(at: 1), in: normalized) {
                season = folderSeason
                episode = Int(normalized[eRange])
                mediaType = .episode
                workingTitle = ""
            }
        }

        // If filename was just "S01E02.mkv", resolve series title from parent folder(s)
        if mediaType == .episode && cleanJunk(workingTitle).isEmpty {
            if let folderTitle = resolveSeriesTitleFromFolders(parentFolders) {
                workingTitle = folderTitle
            }
        }

        var year: Int?
        if let yRegex = try? NSRegularExpression(pattern: #"\b(19\d{2}|20[0-3]\d)\b"#),
           let yMatch = yRegex.firstMatch(in: workingTitle, range: NSRange(workingTitle.startIndex..., in: workingTitle)),
           let yRange = Range(yMatch.range(at: 1), in: workingTitle) {
            year = Int(workingTitle[yRange])
            workingTitle = String(workingTitle[..<yRange.lowerBound])
        }

        workingTitle = cleanJunk(workingTitle)
        if workingTitle.isEmpty {
            workingTitle = cleanJunk(normalized)
        }
        if workingTitle.isEmpty {
            workingTitle = normalized
        }

        return ParsedFilename(
            title: workingTitle,
            year: year,
            season: season,
            episode: episode,
            episodeTitle: nil,
            resolutionBadge: resBadge,
            codecBadge: codecBadge,
            mediaType: mediaType
        )
    }

    private static func normalizeString(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\((?!19\d{2}|20[0-3]\d)[^\)]*\)"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return s
    }

    private static func cleanJunk(_ input: String) -> String {
        var working = input
        let junkTokens = [
            "2160p", "1080p", "720p", "480p", "4k", "uhd", "fhd", "hd",
            "bluray", "blu-ray", "bdrip", "brrip", "webrip", "web-dl", "web dl", "web",
            "hdtv", "dvdrip", "hdrip", "remux", "extended", "directors cut", "uncut",
            "hevc", "x265", "x264", "h265", "h264", "10bit", "8bit", "hdr", "hdr10",
            "dts", "aac", "ac3", "ddp", "atmos", "truehd",
            "farsi", "persian", "dubbed", "duble", "sub", "softsub", "hardsub",
            "film2movie", "zarfilm", "digimoviez", "30nama", "mobomovie",
            "yts", "rarbg", "psa", "ettv", "evo", "nf", "amzn", "dsnp", "atvp", "hmax"
        ]
        for token in junkTokens {
            if let r = working.range(of: "\\b\(token)\\b", options: [.regularExpression, .caseInsensitive]) {
                working = String(working[..<r.lowerBound])
            }
        }
        return working
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "-–—()[] "))
    }

    private static func detectSeasonFromFolders(_ folders: [String]) -> Int? {
        for folder in folders.reversed() {
            let norm = normalizeString(folder)
            if let regex = try? NSRegularExpression(pattern: #"(?i)^(?:season|series|s)\s*0?(\d{1,2})$"#),
               let match = regex.firstMatch(in: norm, range: NSRange(norm.startIndex..., in: norm)),
               let sRange = Range(match.range(at: 1), in: norm) {
                return Int(norm[sRange])
            }
        }
        return nil
    }

    private static func resolveSeriesTitleFromFolders(_ folders: [String]) -> String? {
        let generic = Set(["movies", "series", "tv", "tv shows", "shows", "films", "downloads", "documents", "infuseipad", "dim", "video", "videos"])
        for folder in folders.reversed() {
            let norm = normalizeString(folder)
            if let regex = try? NSRegularExpression(pattern: #"(?i)^(?:season|series|s)\s*0?\d{1,2}$"#),
               regex.firstMatch(in: norm, range: NSRange(norm.startIndex..., in: norm)) != nil {
                continue
            }
            let cleaned = cleanJunk(norm)
            if !cleaned.isEmpty && !generic.contains(cleaned.lowercased()) {
                return cleaned
            }
        }
        return nil
    }
}
