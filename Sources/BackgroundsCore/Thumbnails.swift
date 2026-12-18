import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Downsampled images for the gallery, cached as JPEGs on disk and (bounded by bytes) in memory.
/// Generation runs concurrently off the actor; the actor only guards the memory cache.
public actor ThumbnailCache {
    private let dir: URL
    private let memoryLimitBytes: Int
    private var memory: [String: CGImage] = [:]
    private var order: [String] = []
    /// Decoded bytes currently held in memory.
    public private(set) var memoryBytes = 0

    public init(dir: URL, memoryLimitBytes: Int = 160_000_000) {
        self.dir = dir
        self.memoryLimitBytes = memoryLimitBytes
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// `keepInMemory: false` is for one-off large images (the viewer) so they don't crowd out gallery thumbnails.
    public func thumbnail(for url: URL, maxPixel: Int, keepInMemory: Bool = true) async -> CGImage? {
        let key = fileCacheKey(url, extra: "thumb\(maxPixel)")
        if let img = memory[key] { return img }
        guard let img = await Self.load(url: url, maxPixel: maxPixel, file: dir.appendingPathComponent(key + ".jpg")) else {
            return nil
        }
        if keepInMemory && memory[key] == nil { remember(img, key) }
        return img
    }

    /// Drops every in-memory image (disk cache stays). Call when the gallery window closes.
    public func purgeMemory() {
        memory.removeAll()
        order.removeAll()
        memoryBytes = 0
    }

    private func remember(_ img: CGImage, _ key: String) {
        let cost = img.bytesPerRow * img.height
        guard cost <= memoryLimitBytes else { return }
        memory[key] = img
        order.append(key)
        memoryBytes += cost
        while memoryBytes > memoryLimitBytes, !order.isEmpty {
            let old = order.removeFirst()
            if let gone = memory.removeValue(forKey: old) { memoryBytes -= gone.bytesPerRow * gone.height }
        }
    }

    @concurrent nonisolated static func load(url: URL, maxPixel: Int, file: URL) async -> CGImage? {
        if let src = CGImageSourceCreateWithURL(file as CFURL, nil),
           let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            return img
        }
        guard FileManager.default.fileExists(atPath: url.path),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary) else { return nil }
        // Write to a temp name, then rename into place, so a concurrent reader never sees a partial file.
        let tmp = file.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
        if let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            if CGImageDestinationFinalize(dest) {
                _ = try? FileManager.default.replaceItemAt(file, withItemAt: tmp)
            }
            try? FileManager.default.removeItem(at: tmp)
        }
        return img
    }
}
