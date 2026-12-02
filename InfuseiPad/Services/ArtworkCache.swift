import Foundation
import UIKit
import CryptoKit

/// Persistent two-tier (memory + disk) artwork cache so covers and backdrops never re-download on app launch.
final class ArtworkCache {
    static let shared = ArtworkCache()

    private let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 450
        cache.totalCostLimit = 220 * 1024 * 1024
        return cache
    }()

    private let trimmedLogoCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        return cache
    }()

    private let diskActor = ArtworkDiskActor()

    let cacheDirectory: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("InfuseiPad/ArtworkCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let legacyCacheDirectory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return caches.appendingPathComponent("InfuseArtwork", isDirectory: true)
    }()

    private init() {
        migrateLegacyThumbnailsIfNeeded()
    }

    /// Synchronous in-memory lookup for zero-flicker SwiftUI rendering.
    func memoryImage(for url: URL) -> UIImage? {
        memoryCache.object(forKey: url.absoluteString as NSString)
    }

    /// Synchronous in-memory lookup for local file paths.
    func memoryImage(forLocalPath path: String) -> UIImage? {
        memoryCache.object(forKey: ("file://" + path) as NSString)
    }

    /// Loads a local file path (resolving inside current ArtworkCache directory if app container UUID changed).
    func localImage(at path: String) -> UIImage? {
        if let cached = memoryImage(forLocalPath: path) {
            return cached
        }
        let resolvedPath: String
        if FileManager.default.fileExists(atPath: path) {
            resolvedPath = path
        } else {
            let filename = URL(fileURLWithPath: path).lastPathComponent
            let candidate = cacheDirectory.appendingPathComponent(filename).path
            guard FileManager.default.fileExists(atPath: candidate) else { return nil }
            resolvedPath = candidate
        }
        guard let img = UIImage(contentsOfFile: resolvedPath) else { return nil }
        memoryCache.setObject(img, forKey: ("file://" + path) as NSString, cost: imageCost(img))
        return img
    }

    /// Loads from memory -> disk -> network (and persists atomically to disk).
    func image(for url: URL) async -> UIImage? {
        if let mem = memoryImage(for: url) {
            return mem
        }
        let diskURL = fileURL(for: url)
        if let img = await diskActor.loadOrFetch(url: url, diskURL: diskURL) {
            memoryCache.setObject(img, forKey: url.absoluteString as NSString, cost: imageCost(img))
            return img
        }
        return nil
    }

    /// Prefetches an array of optional URL strings sequentially/bounded in background without duplicating work.
    func prefetch(urlStrings: [String?]) async {
        var seen = Set<String>()
        for raw in urlStrings {
            guard let raw, !raw.isEmpty, seen.insert(raw).inserted,
                  let url = URL(string: raw),
                  url.scheme == "http" || url.scheme == "https" else { continue }
            let diskURL = fileURL(for: url)
            if FileManager.default.fileExists(atPath: diskURL.path) {
                continue
            }
            _ = await image(for: url)
        }
    }

    func thumbnailFileURL(forKey key: String) -> URL {
        cacheDirectory.appendingPathComponent("\(key)_thumb.jpg")
    }

    func storeLocalThumbnail(_ data: Data, forKey key: String) -> String? {
        let dest = thumbnailFileURL(forKey: key)
        do {
            try data.write(to: dest, options: .atomic)
            if let img = UIImage(data: data) {
                memoryCache.setObject(img, forKey: ("file://" + dest.path) as NSString, cost: imageCost(img))
            }
            return dest.path
        } catch {
            return nil
        }
    }

    func clearCache() async {
        memoryCache.removeAllObjects()
        await diskActor.clearDirectories([cacheDirectory, legacyCacheDirectory])
    }

    func cacheSizeString() async -> String {
        let bytes = await diskActor.directorySize([cacheDirectory, legacyCacheDirectory])
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Ensures a fetched title logo has a transparent background and trims empty transparent margins
    /// so every movie/series logo renders at a consistent visual scale.
    func trimmedTransparentLogo(for url: URL, rawImage: UIImage) -> UIImage? {
        if let cached = trimmedLogoCache.object(forKey: url.absoluteString as NSString) {
            return cached
        }
        guard isTransparentLogo(rawImage), let cg = rawImage.cgImage else { return nil }
        let w = cg.width
        let h = cg.height
        guard w > 4, h > 4 else { return nil }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return rawImage
        }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var minX = w
        var minY = h
        var maxX = -1
        var maxY = -1
        for y in 0..<h {
            let rowOffset = y * w * 4
            for x in 0..<w {
                if pixels[rowOffset + x * 4 + 3] >= 18 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let cropRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        let result: UIImage
        if let cropped = cg.cropping(to: cropRect) {
            result = UIImage(cgImage: cropped, scale: rawImage.scale, orientation: rawImage.imageOrientation)
        } else {
            result = rawImage
        }
        trimmedLogoCache.setObject(result, forKey: url.absoluteString as NSString)
        return result
    }

    func memoryTrimmedLogo(for url: URL) -> UIImage? {
        if let trimmed = trimmedLogoCache.object(forKey: url.absoluteString as NSString) {
            return trimmed
        }
        if let raw = memoryImage(for: url) {
            return trimmedTransparentLogo(for: url, rawImage: raw)
        }
        return nil
    }

    /// Ensures a fetched title logo actually has a transparent background (no opaque box).
    func isTransparentLogo(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let alpha = cg.alphaInfo
        if alpha == .none || alpha == .noneSkipFirst || alpha == .noneSkipLast {
            return false
        }
        let size = 16
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }
        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))

        let corners = [(0, 0), (size - 1, 0), (0, size - 1), (size - 1, size - 1)]
        var transparentCorners = 0
        for (x, y) in corners {
            let idx = (y * size + x) * 4 + 3
            if pixels[idx] < 24 {
                transparentCorners += 1
            }
        }
        return transparentCorners >= 3
    }

    private func fileURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(hex).img")
    }

    private func imageCost(_ image: UIImage) -> Int {
        Int(image.size.width * image.size.height * image.scale * image.scale * 4)
    }

    private func migrateLegacyThumbnailsIfNeeded() {
        guard FileManager.default.fileExists(atPath: legacyCacheDirectory.path),
              let items = try? FileManager.default.contentsOfDirectory(at: legacyCacheDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for src in items {
            let dst = cacheDirectory.appendingPathComponent(src.lastPathComponent)
            if !FileManager.default.fileExists(atPath: dst.path) {
                try? FileManager.default.moveItem(at: src, to: dst)
            }
        }
    }
}

private actor ArtworkDiskActor {
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 20
        cfg.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        return URLSession(configuration: cfg)
    }()

    func loadOrFetch(url: URL, diskURL: URL) async -> UIImage? {
        // 1. Check persistent disk file first
        if FileManager.default.fileExists(atPath: diskURL.path),
           let data = try? Data(contentsOf: diskURL),
           let img = UIImage(data: data) {
            return img
        }

        // 2. Deduplicate concurrent downloads for the exact same URL
        if let existing = inFlight[url] {
            return await existing.value
        }

        let task = Task<UIImage?, Never> {
            var req = URLRequest(url: url)
            req.cachePolicy = .returnCacheDataElseLoad
            req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await session.data(for: req)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return nil
                }
                guard let img = UIImage(data: data) else { return nil }
                try? data.write(to: diskURL, options: .atomic)
                return img
            } catch {
                return nil
            }
        }

        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil
        return result
    }

    func clearDirectories(_ dirs: [URL]) {
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        for dir in dirs {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    func directorySize(_ dirs: [URL]) -> Int64 {
        var total: Int64 = 0
        for dir in dirs {
            guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else {
                continue
            }
            for u in urls {
                let s = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                total += Int64(s)
            }
        }
        return total
    }
}
