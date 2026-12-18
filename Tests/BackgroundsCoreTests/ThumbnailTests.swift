import Foundation
import Testing
@testable import BackgroundsCore

@Test func thumbnailDownsamplesAndCaches() async throws {
    let dir = tempDir()
    let img = tempDir().appendingPathComponent("big.png")
    writeImage(img, width: 2000, height: 1000)
    let cache = ThumbnailCache(dir: dir)
    let t = await cache.thumbnail(for: img, maxPixel: 400)
    #expect(t?.width == 400)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 1)
    let again = await cache.thumbnail(for: img, maxPixel: 400)
    #expect(again != nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 1)
}

@Test func thumbnailOfMissingFileIsNil() async {
    let cache = ThumbnailCache(dir: tempDir())
    #expect(await cache.thumbnail(for: URL(fileURLWithPath: "/nope/x.png"), maxPixel: 100) == nil)
}

@Test func memoryCacheIsBoundedByBytes() async {
    let cache = ThumbnailCache(dir: tempDir(), memoryLimitBytes: 3_000_000)
    for i in 0..<3 {
        let img = tempDir().appendingPathComponent("i\(i).png")
        writeImage(img, width: 1000, height: 500)
        _ = await cache.thumbnail(for: img, maxPixel: 1000)   // ~2 MB decoded each
    }
    #expect(await cache.memoryBytes <= 3_000_000)
}

@Test func uncachedThumbnailSkipsMemory() async {
    let cache = ThumbnailCache(dir: tempDir())
    let img = tempDir().appendingPathComponent("big.png")
    writeImage(img, width: 2000, height: 1000)
    #expect(await cache.thumbnail(for: img, maxPixel: 2000, keepInMemory: false) != nil)
    #expect(await cache.memoryBytes == 0)
}

@Test func purgeEmptiesMemory() async {
    let cache = ThumbnailCache(dir: tempDir())
    let img = tempDir().appendingPathComponent("p.png")
    writeImage(img, width: 400, height: 200)
    _ = await cache.thumbnail(for: img, maxPixel: 400)
    await cache.purgeMemory()
    #expect(await cache.memoryBytes == 0)
}

@Test func thumbnailWritesAreAtomic() async throws {
    // A reader must never find a partially written cache file: generation writes to a temp
    // name and renames it into place, so only finished ".jpg" files ever appear.
    let dir = tempDir()
    let img = tempDir().appendingPathComponent("big.png")
    writeImage(img, width: 3000, height: 1500)
    let cache = ThumbnailCache(dir: dir)
    async let a = cache.thumbnail(for: img, maxPixel: 1200)
    async let b = ThumbnailCache(dir: dir).thumbnail(for: img, maxPixel: 1200)
    _ = await (a, b)
    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
    #expect(files.count == 1)
    #expect(files.allSatisfy { $0.hasSuffix(".jpg") })
}
