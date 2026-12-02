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

    static func parse(_ filename: String) -> ParsedFilename {
        let base = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        let normalized = base
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "  +", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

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

        // Detect S01E02 or 1x02 pattern
        var season: Int?
        var episode: Int?
        var mediaType: MediaType = .movie
        var workingTitle = normalized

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

        // Detect Year (1920..2035)
        var year: Int?
        if let yRegex = try? NSRegularExpression(pattern: #"\b(19\d{2}|20[0-3]\d)\b"#),
           let yMatch = yRegex.firstMatch(in: workingTitle, range: NSRange(workingTitle.startIndex..., in: workingTitle)),
           let yRange = Range(yMatch.range(at: 1), in: workingTitle) {
            year = Int(workingTitle[yRange])
            workingTitle = String(workingTitle[..<yRange.lowerBound])
                .replacingOccurrences(of: "(", with: "")
                .replacingOccurrences(of: "[", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Strip trailing release tags if no year found
        let junkTokens = [
            "2160p", "1080p", "720p", "4k", "uhd", "bluray", "bdrip", "webrip", "web-dl", "web dl",
            "hdtv", "hevc", "x265", "x264", "h265", "h264", "10bit", "hdr", "dts", "aac", "ac3", "remux"
        ]
        for token in junkTokens {
            if let r = workingTitle.range(of: "\\b\(token)\\b", options: [.regularExpression, .caseInsensitive]) {
                workingTitle = String(workingTitle[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        workingTitle = workingTitle
            .trimmingCharacters(in: CharacterSet(charactersIn: "-–—()[] "))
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
}
