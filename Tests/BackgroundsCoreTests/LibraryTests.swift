import Foundation
import Testing
@testable import BackgroundsCore

@Test func scanFindsOnlyThemeFoldersWithImages() {
    let root = makeLibrary()
    let themes = LibraryScanner.scan(root: root, meta: fixtureMeta(), analyzer: ImageAnalyzer(cacheDir: tempDir()))
    #expect(themes.map(\.key) == ["bjarneo/Nord", "tcballard/Rosé Thing"])
}

@Test func scanUsesMetadataWhenPresent() {
    let root = makeLibrary()
    let themes = LibraryScanner.scan(root: root, meta: fixtureMeta(), analyzer: ImageAnalyzer(cacheDir: tempDir()))
    let nord = themes[0]
    #expect(nord.wallpapers.map(\.relPath) == ["bjarneo/Nord/a-6k.jpg", "bjarneo/Nord/b-6k.jpg"])
    #expect(nord.colors == ["#4c566a", "#5e81ac", "#81a1c1", "#88c0d0", "#e5e9f0"])
    #expect(nord.isLight == false)
    #expect(nord.name == "Nord")
    #expect(nord.wallpapers[0].pixelWidth == 32 && nord.wallpapers[0].pixelHeight == 20)
}

@Test func scanFallsBackWithoutMetadata() {
    let root = makeLibrary()
    let themes = LibraryScanner.scan(root: root, meta: fixtureMeta(), analyzer: ImageAnalyzer(cacheDir: tempDir()))
    let t = themes[1]
    #expect(t.isLight == true)
    #expect(t.name == "Rosé Thing")
    #expect(t.wallpapers[0].title == "X")
    #expect(FileManager.default.fileExists(atPath: t.wallpapers[0].url.path))
    #expect(!t.colors.isEmpty)
}

@Test func derivePaletteDedupesAndPrefersSaturated() {
    let p = derivePalette([["#000000", "#ff0000"], ["#ff0000", "#00ff00"]])
    #expect(Set(p).count == p.count)
    #expect(p.first != "#000000")
}

@Test func analyzerCachesStats() throws {
    let cache = tempDir()
    let img = tempDir().appendingPathComponent("w.png")
    writeImage(img, gray: 1)
    let a = ImageAnalyzer(cacheDir: cache)
    let s1 = a.stats(for: img)
    #expect(s1.luminance > 0.9)
    #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).count == 1)
    #expect(a.stats(for: img) == s1)
}

@Test func realLibrary() throws {
    guard ProcessInfo.processInfo.environment["REAL_LIBRARY"] != nil else { return }
    let root = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/Backgrounds")
    let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("themes.json")),
                                     analyzer: ImageAnalyzer(cacheDir: tempDir()))
    #expect(themes.count == 58)
    #expect(themes.reduce(0) { $0 + $1.wallpapers.count } == 256)
}

@Test func signatureChangesWhenAThemeOrImageIsAdded() throws {
    let root = makeLibrary()
    let s0 = LibraryScanner.signature(root: root)
    #expect(LibraryScanner.signature(root: root) == s0)
    Thread.sleep(forTimeInterval: 0.01)
    writeImage(root.appendingPathComponent("bjarneo/Nord/c-6k.jpg"), type: .jpeg)
    let s1 = LibraryScanner.signature(root: root)
    #expect(s1 != s0)
    writeImage(root.appendingPathComponent("someone/New Theme/1.png"))
    #expect(LibraryScanner.signature(root: root) != s1)
}

@Test func oldThemesJSONStillLoads() {
    let idx = fixtureMeta()
    let root = makeLibrary()
    let themes = LibraryScanner.scan(root: root, meta: idx, analyzer: ImageAnalyzer(cacheDir: tempDir()))
    #expect(!themes.isEmpty)
    #expect(themes.allSatisfy { $0.slug == nil && $0.commit == nil && $0.files == nil })
}

@Test func scannerCarriesInstallRecords() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("themes.json")),
                                     analyzer: ImageAnalyzer(cacheDir: tempDir()))
    let theme = try #require(themes.first)
    #expect(theme.slug == "lasthorizon" && theme.commit == t.commit && theme.files?.count == 4)
}
