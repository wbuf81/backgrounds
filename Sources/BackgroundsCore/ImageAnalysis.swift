import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

public struct ImageStats: Codable, Sendable, Equatable {
    public let luminance: Double
    public let palette: [String]
}

/// Average luminance + dominant colors from a 64px downsample, cached on disk by path+mtime+size.
public final class ImageAnalyzer: Sendable {
    let cacheDir: URL

    public init(cacheDir: URL) {
        self.cacheDir = cacheDir
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    public func stats(for url: URL) -> ImageStats {
        let cacheFile = cacheDir.appendingPathComponent(fileCacheKey(url, extra: "stats") + ".json")
        if let data = try? Data(contentsOf: cacheFile), let s = try? JSONDecoder().decode(ImageStats.self, from: data) {
            return s
        }
        let s = compute(url)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: cacheFile) }
        return s
    }

    func compute(_ url: URL) -> ImageStats {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 64,
              ] as CFDictionary) else { return ImageStats(luminance: 0, palette: []) }
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return ImageStats(luminance: 0, palette: [])
        }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var lum = 0.0
        var buckets: [Int: Int] = [:]
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Int(px[i]), g = Int(px[i + 1]), b = Int(px[i + 2])
            lum += (0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)) / 255
            buckets[(r >> 4) << 8 | (g >> 4) << 4 | (b >> 4), default: 0] += 1
        }
        let palette = buckets.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(6)
            .map { k, _ in
                String(format: "#%02x%02x%02x", ((k >> 8) & 0xF) << 4 | 8, ((k >> 4) & 0xF) << 4 | 8, (k & 0xF) << 4 | 8)
            }
        return ImageStats(luminance: lum / Double(w * h), palette: palette)
    }
}

/// Stable cache key for a file: SHA-256 of path, mtime, size and an extra discriminator.
func fileCacheKey(_ url: URL, extra: String) -> String {
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    let size = attrs?[.size] as? Int ?? 0
    let digest = SHA256.hash(data: Data("\(url.path)|\(mtime)|\(size)|\(extra)".utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
}

/// Port of the HTML's derivePalette: up to 5 unique colors, favoring saturated mid-lightness.
public func derivePalette(_ palettes: [[String]]) -> [String] {
    var seen = Set<String>(), unique: [String] = []
    for c in palettes.joined() where seen.insert(c).inserted { unique.append(c) }
    func score(_ hex: String) -> Double {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2, d = mx - mn
        let s = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        return s * (1 - abs(l - 0.55) * 1.4)
    }
    return Array(unique.enumerated().sorted { a, b in
        let sa = score(a.element), sb = score(b.element)
        return sa != sb ? sa > sb : a.offset < b.offset
    }.prefix(5).map(\.element))
}
