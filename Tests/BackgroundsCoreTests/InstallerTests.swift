import Foundation
import Testing
import UniformTypeIdentifiers
@testable import BackgroundsCore

// MARK: - Parsing

@Test func parsesGitHubRepoURLs() {
    let want = GitHubRepo(owner: "HANCORE-linux", name: "omarchy-lasthorizon-theme")
    #expect(GitHubRepo.parse("https://github.com/HANCORE-linux/omarchy-lasthorizon-theme") == want)
    #expect(GitHubRepo.parse("https://github.com/HANCORE-linux/omarchy-lasthorizon-theme.git") == want)
    #expect(GitHubRepo.parse("github.com/HANCORE-linux/omarchy-lasthorizon-theme/tree/main/backgrounds") == want)
    #expect(GitHubRepo.parse("  https://github.com/HANCORE-linux/omarchy-lasthorizon-theme/  ") == want)
    #expect(GitHubRepo.parse("https://github.com/HANCORE-linux") == nil)
    #expect(GitHubRepo.parse("https://example.com/a/b") == nil)
    #expect(GitHubRepo.parse("https://github.com/some-one/a.b_c-d") == GitHubRepo(owner: "some-one", name: "a.b_c-d"))
}

@Test func repoOwnerAndNameAreSafeFolderAndURLParts() {
    for bad in ["https://github.com/../x", "https://github.com/./x", "github.com/o/..", "github.com/o/.",
                "github.com/-o/x", "github.com/o_o/x", "github.com/o%20o/x", "github.com/o/x y"] {
        #expect(GitHubRepo.parse(bad) == nil, "\(bad)")
    }
}

@Test func recognizesMarketplaceThemePages() {
    #expect(Marketplace.themeSlug(URL(string: "https://themes.omarchy.org/themes/lasthorizon")!) == "lasthorizon")
    #expect(Marketplace.themeSlug(URL(string: "https://themes.omarchy.org/themes/lasthorizon?x=1#top")!) == "lasthorizon")
    #expect(Marketplace.themeSlug(URL(string: "https://themes.omarchy.org/")!) == nil)
    #expect(Marketplace.themeSlug(URL(string: "https://themes.omarchy.org/artists")!) == nil)
    #expect(Marketplace.themeSlug(URL(string: "https://example.com/themes/x")!) == nil)
}

@Test func listingFromRepoAloneGetsANameFromTheRepo() {
    let l = ThemeListing(repo: GitHubRepo(owner: "someone", name: "omarchy-tokyo-night_theme"))
    #expect(l.name == "Tokyo Night")
    #expect(l.author == "someone")
    #expect(ThemeListing(repo: GitHubRepo(owner: "a", name: "omarchy-lasthorizon-theme")).name == "Lasthorizon")
}

@Test func parsesColorsToml() throws {
    let toml = try String(contentsOf: fixtureURL("colors-lasthorizon.toml"), encoding: .utf8)
    let c = ThemeColors(toml: toml)
    #expect(c.isLight == false)
    #expect(c.colors == ["#c38b7b", "#87a9b0", "#b59790", "#c4d8e2", "#a5a0b6"])
    #expect(ThemeColors(toml: "mode = \"light\"\naccent = \"#ABCDEF\"").colors == ["#abcdef"])
    #expect(ThemeColors(toml: "mode = \"light\"").isLight == true)
}

// MARK: - Installing

final class FakeHTTP: HTTPClient, @unchecked Sendable {
    var routes: [String: (Int, [String: String], Data)] = [:]
    var requests: [(url: String, headers: [String: String])] = []
    var requested: [String] { requests.map(\.url) }
    /// URLs that fail like a dropped connection.
    var failing: Set<String> = []
    func get(_ url: URL, headers: [String: String]) async throws -> (Data, HTTPURLResponse) {
        requests.append((url.absoluteString, headers))
        if failing.contains(url.absoluteString) { throw URLError(.networkConnectionLost) }
        let (code, headers, data) = routes[url.absoluteString] ?? (404, [:], Data())
        return (data, HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: headers)!)
    }
}

func imageData(gray: CGFloat = 0.5, type: UTType = .png) -> Data {
    let u = tempDir().appendingPathComponent("x." + (type.preferredFilenameExtension ?? "png"))
    writeImage(u, gray: gray, type: type)
    return try! Data(contentsOf: u)
}

let lhRepo = GitHubRepo(owner: "HANCORE-linux", name: "omarchy-lasthorizon-theme")
let treeURL = "https://api.github.com/repos/HANCORE-linux/omarchy-lasthorizon-theme/git/trees/HEAD?recursive=1"
let rawBase = "https://raw.githubusercontent.com/HANCORE-linux/omarchy-lasthorizon-theme/HEAD/"

func treeJSON(_ paths: [String]) -> Data {
    let items = paths.map { ["path": $0, "type": "blob"] } + [["path": "backgrounds", "type": "tree"]]
    return try! JSONSerialization.data(withJSONObject: ["tree": items, "truncated": false])
}

func lhFake() -> FakeHTTP {
    let f = FakeHTTP()
    f.routes[treeURL] = (200, [:], treeJSON(["README.md", "colors.toml", "preview.png",
                                             "backgrounds/BG1.jpeg", "backgrounds/BG 2.png", "backgrounds/notes.txt"]))
    f.routes[rawBase + "backgrounds/BG1.jpeg"] = (200, [:], imageData(type: .jpeg))
    f.routes[rawBase + "backgrounds/BG%202.png"] = (200, [:], imageData())
    f.routes[rawBase + "colors.toml"] = (200, [:], try! Data(contentsOf: fixtureURL("colors-lasthorizon.toml")))
    return f
}

@Test func inspectFindsOnlyImagesInBackgroundsFolder() async throws {
    let installer = ThemeInstaller(root: tempDir(), http: lhFake())
    let remote = try await installer.inspect(ThemeListing(repo: lhRepo, name: "Last Horizon", author: "HANCORE-linux"))
    #expect(remote.imagePaths == ["backgrounds/BG 2.png", "backgrounds/BG1.jpeg"])
    #expect(remote.colorsPath == "colors.toml")
}

@Test func installDownloadsImagesAndWritesMetadata() async throws {
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: lhFake(), trasher: FakeTrasher())
    let listing = ThemeListing(repo: lhRepo, name: "Last Horizon", author: "HANCORE-linux")
    #expect(installer.isInstalled(listing) == false)
    let folder = try await installer.install(try await installer.inspect(listing))
    #expect(folder.path == root.appendingPathComponent("HANCORE-linux/Last Horizon").path)
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["BG1.jpeg", "BG 2.png"])
    #expect(installer.isInstalled(listing))
    let meta = MetaIndex.load(from: root.appendingPathComponent("themes.json")).meta(source: "HANCORE-linux", folder: "Last Horizon")
    #expect(meta?.display == "Last Horizon")
    #expect(meta?.light == false)
    #expect(meta?.colors?.count == 5)
    #expect(meta?.repo?.absoluteString == "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme")
    // The scanner sees it, and no staging folder is left behind.
    let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("themes.json")),
                                     analyzer: ImageAnalyzer(cacheDir: tempDir()))
    #expect(themes.map(\.key) == ["HANCORE-linux/Last Horizon"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["HANCORE-linux", "themes.json"])
}

@Test func installSkipsFilesThatAreNotRealImages() async throws {
    let f = lhFake()
    f.routes[rawBase + "backgrounds/BG%202.png"] = (200, [:], Data("<html>not found</html>".utf8))
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: f, trasher: FakeTrasher())
    let folder = try await installer.install(try await installer.inspect(ThemeListing(repo: lhRepo)))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["BG1.jpeg"])
}

@Test func themeWithoutWallpapersIsAnError() async {
    let f = FakeHTTP()
    f.routes[treeURL] = (200, [:], treeJSON(["colors.toml", "preview.png"]))
    let installer = ThemeInstaller(root: tempDir(), http: f)
    await #expect(throws: InstallError.noWallpapers) {
        _ = try await installer.inspect(ThemeListing(repo: lhRepo))
    }
}

@Test func allDownloadsInvalidIsAnErrorAndLeavesNothing() async throws {
    let f = lhFake()
    f.routes[rawBase + "backgrounds/BG1.jpeg"] = (404, [:], Data())
    f.routes[rawBase + "backgrounds/BG%202.png"] = (200, [:], Data("nope".utf8))
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: f, trasher: FakeTrasher())
    let remote = try await installer.inspect(ThemeListing(repo: lhRepo))
    await #expect(throws: InstallError.noWallpapers) { _ = try await installer.install(remote) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
}

@Test func rateLimitReportsResetTime() async {
    let f = FakeHTTP()
    f.routes[treeURL] = (403, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1900000000"], Data())
    let installer = ThemeInstaller(root: tempDir(), http: f)
    await #expect(throws: InstallError.rateLimited(resetsAt: Date(timeIntervalSince1970: 1_900_000_000))) {
        _ = try await installer.inspect(ThemeListing(repo: lhRepo))
    }
}

@Test func inspectIsCachedPerRepo() async throws {
    let f = lhFake()
    let installer = ThemeInstaller(root: tempDir(), http: f)
    _ = try await installer.inspect(ThemeListing(repo: lhRepo))
    _ = try await installer.inspect(ThemeListing(repo: lhRepo))
    #expect(f.requested.filter { $0 == treeURL }.count == 1)
}

@Test func folderNamesAreSafe() {
    let installer = ThemeInstaller(root: URL(fileURLWithPath: "/lib"), http: FakeHTTP())
    let l = ThemeListing(repo: GitHubRepo(owner: "o", name: "r"), name: "AC/DC: Live", author: "o")
    #expect(installer.folder(for: l).path == "/lib/o/AC-DC- Live")
}

// MARK: - themes.json

@Test func upsertKeepsExistingEntriesAndUsesBjarneoKeys() throws {
    let root = tempDir()
    try FileManager.default.copyItem(at: fixtureURL("themes.json"), to: root.appendingPathComponent("themes.json"))
    try ThemesFile.upsert(root: root, source: "someone", folder: "New One",
                          meta: ThemeMeta(display: "New One", light: true, colors: ["#112233"], repo: nil, works: nil))
    try ThemesFile.upsert(root: root, source: "bjarneo", folder: "Brand New",
                          meta: ThemeMeta(display: "Brand New", light: false, colors: nil, repo: nil, works: nil))
    let idx = MetaIndex.load(from: root.appendingPathComponent("themes.json"))
    #expect(idx.meta(source: "someone", folder: "New One")?.light == true)
    #expect(idx.meta(source: "bjarneo", folder: "Brand New")?.display == "Brand New")
    #expect(idx.meta(source: "bjarneo", folder: "Nord")?.colors?.count == 5)       // untouched
    #expect(idx.meta(source: "tcballard", folder: "Bluechip") != nil)              // untouched
}

@Test func upsertCreatesFileWhenMissing() throws {
    let root = tempDir()
    try ThemesFile.upsert(root: root, source: "s", folder: "T",
                          meta: ThemeMeta(display: "T", light: nil, colors: nil, repo: nil, works: nil))
    #expect(MetaIndex.load(from: root.appendingPathComponent("themes.json")).meta(source: "s", folder: "T") != nil)
}

@Test func parsesColorsTomlWithNamedColorsOnly() {
    let toml = """
    accent = "#973757"
    red = "#a5293f"
    green = "#246451"
    blue = "#334e9a"
    magenta = "#88417b"
    cyan = "#176677"
    mode = "light"
    """
    #expect(ThemeColors(toml: toml).colors == ["#973757", "#a5293f", "#246451", "#334e9a", "#88417b"])
}

@Test func recognizesThemeAlreadyInstalledUnderAnotherNameByRepo() throws {
    let root = tempDir()
    let existing = root.appendingPathComponent("HANCORE-linux/Last Horizon")
    try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
    writeImage(existing.appendingPathComponent("a.png"), gray: 0.3)
    try ThemesFile.upsert(root: root, source: "HANCORE-linux", folder: "Last Horizon",
                          meta: ThemeMeta(display: "Last Horizon", light: false, colors: nil,
                                          repo: URL(string: "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme"), works: nil))
    let installer = ThemeInstaller(root: root, http: FakeHTTP(), trasher: FakeTrasher())
    let fromLink = ThemeListing(repo: lhRepo)            // name would be "Lasthorizon"
    #expect(installer.isInstalled(fromLink))
    #expect(installer.folder(for: fromLink).lastPathComponent == "Last Horizon")
}

// MARK: - Catalog installs

@Test func gitBlobSHAMatchesGit() {
    #expect(gitBlobSHA(Data()) == "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    #expect(gitBlobSHA(Data("hello\n".utf8)) == "ce013625030ba8dba906f756967f9e9ca394464a")
}

@Test func rawURLPinsCommitAndEncodesPath() {
    let r = GitHubRepo(owner: "o", name: "r")
    #expect(ThemeInstaller.rawURL(r, ref: "abc123", path: "backgrounds/a b#1%.jpg")!.absoluteString
            == "https://raw.githubusercontent.com/o/r/abc123/backgrounds/a%20b%231%25.jpg")
    #expect(ThemeInstaller.rawURL(r, ref: "abc123", path: "backgrounds/日本.png")!.absoluteString.contains("%E6%97%A5%E6%9C%AC.png"))
}

@Test func localNamesAreSafe() {
    #expect(ThemeInstaller.localName(for: "backgrounds/a.jpg", taken: []) == "a.jpg")
    #expect(ThemeInstaller.localName(for: "backgrounds/.hidden.jpg", taken: []) == "hidden.jpg")
    #expect(ThemeInstaller.localName(for: "backgrounds/a:b.jpg", taken: []) == "a-b.jpg")
    #expect(ThemeInstaller.localName(for: "backgrounds/../../x.jpg", taken: []) == nil)
    #expect(ThemeInstaller.localName(for: "backgrounds/a.jpg", taken: ["a.jpg", "a-2.jpg"]) == "a-3.jpg")
}

func lhCatalogTheme() throws -> CatalogTheme {
    try #require(try Catalog.parse(Data(contentsOf: fixtureURL("catalog.json"))).theme(slug: "lasthorizon"))
}

/// Serves the fixture theme's wallpapers (distinct bytes each) and colors.toml at its commit.
func catalogFake(_ t: CatalogTheme) -> (FakeHTTP, [String: Data]) {
    let f = FakeHTTP()
    var served: [String: Data] = [:]
    for (i, p) in t.wallpaperPaths.enumerated() {
        let d = imageData(gray: 0.2 + CGFloat(i) * 0.15)
        served[p] = d
        f.routes[ThemeInstaller.rawURL(t.repo, ref: t.commit, path: p)!.absoluteString] = (200, [:], d)
    }
    f.routes[ThemeInstaller.rawURL(t.repo, ref: t.commit, path: "colors.toml")!.absoluteString] =
        (200, [:], try! Data(contentsOf: fixtureURL("colors-lasthorizon.toml")))
    return (f, served)
}

@Test func installsFromCatalogWithoutGitHubAPI() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let folder = try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    #expect(f.requests.allSatisfy { URL(string: $0.url)?.host == "raw.githubusercontent.com" })
    #expect(f.requests.allSatisfy { $0.url.contains(t.commit) })
    #expect(folder.path == root.appendingPathComponent("HANCORE-linux/Last Horizon").path)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 4)
}

@Test func recordsSlugCommitAndFiles() async throws {
    let t = try lhCatalogTheme()
    let (f, served) = catalogFake(t)
    let root = tempDir()
    try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    let m = try #require(MetaIndex.load(from: root.appendingPathComponent("themes.json"))
        .meta(source: "HANCORE-linux", folder: "Last Horizon"))
    #expect(m.slug == "lasthorizon" && m.commit == t.commit && m.discover == true)
    #expect(m.marketplace == t.page && m.about == t.description)
    #expect(m.colors?.count == 5)
    let files = try #require(m.files)
    #expect(files.count == 4)
    for file in files {
        #expect(file.sha == gitBlobSHA(try #require(served[file.path])))
        #expect(file.local == (file.path as NSString).lastPathComponent)
    }
}

@Test func recordsFilesNotKept() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let html = Data("<html>nope</html>".utf8)
    let bad = t.wallpaperPaths[0]
    f.routes[ThemeInstaller.rawURL(t.repo, ref: t.commit, path: bad)!.absoluteString] = (200, [:], html)
    let root = tempDir()
    let folder = try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    let files = try #require(MetaIndex.load(from: root.appendingPathComponent("themes.json"))
        .meta(source: "HANCORE-linux", folder: "Last Horizon")?.files)
    let rec = try #require(files.first { $0.path == bad })
    #expect(rec.local == nil && rec.sha == gitBlobSHA(html))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
}

@Test func failedDownloadAddsNothing() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    f.routes[ThemeInstaller.rawURL(t.repo, ref: t.commit, path: t.wallpaperPaths[2])!.absoluteString] = (500, [:], Data())
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: f, trasher: FakeTrasher())
    await #expect(throws: InstallError.http(500)) { try await installer.install(t) }
    #expect(!FileManager.default.fileExists(atPath: installer.folder(for: t).path))
}

// MARK: - Never replacing what the app didn't put there

/// Every file under `dir` with its bytes, hidden ones included.
private func contents(_ dir: URL) -> [String: Data] {
    var out: [String: Data] = [:]
    guard let e = FileManager.default.enumerator(atPath: dir.path) else { return out }
    for case let rel as String in e {
        out[rel] = (try? Data(contentsOf: dir.appendingPathComponent(rel))) ?? Data()
    }
    return out
}

@Test func addOntoAFolderWithAnUnrecordedFileThrowsAndChangesNothing() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
    writeImage(dir.appendingPathComponent("mine.jpg"), gray: 0.3, type: .jpeg)
    let before = contents(root)
    await #expect(throws: InstallError.alreadyInLibrary("HANCORE-linux/Last Horizon")) {
        try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    }
    #expect(contents(root) == before)
    #expect(f.requests.isEmpty)
    #expect(InstallError.alreadyInLibrary("HANCORE-linux/Last Horizon").message.contains("“HANCORE-linux/Last Horizon” is already in your library"))
}

@Test func addOntoAFolderRecordedForAnotherThemeThrows() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    // The same folder, now recorded for a different slug.
    try ThemesFile.update(root: root, source: "HANCORE-linux", folder: "Last Horizon") { $0.slug = "other" }
    let before = contents(root)
    await #expect(throws: InstallError.alreadyInLibrary("HANCORE-linux/Last Horizon")) {
        try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    }
    #expect(contents(root) == before)
}

@Test func addOntoAFolderWithAnExtraFileBesideItsRecordsThrows() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let dir = try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    writeImage(dir.appendingPathComponent("mine.png"), gray: 0.3)
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: false)
    let before = contents(root)
    await #expect(throws: InstallError.alreadyInLibrary("HANCORE-linux/Last Horizon")) {
        try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    }
    #expect(contents(root) == before)
}

@Test func linkAddOntoAFolderWithFilesThrows() async throws {
    let root = tempDir()
    let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("notes".utf8).write(to: dir.appendingPathComponent("notes.txt"))
    let installer = ThemeInstaller(root: root, http: lhFake(), trasher: FakeTrasher())
    let remote = try await installer.inspect(ThemeListing(repo: lhRepo, name: "Last Horizon", author: "HANCORE-linux"))
    let before = contents(root)
    await #expect(throws: InstallError.alreadyInLibrary("HANCORE-linux/Last Horizon")) { try await installer.install(remote) }
    #expect(contents(root) == before)
}

@Test func addReplacesAFolderHoldingOnlyItsOwnRecordedFiles() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let installer = ThemeInstaller(root: root, http: f, trasher: FakeTrasher())
    try await installer.install(t)
    let dir = try await installer.install(t)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 4)
}

@Test func addUsesAnEmptyExistingFolder() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data().write(to: dir.appendingPathComponent(".DS_Store"))
    try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { !$0.hasPrefix(".") }.count == 4)
}

@Test func unreadableThemesJSONStopsAnAddBeforeAnyDownload() async throws {
    for bad in [#"{"bjarneo": {"Nord": {"display": "Nord"}}"#, #"{"a": 1 "b": 2}"#, "[1, 2]", "\"text\""] {
        let t = try lhCatalogTheme()
        let (f, _) = catalogFake(t)
        let root = tempDir()
        let json = root.appendingPathComponent("themes.json")
        try Data(bad.utf8).write(to: json)
        await #expect(throws: InstallError.themesFileUnreadable, "\(bad)") { try await ThemeInstaller(root: root, http: f, trasher: FakeTrasher()).install(t) }
        #expect(try Data(contentsOf: json) == Data(bad.utf8))
        #expect(f.requests.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["themes.json"])
    }
    #expect(InstallError.themesFileUnreadable.message.contains("left untouched"))
}

@Test func upsertRefusesAnUnreadableFileAndWritesNothing() throws {
    let root = tempDir()
    let json = root.appendingPathComponent("themes.json")
    try Data("{ nope".utf8).write(to: json)
    #expect(throws: InstallError.themesFileUnreadable) {
        try ThemesFile.upsert(root: root, source: "s", folder: "T",
                              meta: ThemeMeta(display: "T", light: nil, colors: nil, repo: nil, works: nil))
    }
    #expect(try Data(contentsOf: json) == Data("{ nope".utf8))
}

@Test func reAddSendsAnOldFolderWithContentsToTheTrash() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("mine".utf8).write(to: dir.appendingPathComponent(".notes.md"))
    let trasher = FakeTrasher()
    try await ThemeInstaller(root: root, http: f, trasher: trasher).install(t)
    #expect(trasher.trashed.map(\.lastPathComponent) == ["Last Horizon"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { !$0.hasPrefix(".") }.count == 4)
}

@Test func reAddRemovesAFolderHoldingOnlyDSStore() async throws {
    let t = try lhCatalogTheme()
    let (f, _) = catalogFake(t)
    let root = tempDir()
    let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data().write(to: dir.appendingPathComponent(".DS_Store"))
    let trasher = FakeTrasher()
    try await ThemeInstaller(root: root, http: f, trasher: trasher).install(t)
    #expect(trasher.trashed.isEmpty)
}
