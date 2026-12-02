import Foundation
import UIKit
import CryptoKit
import WidgetKit

/// Syncs prioritized library slides (3-day new arrivals first) and downsampled artwork into the App Group container for DimWidget.
enum WidgetSyncService {
    static func sync(entries: [LibraryEntry]) async {
        guard let artDir = DimWidgetStorage.artworkDirectory else { return }

        let selectedEntries = Array(entries.prefix(16))
        var slides: [WidgetSlideItem] = []
        var keptFiles = Set<String>()

        for entry in selectedEntries {
            let primary = entry.primaryItem
            let artworkItem = backdropSourceItem(for: entry)

            var backdropFilename: String?
            if let bdImg = await loadBackdropImage(for: artworkItem) {
                let fname = "bd_\(hashedKey(primary.id)).jpg"
                let dest = artDir.appendingPathComponent(fname)
                if !FileManager.default.fileExists(atPath: dest.path),
                   let data = downsampledJPEG(bdImg, maxWidth: 960, quality: 0.82) {
                    try? data.write(to: dest, options: .atomic)
                }
                if FileManager.default.fileExists(atPath: dest.path) {
                    backdropFilename = fname
                    keptFiles.insert(fname)
                }
            }

            var logoFilename: String?
            if let logoStr = primary.logoURLString, let logoURL = URL(string: logoStr),
               let rawLogo = await ArtworkCache.shared.image(for: logoURL),
               let trimmed = ArtworkCache.shared.trimmedTransparentLogo(for: logoURL, rawImage: rawLogo) {
                let fname = "logo_\(hashedKey(primary.id)).png"
                let dest = artDir.appendingPathComponent(fname)
                if !FileManager.default.fileExists(atPath: dest.path),
                   let data = downsampledPNG(trimmed, maxWidth: 480) {
                    try? data.write(to: dest, options: .atomic)
                }
                if FileManager.default.fileExists(atPath: dest.path) {
                    logoFilename = fname
                    keptFiles.insert(fname)
                }
            }

            slides.append(
                WidgetSlideItem(
                    id: primary.id,
                    title: primary.seriesTitle ?? primary.title,
                    originalFilename: primary.originalFilename,
                    seriesTitle: primary.seriesTitle,
                    playButtonLabel: playLabel(for: primary),
                    progress: primary.progress,
                    backdropFilename: backdropFilename,
                    logoFilename: logoFilename,
                    dateAdded: entry.dateAdded
                )
            )
        }

        // Remove stale widget artwork files
        if let existing = try? FileManager.default.contentsOfDirectory(at: artDir, includingPropertiesForKeys: nil) {
            for url in existing where !keptFiles.contains(url.lastPathComponent) {
                try? FileManager.default.removeItem(at: url)
            }
        }

        DimWidgetStorage.saveSlides(slides)
        if DimWidgetStorage.currentIndex(count: max(1, slides.count)) >= slides.count {
            DimWidgetStorage.setCurrentIndex(0)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: DimWidgetConstants.widgetKind)
    }

    private static func backdropSourceItem(for entry: LibraryEntry) -> MediaItem {
        switch entry {
        case .movie(let m):
            return m
        case .series(let s):
            return s.episodes.first(where: { $0.backdropURLString != nil })
                ?? s.episodes.first(where: { $0.backdropPath != nil })
                ?? s.episodes.first(where: { $0.episodeStillURLString != nil })
                ?? s.representative
        }
    }

    private static func loadBackdropImage(for item: MediaItem) async -> UIImage? {
        if let bd = item.backdropURLString, let url = URL(string: bd),
           let img = await ArtworkCache.shared.image(for: url) {
            return img
        }
        if let path = item.backdropPath, let img = ArtworkCache.shared.localImage(at: path) {
            return img
        }
        if let still = item.episodeStillURLString, let url = URL(string: still),
           let img = await ArtworkCache.shared.image(for: url) {
            return img
        }
        if let poster = item.posterURLString, let url = URL(string: poster),
           let img = await ArtworkCache.shared.image(for: url) {
            return img
        }
        if let posterPath = item.posterPath, let img = ArtworkCache.shared.localImage(at: posterPath) {
            return img
        }
        return nil
    }

    private static func playLabel(for item: MediaItem) -> String {
        if item.isInProgress {
            let total = max(0, Int(item.watchedSeconds))
            let h = total / 3600
            let m = (total % 3600) / 60
            let s = total % 60
            return String(format: "Resume %02d:%02d:%02d", h, m, s)
        }
        if item.mediaType == .episode, let s = item.season, let e = item.episode {
            return "Play S\(s) · E\(e)"
        }
        return "Play"
    }

    private static func hashedKey(_ raw: String) -> String {
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private static func downsampledJPEG(_ image: UIImage, maxWidth: CGFloat, quality: CGFloat) -> Data? {
        let resized = resizeIfNeeded(image, maxWidth: maxWidth, opaque: true)
        return resized.jpegData(compressionQuality: quality)
    }

    private static func downsampledPNG(_ image: UIImage, maxWidth: CGFloat) -> Data? {
        let resized = resizeIfNeeded(image, maxWidth: maxWidth, opaque: false)
        return resized.pngData()
    }

    private static func resizeIfNeeded(_ image: UIImage, maxWidth: CGFloat, opaque: Bool) -> UIImage {
        let size = image.size
        guard size.width > maxWidth, size.width > 0 else { return image }
        let scale = maxWidth / size.width
        let newSize = CGSize(width: maxWidth, height: max(1, size.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
