import Foundation
import Testing
@testable import BackgroundsCore

func t(_ key: String, name: String? = nil, walls: Int = 1, light: Bool = false,
       added: Date = .distantPast, discover: Bool = false) -> Theme {
    let parts = key.split(separator: "/").map(String.init)
    let ws = (0..<walls).map { Wallpaper(relPath: "\(key)/\($0).png", url: URL(fileURLWithPath: "/x/\(key)/\($0).png"),
                                         title: "W\($0)", pixelWidth: 1, pixelHeight: 1) }
    return Theme(key: key, source: parts[0], folder: parts[1], name: name ?? parts[1], wallpapers: ws,
                 colors: [], isLight: light, repo: nil, added: added, fromDiscover: discover)
}

let d0 = Date(timeIntervalSince1970: 1_700_000_000)
let lib = [
    t("bjarneo/Nord", walls: 4, added: d0),
    t("bjarneo/Ayu Light", walls: 2, light: true, added: d0.addingTimeInterval(100)),
    t("HANCORE-linux/Kanso", walls: 12, added: d0.addingTimeInterval(300), discover: true),
    t("tcballard/Bluechip", walls: 3, added: d0.addingTimeInterval(200)),
]

@Test func sortsByRecentNameAndWallpapers() {
    var v = BrowseOptions()
    v.sort = .recent
    #expect(v.apply(to: lib).map(\.folder) == ["Kanso", "Bluechip", "Ayu Light", "Nord"])
    v.sort = .name
    #expect(v.apply(to: lib).map(\.folder) == ["Ayu Light", "Bluechip", "Kanso", "Nord"])
    v.sort = .wallpapers
    #expect(v.apply(to: lib).map(\.folder) == ["Kanso", "Nord", "Bluechip", "Ayu Light"])
    v.sort = .author   // by source (case-insensitive), then name
    #expect(v.apply(to: lib).map(\.folder) == ["Ayu Light", "Nord", "Kanso", "Bluechip"])
}

@Test func defaultSortIsRecent() {
    #expect(BrowseOptions().sort == .recent)
}

@Test func filtersCombine() {
    var v = BrowseOptions()
    v.sort = .name
    v.sources = ["bjarneo", "tcballard"]
    #expect(v.apply(to: lib).map(\.folder) == ["Ayu Light", "Bluechip", "Nord"])
    v.tone = .light
    #expect(v.apply(to: lib).map(\.folder) == ["Ayu Light"])

    var f = BrowseOptions()
    f.sort = .name
    f.favoritesOnly = true
    #expect(f.apply(to: lib, favorites: ["bjarneo/Nord", "gone/Old"]).map(\.folder) == ["Nord"])
    f.favoritesOnly = false
    f.inRotationOnly = true
    #expect(f.apply(to: lib, selected: ["tcballard/Bluechip"]).map(\.folder) == ["Bluechip"])
    f.inRotationOnly = false
    f.discoverOnly = true
    #expect(f.apply(to: lib).map(\.folder) == ["Kanso"])
}

@Test func searchMatchesNameSourceAndWallpaperTitles() {
    var v = BrowseOptions()
    #expect(v.apply(to: lib, query: "hancore").map(\.folder) == ["Kanso"])
    #expect(v.apply(to: lib, query: "ayu").map(\.folder) == ["Ayu Light"])
    v.sort = .name
    #expect(v.apply(to: lib, query: "  ").count == 4)
}

@Test func activeFilterCountAndReset() {
    var v = BrowseOptions()
    #expect(v.activeFilterCount == 0)
    v.sources = ["a", "b"]; v.tone = .dark; v.favoritesOnly = true
    #expect(v.activeFilterCount == 3)
    v.clearFilters()
    #expect(v.activeFilterCount == 0)
    #expect(v.sort == .recent)
}

@Test func newMeansAddedInTheLastWeek() {
    let now = d0.addingTimeInterval(10 * 86400)
    #expect(t("a/b", added: now.addingTimeInterval(-6 * 86400)).isNew(now: now))
    #expect(!t("a/b", added: now.addingTimeInterval(-8 * 86400)).isNew(now: now))
}

@Test func scannerRecordsDateAddedAndDiscoverOrigin() throws {
    let root = tempDir()
    let a = root.appendingPathComponent("someone/Alpha")
    try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
    writeImage(a.appendingPathComponent("1.png"), gray: 0.2)
    let when = Date(timeIntervalSince1970: 1_750_000_000)
    try FileManager.default.setAttributes([.creationDate: when], ofItemAtPath: a.path)
    try ThemesFile.upsert(root: root, source: "someone", folder: "Alpha",
                          meta: ThemeMeta(display: nil, light: false, colors: ["#111111"], repo: nil, works: nil, discover: true))
    let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("themes.json")),
                                     analyzer: ImageAnalyzer(cacheDir: tempDir()))
    #expect(themes.first?.added == when)
    #expect(themes.first?.fromDiscover == true)
}

@Test func installerMarksThemesAsFromDiscover() async throws {
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: lhFake(), trasher: FakeTrasher())
    _ = try await installer.install(try await installer.inspect(ThemeListing(repo: lhRepo, name: "Last Horizon")))
    #expect(MetaIndex.load(from: root.appendingPathComponent("themes.json"))
        .meta(source: "HANCORE-linux", folder: "Last Horizon")?.discover == true)
}

@Test func favoritesAndBrowseOptionsPersist() {
    let d = UserDefaults(suiteName: "browse-\(UUID())")!
    let s = SettingsStore(defaults: d)
    #expect(s.favorites.isEmpty)
    s.favorites = ["a/b"]
    var v = BrowseOptions(); v.sort = .name; v.tone = .light
    s.browse = v
    let again = SettingsStore(defaults: d)
    #expect(again.favorites == ["a/b"])
    #expect(again.browse == v)
}

@Test func originalCollectionIsNotNew() {
    let start = d0
    let now = start.addingTimeInterval(3 * 3600)
    let themes = [
        t("a/Old1", added: start), t("a/Old2", added: start.addingTimeInterval(60)),
        t("b/Later", added: start.addingTimeInterval(2 * 3600)),
    ]
    #expect(LibraryScanner.newKeys(themes, now: now) == ["b/Later"])
    // A week later nothing is new.
    #expect(LibraryScanner.newKeys(themes, now: start.addingTimeInterval(9 * 86400)).isEmpty)
    // A single-theme library has no "first batch" to compare against: nothing is new.
    #expect(LibraryScanner.newKeys([t("a/Only", added: start)], now: now).isEmpty)
}
