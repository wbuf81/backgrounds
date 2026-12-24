import Foundation
import Synchronization
import Testing
@testable import BackgroundsCore

private let oldCommit = String(repeating: "a", count: 40)
private let newCommit = String(repeating: "b", count: 40)
private let lhPaths = ["backgrounds/BG1.jpeg", "backgrounds/BG2.png", "backgrounds/BG3.jpg", "backgrounds/BG4.webp"]

/// A library theme built directly; `key` is "<source>/<folder>".
private func lib(_ key: String, repo: GitHubRepo? = nil, slug: String? = nil, discover: Bool = false,
                 commit: String? = nil, files: [InstalledFile]? = nil) -> Theme {
    let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
    return Theme(key: key, source: parts[0], folder: parts[1], name: parts[1], wallpapers: [], colors: [],
                 isLight: false, repo: repo?.url, fromDiscover: discover, slug: slug, commit: commit, files: files)
}

private func lhEntry(commit: String = newCommit, paths: [String] = lhPaths) -> CatalogTheme {
    ct("lasthorizon", name: "Last Horizon", author: "HANCORE-linux", repo: lhRepo, commit: commit, paths: paths)
}

private func rec(_ path: String, sha: String? = "s", local: String? = "", adopted: Bool? = nil) -> InstalledFile {
    InstalledFile(path: path, sha: sha, local: local == "" ? (path as NSString).lastPathComponent : local,
                  adopted: adopted)
}

/// A Discover theme recorded at `oldCommit` with the given records.
private func recorded(_ files: [InstalledFile]) -> Theme {
    lib("HANCORE-linux/Last Horizon", repo: lhRepo, slug: "lasthorizon", discover: true, commit: oldCommit, files: files)
}

struct ThemeUpdatesTests {
    // MARK: Linking

    @Test func handAddedThemesAreNeverUpdatable() {
        let hand = lib("HANCORE-linux/Last Horizon", repo: GitHubRepo(owner: "hancore-LINUX", name: "Omarchy-LastHorizon-Theme"))
        #expect(!ThemeUpdates.isUpdatable(hand))
        let links = LibraryLinks(themes: [hand], catalog: Catalog(generatedAt: nil, themes: [lhEntry()]))
        #expect(links.keyBySlug == ["lasthorizon": "HANCORE-linux/Last Horizon"])
        #expect(links.updatable.isEmpty)
    }

    @Test func bjarneoNeedsARecordedSlug() {
        // The Discover mark alone can't be trusted under bjarneo: its entries are shared by folder-name lookalikes.
        let marked = lib("bjarneo/Last Horizon", repo: lhRepo, discover: true)
        #expect(!ThemeUpdates.isUpdatable(marked))
        let links = LibraryLinks(themes: [marked], catalog: Catalog(generatedAt: nil, themes: [lhEntry()]))
        #expect(links.keyBySlug == ["lasthorizon": "bjarneo/Last Horizon"])
        #expect(links.updatable.isEmpty)
        // A slug reaches a bjarneo theme only from the entry bound to its folder: native Discover installed it.
        let installed = lib("bjarneo/Last Horizon", repo: lhRepo, slug: "lasthorizon", discover: true)
        #expect(ThemeUpdates.isUpdatable(installed))
    }

    @Test func updatableNeedsSlugOrDiscoverMark() {
        #expect(ThemeUpdates.isUpdatable(lib("o/A", slug: "a")))
        #expect(ThemeUpdates.isUpdatable(lib("o/A", discover: true)))
        #expect(!ThemeUpdates.isUpdatable(lib("o/A", repo: lhRepo)))
    }

    // MARK: bjarneo folder binding

    @Test func bjarneoRecordsBindToTheFolderInstalled() async throws {
        let t = tokyoNight(commit: oldCommit)
        let (fake, _) = catalogFake(t)
        let root = tempDir()
        let dir = try await ThemeInstaller(root: root, http: fake, trasher: FakeTrasher()).install(t)
        #expect(dir.lastPathComponent == "Tokyo Night")
        // A hand-made folder whose name normalizes to the same themes.json key, holding a same-named picture.
        let hand = root.appendingPathComponent("bjarneo/tokyo-night")
        writeImage(hand.appendingPathComponent("1.png"), gray: 0.8)
        writeImage(hand.appendingPathComponent("mine.png"), gray: 0.6)
        let handBefore = try snapshot(hand)

        let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("themes.json")),
                                         analyzer: ImageAnalyzer(cacheDir: tempDir()))
        let installed = try #require(themes.first { $0.key == "bjarneo/Tokyo Night" })
        let lookalike = try #require(themes.first { $0.key == "bjarneo/tokyo-night" })
        #expect(installed.slug == "tokyo-night" && installed.files?.count == 2 && installed.commit == oldCommit)
        #expect(lookalike.slug == nil && lookalike.files == nil && lookalike.commit == nil)
        #expect(ThemeUpdates.isUpdatable(installed))
        #expect(!ThemeUpdates.isUpdatable(lookalike))

        let entry = bumped(t, paths: ["backgrounds/0.png"])
        let catalog = Catalog(generatedAt: nil, themes: [entry])
        let links = LibraryLinks(themes: themes, catalog: catalog)
        #expect(links.updatable == ["bjarneo/Tokyo Night": "tokyo-night"])
        let work = UpdateWork(themes: themes, links: links, catalog: catalog,
                              hashes: ["bjarneo/Tokyo Night": ["backgrounds/0.png": "changed"]])
        let plan = try #require(work.targets["tokyo-night"])
        #expect(plan.key == "bjarneo/Tokyo Night")
        let bytes = imageData(gray: 0.95)
        serve(fake, entry, "backgrounds/0.png", bytes)
        _ = try await ThemeUpdater(root: root, http: fake, trasher: FakeTrasher()).apply(plan.diff, theme: installed, entry: entry)
        #expect(try Data(contentsOf: dir.appendingPathComponent("0.png")) == bytes)
        #expect(try snapshot(hand) == handBefore)
    }

    @Test func bjarneoAddRefusesAnEntryItDidNotRecord() async throws {
        let root = tempDir()
        writeImage(root.appendingPathComponent("bjarneo/tokyo-night/a.png"))
        let json = root.appendingPathComponent("themes.json")
        try Data(##"{"bjarneo": {"tokyonight": {"display": "Tokyo Night!", "colors": ["#112233"]}}}"##.utf8).write(to: json)
        let before = try snapshot(root)
        let t = tokyoNight(commit: oldCommit)
        let (fake, _) = catalogFake(t)
        await #expect(throws: InstallError.alreadyInLibrary("bjarneo/Tokyo Night")) {
            try await ThemeInstaller(root: root, http: fake, trasher: FakeTrasher()).install(t)
        }
        #expect(try snapshot(root) == before)
        #expect(fake.requests.isEmpty)
    }

    @Test func bjarneoEntryWithoutAFolderCarriesNoRecords() throws {
        let root = tempDir()
        writeImage(root.appendingPathComponent("bjarneo/Tokyo Night/1.png"))
        writeImage(root.appendingPathComponent("someone/Thing/1.png"))
        let entry = #"{"slug": "tokyo-night", "commit": "\#(oldCommit)", "discover": true, "files": [{"path": "backgrounds/1.png", "sha": "s", "local": "1.png"}]}"#
        try Data(#"{"bjarneo": {"tokyonight": \#(entry)}, "someone": {"Thing": \#(entry)}}"#.utf8)
            .write(to: root.appendingPathComponent("themes.json"))
        let themes = LibraryScanner.scan(root: root, meta: MetaIndex.load(from: root.appendingPathComponent("themes.json")),
                                         analyzer: ImageAnalyzer(cacheDir: tempDir()))
        let b = try #require(themes.first { $0.source == "bjarneo" })
        #expect(b.slug == nil && b.commit == nil && b.files == nil)
        #expect(b.fromDiscover && !ThemeUpdates.isUpdatable(b))
        // Other sources are keyed by the exact folder name, so their records still apply.
        let other = try #require(themes.first { $0.source == "someone" })
        #expect(other.slug == "tokyo-night" && other.files?.count == 1 && ThemeUpdates.isUpdatable(other))
    }

    @Test func bjarneoRecordWritesNeedTheBoundFolder() async throws {
        let t = tokyoNight(commit: oldCommit)
        let (fake, _) = catalogFake(t)
        let root = tempDir()
        try await ThemeInstaller(root: root, http: fake, trasher: FakeTrasher()).install(t)
        let json = root.appendingPathComponent("themes.json")
        let before = try Data(contentsOf: json)
        #expect(throws: UpdateError.themeMissing) {
            try ThemesFile.update(root: root, source: "bjarneo", folder: "tokyo-night") { $0.commit = newCommit }
        }
        #expect(try Data(contentsOf: json) == before)
        try ThemesFile.update(root: root, source: "bjarneo", folder: "Tokyo Night") { $0.commit = newCommit }
        #expect(MetaIndex.load(from: json).meta(source: "bjarneo", folder: "Tokyo Night")?.commit == newCommit)
    }

    @Test func duplicateRepoPrefersDiscoverCopy() {
        let hand = lib("x/Last Horizon", repo: lhRepo)
        let handLow = lib("Aardvark/Last Horizon", repo: lhRepo)   // sorts first, but is hand-added
        let discover = lib("HANCORE-linux/Last Horizon", repo: lhRepo, discover: true)
        let links = LibraryLinks(themes: [hand, handLow, discover], catalog: Catalog(generatedAt: nil, themes: [lhEntry()]))
        #expect(links.keyBySlug["lasthorizon"] == "HANCORE-linux/Last Horizon")
        #expect(links.updatable == ["HANCORE-linux/Last Horizon": "lasthorizon"])
    }

    @Test func duplicateHandCopiesPickLowestKey() {
        let links = LibraryLinks(themes: [lib("x/LH", repo: lhRepo), lib("b/LH", repo: lhRepo)],
                                 catalog: Catalog(generatedAt: nil, themes: [lhEntry()]))
        #expect(links.keyBySlug == ["lasthorizon": "b/LH"])
    }

    @Test func linksBySlugBeforeRepo() {
        let other = ct("other", repo: GitHubRepo(owner: "o", name: "other"))
        // Recorded slug says "other" even though the repo matches Last Horizon.
        let t = lib("o/Thing", repo: lhRepo, slug: "other")
        let links = LibraryLinks(themes: [t], catalog: Catalog(generatedAt: nil, themes: [lhEntry(), other]))
        #expect(links.keyBySlug == ["other": "o/Thing"])
        #expect(links.updatable == ["o/Thing": "other"])
    }

    @Test func unknownSlugFallsBackToRepo() {
        let t = lib("o/Thing", repo: lhRepo, slug: "gone")
        let links = LibraryLinks(themes: [t], catalog: Catalog(generatedAt: nil, themes: [lhEntry()]))
        #expect(links.keyBySlug == ["lasthorizon": "o/Thing"])
        #expect(links.updatable == ["o/Thing": "lasthorizon"])
    }

    // MARK: Status

    @Test func sameCommitIsCurrent() {
        let t = recorded(lhPaths.map { rec($0) })
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(commit: oldCommit, paths: ["backgrounds/new.png"]),
                                    hashes: nil) == .current)
    }

    @Test func detectsAddedRemovedChanged() {
        let t = recorded([rec("backgrounds/BG1.jpeg", sha: "1"), rec("backgrounds/BG2.png", sha: "2"),
                          rec("backgrounds/BG3.jpg", sha: "3"), rec("backgrounds/old.png", sha: "o")])
        let entry = lhEntry(paths: ["backgrounds/BG1.jpeg", "backgrounds/BG2.png", "backgrounds/BG3.jpg",
                                    "backgrounds/a.png", "backgrounds/Z.png"])
        let hashes = ["backgrounds/BG1.jpeg": "1", "backgrounds/BG2.png": "2x", "backgrounds/BG3.jpg": "3x",
                      "backgrounds/a.png": "a", "backgrounds/Z.png": "z"]
        #expect(ThemeUpdates.status(theme: t, entry: entry, hashes: hashes)
                == .available(UpdateDiff(added: ["backgrounds/Z.png", "backgrounds/a.png"],
                                         changed: ["backgrounds/BG2.png", "backgrounds/BG3.jpg"],
                                         removed: ["backgrounds/old.png"])))
    }

    @Test func sameWallpapersNewCommitIsCommitOnly() {
        let t = recorded(lhPaths.map { rec($0, sha: $0) })
        let hashes = Dictionary(uniqueKeysWithValues: lhPaths.map { ($0, $0) })
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(), hashes: hashes) == .commitOnly)
    }

    @Test func nilRecordedCommitWithFilesIsADifferentCommit() {
        var t = recorded(lhPaths.map { rec($0, sha: $0) })
        t.commit = nil
        let hashes = Dictionary(uniqueKeysWithValues: lhPaths.map { ($0, $0) })
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(), hashes: hashes) == .commitOnly)
    }

    @Test func withoutHashesOnlyPathsCount() {
        let t = recorded(lhPaths.map { rec($0, sha: "old") })
        // Every blob changed, but without hashes nobody can tell.
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(), hashes: nil) == .commitOnly)
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(paths: lhPaths + ["backgrounds/BG5.png"]), hashes: nil)
                == .available(UpdateDiff(added: ["backgrounds/BG5.png"])))
    }

    @Test func userDeletedFileDoesNotReturn() {
        // Records say BG1.jpeg is kept; it is not on disk (the theme has no wallpapers), and upstream is unchanged.
        let t = recorded(lhPaths.map { rec($0, sha: $0) })
        #expect(t.wallpapers.isEmpty)
        let hashes = Dictionary(uniqueKeysWithValues: lhPaths.map { ($0, $0) })
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(), hashes: hashes) == .commitOnly)
    }

    @Test func notKeptFileDoesNotRecur() {
        let t = recorded([rec("backgrounds/BG1.jpeg", sha: "1", local: nil), rec("backgrounds/BG2.png", sha: "2")])
        let entry = lhEntry(paths: ["backgrounds/BG1.jpeg", "backgrounds/BG2.png"])
        #expect(ThemeUpdates.status(theme: t, entry: entry,
                                    hashes: ["backgrounds/BG1.jpeg": "1", "backgrounds/BG2.png": "2"]) == .commitOnly)
    }

    @Test func neverDownloadedRecordIsNotChangedAndNotKeptRemovalIsSilent() {
        let t = recorded([rec("backgrounds/BG1.jpeg", sha: nil, local: nil), rec("backgrounds/BG2.png", sha: "2"),
                          rec("backgrounds/gone.png", sha: "g", local: nil)])
        let entry = lhEntry(paths: ["backgrounds/BG1.jpeg", "backgrounds/BG2.png"])
        #expect(ThemeUpdates.status(theme: t, entry: entry,
                                    hashes: ["backgrounds/BG1.jpeg": "1", "backgrounds/BG2.png": "2"]) == .commitOnly)
    }

    @Test func noRecordsNeedsAdoption() {
        let t = lib("HANCORE-linux/Last Horizon", repo: lhRepo, discover: true)
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(), hashes: nil) == .needsAdoption)
    }

    @Test func diffIsEmptyOnlyWithNothingInIt() {
        #expect(UpdateDiff().isEmpty)
        #expect(!UpdateDiff(removed: ["x"]).isEmpty)
    }

    // MARK: Adoption

    @Test func adoptionRecordsHashLocalFilesAndMarkMissing() throws {
        let root = tempDir()
        let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
        writeImage(dir.appendingPathComponent("BG1.jpeg"), type: .jpeg)
        writeImage(dir.appendingPathComponent("bg2.PNG"), gray: 1)
        writeImage(dir.appendingPathComponent("mine.jpg"), type: .jpeg)
        let t = lib("HANCORE-linux/Last Horizon", repo: lhRepo, discover: true)
        let records = ThemeUpdates.adoptionRecords(theme: t, entry: lhEntry(), root: root)
        let sha1 = gitBlobSHA(try Data(contentsOf: dir.appendingPathComponent("BG1.jpeg")))
        let sha2 = gitBlobSHA(try Data(contentsOf: dir.appendingPathComponent("bg2.PNG")))
        #expect(records == [
            InstalledFile(path: "backgrounds/BG1.jpeg", sha: sha1, local: "BG1.jpeg", adopted: true),
            InstalledFile(path: "backgrounds/BG2.png", sha: sha2, local: "bg2.PNG", adopted: true),
            InstalledFile(path: "backgrounds/BG3.jpg", sha: nil, local: nil),
            InstalledFile(path: "backgrounds/BG4.webp", sha: nil, local: nil),
        ])
    }

    @Test func adoptedThemeIsCommitOnlyAgainstSameUpstream() throws {
        let root = tempDir()
        let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
        writeImage(dir.appendingPathComponent("BG1.jpeg"), type: .jpeg)
        var t = lib("HANCORE-linux/Last Horizon", repo: lhRepo, discover: true)
        t.files = ThemeUpdates.adoptionRecords(theme: t, entry: lhEntry(commit: oldCommit), root: root)
        t.commit = oldCommit
        let sha1 = gitBlobSHA(try Data(contentsOf: dir.appendingPathComponent("BG1.jpeg")))
        var hashes = Dictionary(uniqueKeysWithValues: lhPaths.map { ($0, "x") })
        hashes["backgrounds/BG1.jpeg"] = sha1
        #expect(ThemeUpdates.status(theme: t, entry: lhEntry(), hashes: hashes) == .commitOnly)
    }

    // MARK: Tree hashes

    @Test func treeHashesParsesAndCaches() async throws {
        let url = "https://api.github.com/repos/HANCORE-linux/omarchy-lasthorizon-theme/git/trees/\(newCommit)?recursive=1"
        let tree: [[String: String]] = [
            ["path": "README.md", "type": "blob", "sha": "r"],
            ["path": "backgrounds", "type": "tree", "sha": "t"],
            ["path": "backgrounds/BG1.jpeg", "type": "blob", "sha": "1"],
            ["path": "backgrounds/BG 2.png", "type": "blob", "sha": "2"],
            ["path": "preview.png", "type": "blob", "sha": "p"],
        ]
        let fake = FakeHTTP()
        fake.routes[url] = (200, [:], try JSONSerialization.data(withJSONObject: ["sha": newCommit, "tree": tree, "truncated": false]))
        let cache = tempDir()
        let th = TreeHashes(cacheDir: cache, http: fake)
        let want = ["backgrounds/BG1.jpeg": "1", "backgrounds/BG 2.png": "2"]
        #expect(try await th.hashes(repo: lhRepo, commit: newCommit) == want)
        #expect(try await th.hashes(repo: lhRepo, commit: newCommit) == want)
        #expect(fake.requested == [url])
        // A fresh instance reads the disk cache.
        let again = TreeHashes(cacheDir: cache, http: fake)
        #expect(try await again.hashes(repo: lhRepo, commit: newCommit) == want)
        #expect(fake.requested == [url])
    }

    @Test func truncatedTreeIsAnError() async throws {
        let url = "https://api.github.com/repos/HANCORE-linux/omarchy-lasthorizon-theme/git/trees/\(newCommit)?recursive=1"
        let fake = FakeHTTP()
        fake.routes[url] = (200, [:], try JSONSerialization.data(withJSONObject: [
            "tree": [["path": "backgrounds/BG1.jpeg", "type": "blob", "sha": "1"]], "truncated": true]))
        let th = TreeHashes(cacheDir: tempDir(), http: fake)
        await #expect(throws: (any Error).self) { _ = try await th.hashes(repo: lhRepo, commit: newCommit) }
    }

    @Test func corruptCacheIsRefetched() async throws {
        let url = "https://api.github.com/repos/HANCORE-linux/omarchy-lasthorizon-theme/git/trees/\(newCommit)?recursive=1"
        let fake = FakeHTTP()
        fake.routes[url] = (200, [:], try JSONSerialization.data(withJSONObject: [
            "tree": [["path": "backgrounds/BG1.jpeg", "type": "blob", "sha": "1"]], "truncated": false]))
        let cache = tempDir()
        let first = TreeHashes(cacheDir: cache, http: fake)
        _ = try await first.hashes(repo: lhRepo, commit: newCommit)
        for f in try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil) {
            try Data("{not json".utf8).write(to: f)
        }
        let second = TreeHashes(cacheDir: cache, http: fake)
        #expect(try await second.hashes(repo: lhRepo, commit: newCommit) == ["backgrounds/BG1.jpeg": "1"])
        #expect(fake.requested == [url, url])
    }

    @Test func treeFetchErrorsPropagate() async throws {
        let th = TreeHashes(cacheDir: tempDir(), http: FakeHTTP())
        await #expect(throws: InstallError.notFound) { _ = try await th.hashes(repo: lhRepo, commit: newCommit) }
    }

    // MARK: Safety rulings

    @Test func notUpdatableThemeIsAlwaysCurrent() {
        let hand = lib("HANCORE-linux/Last Horizon", repo: lhRepo, commit: oldCommit,
                       files: [rec("backgrounds/old.png", sha: "o")])
        #expect(ThemeUpdates.status(theme: hand, entry: lhEntry(), hashes: nil) == .current)
        let b = lib("bjarneo/Last Horizon", repo: lhRepo, discover: true)
        #expect(ThemeUpdates.status(theme: b, entry: lhEntry(), hashes: nil) == .current)
    }

    @Test func commitsMustBeFortyLowercaseHex() {
        #expect(ThemeUpdates.isValidCommit(newCommit))
        #expect(ThemeUpdates.isValidCommit("6b82372a901cb69d0c1ac7e3326c53abd9b374cd"))
        #expect(!ThemeUpdates.isValidCommit(newCommit.uppercased()))
        #expect(!ThemeUpdates.isValidCommit(String(newCommit.dropLast())))
        #expect(!ThemeUpdates.isValidCommit(newCommit + "0"))
        #expect(!ThemeUpdates.isValidCommit("HEAD"))
        #expect(!ThemeUpdates.isValidCommit("../../" + String(newCommit.dropFirst(6))))
        #expect(!ThemeUpdates.isValidCommit(String(repeating: "g", count: 40)))
    }

    @Test func treeHashesRefuseABadCommitWithoutARequest() async throws {
        let fake = FakeHTTP()
        let th = TreeHashes(cacheDir: tempDir(), http: fake)
        await #expect(throws: UpdateError.invalidCommit) { _ = try await th.hashes(repo: lhRepo, commit: "HEAD") }
        await #expect(throws: UpdateError.invalidCommit) {
            _ = try await th.hashes(repo: lhRepo, commit: "x?recursive=1#" + String(newCommit.dropFirst(14)))
        }
        #expect(fake.requests.isEmpty)
    }

    @Test func notUpdatableThemesAreRefused() async throws {
        let s = try await installLH()
        var hand = try scanned(s.root)
        hand.slug = nil
        hand.fromDiscover = false
        let before = try snapshot(s.root)
        let updater = ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.dropLast() + ["backgrounds/BG5.png"])
        await #expect(throws: UpdateError.notUpdatable) { try await updater.adopt(theme: hand, entry: entry) }
        await #expect(throws: UpdateError.notUpdatable) { try await updater.recordCommit(theme: hand, entry: entry) }
        await #expect(throws: UpdateError.notUpdatable) {
            _ = try await updater.apply(UpdateDiff(added: ["backgrounds/BG5.png"], removed: ["backgrounds/BG4.png"]),
                                        theme: hand, entry: entry)
        }
        #expect(try snapshot(s.root) == before)
        #expect(s.fake.requests.count == s.requestsAfterInstall)
    }

    @Test func badCatalogCommitIsRefused() async throws {
        let s = try await installLH()
        let t = try scanned(s.root)
        let before = try snapshot(s.root)
        let updater = ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
        for commit in ["HEAD", newCommit.uppercased(), "main/../../evil"] {
            let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"], commit: commit)
            await #expect(throws: UpdateError.invalidCommit) {
                _ = try await updater.apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: t, entry: entry)
            }
            await #expect(throws: UpdateError.invalidCommit) { try await updater.recordCommit(theme: t, entry: entry) }
            await #expect(throws: UpdateError.invalidCommit) { try await updater.adopt(theme: t, entry: entry) }
        }
        #expect(try snapshot(s.root) == before)
        #expect(s.fake.requests.count == s.requestsAfterInstall)
    }

    // MARK: Reconcile decisions

    @Test func workTouchesOnlyUpdatableThemes() {
        // A hand-added copy of the same repo, at an old commit, with no records: never adopted, never offered.
        let hand = lib("x/Last Horizon", repo: lhRepo, commit: oldCommit)
        let bjarneo = lib("bjarneo/Last Horizon", repo: lhRepo, discover: true)
        let catalog = Catalog(generatedAt: nil, themes: [lhEntry()])
        let themes = [hand, bjarneo]
        let links = LibraryLinks(themes: themes, catalog: catalog)
        #expect(UpdateWork.stale(themes: themes, links: links, catalog: catalog).isEmpty)
        #expect(UpdateWork(themes: themes, links: links, catalog: catalog, hashes: [:]) == UpdateWork())
    }

    @Test func workSortsThemesByStatus() {
        let other = ct("other", repo: GitHubRepo(owner: "o", name: "other"), commit: newCommit, paths: ["backgrounds/a.png"])
        let third = ct("third", repo: GitHubRepo(owner: "o", name: "third"), commit: newCommit, paths: ["backgrounds/b.png"])
        let fourth = ct("fourth", repo: GitHubRepo(owner: "o", name: "fourth"), commit: newCommit, paths: ["backgrounds/c.png"])
        let catalog = Catalog(generatedAt: nil, themes: [lhEntry(), other, third, fourth])
        // Needs adoption: Discover theme, no records.
        let adopt = lib("o/Other", slug: "other", discover: true)
        // Commit only: new commit, same wallpapers and hashes.
        let quiet = lib("o/Third", slug: "third", commit: oldCommit, files: [rec("backgrounds/b.png", sha: "h")])
        // Current: already at the catalog commit.
        let current = lib("o/Fourth", slug: "fourth", commit: newCommit, files: [rec("backgrounds/c.png")])
        // Available: one wallpaper added upstream.
        let available = recorded(Array(lhPaths.dropLast()).map { rec($0) })
        let themes = [adopt, quiet, current, available]
        let links = LibraryLinks(themes: themes, catalog: catalog)
        #expect(Set(UpdateWork.stale(themes: themes, links: links, catalog: catalog).map(\.theme.key))
                == ["o/Other", "o/Third", "HANCORE-linux/Last Horizon"])
        let work = UpdateWork(themes: themes, links: links, catalog: catalog,
                              hashes: ["o/Third": ["backgrounds/b.png": "h"], "HANCORE-linux/Last Horizon": [:]])
        #expect(work.adopt == ["o/Other"])
        #expect(work.recordCommit == ["o/Third"])
        #expect(work.available == ["lasthorizon": UpdateDiff(added: ["backgrounds/BG4.webp"])])
        #expect(work.targets == ["lasthorizon": PlannedUpdate(key: "HANCORE-linux/Last Horizon", entry: lhEntry(),
                                                               diff: UpdateDiff(added: ["backgrounds/BG4.webp"]),
                                                               hashesKnown: true)])
    }

    @Test func adoptionNeedsNoHashes() {
        let t = lib("o/Other", slug: "other", discover: true)
        #expect(!UpdateWork.needsHashes(t))
        #expect(UpdateWork.needsHashes(recorded([rec("backgrounds/BG1.jpeg")])))
    }

    @Test func missingHashesNeverRecordTheCommitQuietly() {
        // Without the tree, a changed file can't be seen, so the new commit isn't recorded (it would hide the change).
        let t = recorded(lhPaths.map { rec($0) })
        let catalog = Catalog(generatedAt: nil, themes: [lhEntry()])
        let links = LibraryLinks(themes: [t], catalog: catalog)
        #expect(UpdateWork(themes: [t], links: links, catalog: catalog, hashes: [:]) == UpdateWork())
        // Added and removed paths still count without it.
        let fewer = recorded(Array(lhPaths.dropLast()).map { rec($0) })
        let work = UpdateWork(themes: [fewer], links: LibraryLinks(themes: [fewer], catalog: catalog), catalog: catalog, hashes: [:])
        #expect(work.available == ["lasthorizon": UpdateDiff(added: ["backgrounds/BG4.webp"])])
        // The offer remembers that changed files couldn't be seen.
        #expect(work.targets["lasthorizon"]?.hashesKnown == false)
    }

    @Test func anUpdateAppliedWithoutHashesKeepsTheRecordedCommit() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: try scanned(s.root), entry: entry, hashesKnown: false)
        let m = try meta(s.root)
        #expect(m.files?.contains { $0.path == "backgrounds/BG5.png" && $0.local == "BG5.png" } == true)
        #expect(m.commit == s.old.commit)
        // So the next pass looks again: with the tree, an in-place change to BG2 is still found.
        let t = try scanned(s.root)
        let catalog = Catalog(generatedAt: nil, themes: [entry])
        let links = LibraryLinks(themes: [t], catalog: catalog)
        var hashes = Dictionary(uniqueKeysWithValues: (m.files ?? []).compactMap { f in f.sha.map { (f.path, $0) } })
        hashes["backgrounds/BG2.png"] = "changed"
        let work = UpdateWork(themes: [t], links: links, catalog: catalog, hashes: [t.key: hashes])
        #expect(work.available == ["lasthorizon": UpdateDiff(changed: ["backgrounds/BG2.png"])])
    }

    @Test func updateTargetPrefersTheLinkedCopy() {
        let a = lib("a/LH", repo: lhRepo, slug: "lasthorizon", discover: true, commit: oldCommit, files: [])
        let b = lib("b/LH", repo: lhRepo, slug: "lasthorizon", discover: true, commit: oldCommit, files: [])
        let catalog = Catalog(generatedAt: nil, themes: [lhEntry()])
        let links = LibraryLinks(themes: [b, a], catalog: catalog)
        let work = UpdateWork(themes: [b, a], links: links, catalog: catalog, hashes: [:])
        #expect(work.targets["lasthorizon"]?.key == links.keyBySlug["lasthorizon"]!)
        #expect(work.available["lasthorizon"]?.added == lhPaths.sorted())
    }

    // MARK: Applying

    @Test func addsNewFile() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"])
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG5.png", bytes)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 1, changed: 0, removed: 0))
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG5.png")) == bytes)
        let m = try meta(s.root)
        #expect(m.commit == newCommit && m.slug == "lasthorizon")
        #expect(m.files?.first { $0.path == "backgrounds/BG5.png" }
                == InstalledFile(path: "backgrounds/BG5.png", sha: gitBlobSHA(bytes), local: "BG5.png"))
        #expect(m.files?.count == 5)
    }

    @Test func reportsDownloadProgress() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png", "backgrounds/BG6.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        serve(s.fake, entry, "backgrounds/BG6.png", imageData(gray: 0.9))
        let seen = Mutex<[[Int]]>([])
        _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(added: ["backgrounds/BG5.png", "backgrounds/BG6.png"]), theme: try scanned(s.root),
                   entry: entry) { done, total in seen.withLock { $0.append([done, total]) } }
        #expect(seen.withLock { $0 } == [[1, 2], [2, 2]])
    }

    @Test func replacesChangedFileInPlace() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG2.png", bytes)
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 1, removed: 0))
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG2.png")) == bytes)
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2.png", "BG3.jpg", "BG4.png"])
        // The old file was exactly what the app downloaded, so it goes with staging, not to the Trash.
        #expect(trasher.trashed.isEmpty)
        let r = try #require(try meta(s.root).files?.first { $0.path == "backgrounds/BG2.png" })
        #expect(r == InstalledFile(path: "backgrounds/BG2.png", sha: gitBlobSHA(bytes), local: "BG2.png"))
    }

    @Test func directoryAtTheRecordedNameSurvives() async throws {
        let s = try await installLH()
        // The user deleted the picture and later made a folder with its name.
        let folder = s.dir.appendingPathComponent("BG2.png")
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: folder.appendingPathComponent("inside.txt"))
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG2.png", bytes)
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 1, changed: 0, removed: 0))
        #expect(try Data(contentsOf: folder.appendingPathComponent("inside.txt")) == Data("keep".utf8))
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG2-2.png")) == bytes)
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG2.png" }?.local == "BG2-2.png")
        #expect(trasher.trashed.isEmpty)
    }

    @Test func editedFileGoesToTheTrashWhenReplaced() async throws {
        let s = try await installLH()
        // The user recoloured BG2.png and saved it under the same name.
        let edited = s.dir.appendingPathComponent("BG2.png")
        writeImage(edited, gray: 0.05)
        let editedBytes = try Data(contentsOf: edited)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG2.png", bytes)
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 1, removed: 0))
        #expect(try Data(contentsOf: edited) == bytes)
        #expect(trasher.trashed.map(\.lastPathComponent) == ["BG2.png"])
        #expect(try trasher.binContents() == [editedBytes])
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG2.png" }?.sha == gitBlobSHA(bytes))
        #expect(try FileManager.default.contentsOfDirectory(atPath: s.root.path).sorted() == ["HANCORE-linux", "themes.json"])
    }

    @Test func replacedFileWithNoRecordedHashGoesToTheTrash() async throws {
        let s = try await installLH()
        try ThemesFile.update(root: s.root, source: "HANCORE-linux", folder: "Last Horizon") { m in
            m.files = m.files?.map { f in var f = f; if f.path == "backgrounds/BG2.png" { f.sha = nil }; return f }
        }
        let oldBytes = try Data(contentsOf: s.dir.appendingPathComponent("BG2.png"))
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        serve(s.fake, entry, "backgrounds/BG2.png", imageData(gray: 0.95))
        let trasher = FakeTrasher()
        _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        #expect(try trasher.binContents() == [oldBytes])
    }

    @Test func editedFileThatCannotBeTrashedIsKept() async throws {
        let s = try await installLH()
        let edited = s.dir.appendingPathComponent("BG2.png")
        writeImage(edited, gray: 0.05)
        let editedBytes = try Data(contentsOf: edited)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        serve(s.fake, entry, "backgrounds/BG2.png", imageData(gray: 0.95))
        let trasher = FakeTrasher()
        trasher.failing = ["BG2.png"]
        _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        // The staging folder stays, holding the only copy of the edit.
        let staging = try #require(try FileManager.default.contentsOfDirectory(atPath: s.root.path).first { $0.hasPrefix(".staging-") })
        let kept = try snapshot(s.root.appendingPathComponent(staging)).entries.values.compactMap { $0 }
        #expect(kept == [editedBytes])
    }

    @Test func trashesRemovedFile() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" })
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 0, removed: 1))
        #expect(trasher.trashed.map(\.standardizedFileURL) == [s.dir.appendingPathComponent("BG3.jpg").standardizedFileURL])
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2.png", "BG4.png"])
        #expect(try meta(s.root).files?.map(\.path) == ["backgrounds/BG1.jpeg", "backgrounds/BG2.png", "backgrounds/BG4.png"])
    }

    @Test func adoptedFilesAreNeverTrashed() async throws {
        let s = try await installLH()
        try ThemesFile.update(root: s.root, source: "HANCORE-linux", folder: "Last Horizon") { m in
            m.files = m.files?.map { f in var f = f; if f.path == "backgrounds/BG3.jpg" { f.adopted = true }; return f }
        }
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" })
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 0, removed: 0))
        #expect(trasher.trashed.isEmpty)
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG3.jpg")) == s.served["backgrounds/BG3.jpg"])
        #expect(try meta(s.root).files?.contains { $0.path == "backgrounds/BG3.jpg" } == false)
    }

    @Test func alreadyDeletedRemovedFileJustLosesItsRecord() async throws {
        let s = try await installLH()
        try FileManager.default.removeItem(at: s.dir.appendingPathComponent("BG3.jpg"))
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" })
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 0, removed: 0))
        #expect(trasher.trashed.isEmpty)
        #expect(try meta(s.root).files?.contains { $0.path == "backgrounds/BG3.jpg" } == false)
    }

    @Test func userFilesAreUntouched() async throws {
        let s = try await installLH()
        let mine = s.dir.appendingPathComponent("mine.jpg")
        writeImage(mine, gray: 0.7, type: .jpeg)
        let stamp = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: mine.path)
        let mineBytes = try Data(contentsOf: mine)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" }
                           + ["backgrounds/BG5.png", "backgrounds/mine.jpg"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        serve(s.fake, entry, "backgrounds/mine.jpg", imageData(gray: 0.1, type: .jpeg))
        serve(s.fake, entry, "backgrounds/BG1.jpeg", imageData(gray: 0.6, type: .jpeg))
        let trasher = FakeTrasher()
        _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(added: ["backgrounds/BG5.png", "backgrounds/mine.jpg"], changed: ["backgrounds/BG1.jpeg"],
                              removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        #expect(try Data(contentsOf: mine) == mineBytes)
        let date = try FileManager.default.attributesOfItem(atPath: mine.path)[.modificationDate] as? Date
        #expect(date == stamp)
        #expect(!trasher.trashed.contains { $0.lastPathComponent == "mine.jpg" })
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2.png", "BG4.png", "BG5.png", "mine-2.jpg", "mine.jpg"])
    }

    @Test func collisionWithUserFileGetsNumberedName() async throws {
        let s = try await installLH()
        let users = s.dir.appendingPathComponent("Sunset.JPG")
        writeImage(users, gray: 0.3, type: .jpeg)
        let usersBytes = try Data(contentsOf: users)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/sunset.jpg"])
        let bytes = imageData(gray: 0.9, type: .jpeg)
        serve(s.fake, entry, "backgrounds/sunset.jpg", bytes)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(added: ["backgrounds/sunset.jpg"]), theme: try scanned(s.root), entry: entry)
        #expect(summary.added == 1)
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("sunset-2.jpg")) == bytes)
        #expect(try Data(contentsOf: users) == usersBytes)
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/sunset.jpg" }?.local == "sunset-2.jpg")
    }

    @Test func skippedWallpapersStaySkipped() async throws {
        let s = try await installLH()
        let before = try scanned(s.root)
        let relBefore = try #require(before.wallpapers.first { $0.url.lastPathComponent == "BG2.png" }).relPath
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG2.png", bytes)
        _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: before, entry: entry)
        let after = try scanned(s.root)
        let w = try #require(after.wallpapers.first { $0.relPath == relBefore })
        #expect(try Data(contentsOf: w.url) == bytes)
        #expect(relBefore == "HANCORE-linux/Last Horizon/BG2.png")
    }

    @Test func nonImageAddedFileIsRecordedNotKept() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"])
        let html = Data("<html>nope</html>".utf8)
        serve(s.fake, entry, "backgrounds/BG5.png", html)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 0, removed: 0))
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2.png", "BG3.jpg", "BG4.png"])
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG5.png" }
                == InstalledFile(path: "backgrounds/BG5.png", sha: gitBlobSHA(html), local: nil))
    }

    @Test func notKeptFileThatBecomesAnImageIsSavedUnderAFreeName() async throws {
        let s = try await installLH()
        // BG4 was not kept last time; the user has a file of that name.
        try ThemesFile.update(root: s.root, source: "HANCORE-linux", folder: "Last Horizon") { m in
            m.files = m.files?.map { f in var f = f; if f.path == "backgrounds/BG4.png" { f.local = nil; f.sha = "old" }; return f }
        }
        let users = s.dir.appendingPathComponent("BG4.png")
        let usersBytes = try Data(contentsOf: users)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG4.png", bytes)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(changed: ["backgrounds/BG4.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 1, changed: 0, removed: 0))
        #expect(try Data(contentsOf: users) == usersBytes)
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG4-2.png")) == bytes)
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG4.png" }
                == InstalledFile(path: "backgrounds/BG4.png", sha: gitBlobSHA(bytes), local: "BG4-2.png"))
    }

    @Test func notKeptFileStillNotAnImageOnlyGetsTheNewSha() async throws {
        let s = try await installLH()
        try ThemesFile.update(root: s.root, source: "HANCORE-linux", folder: "Last Horizon") { m in
            m.files = m.files?.map { f in var f = f; if f.path == "backgrounds/BG4.png" { f.local = nil; f.sha = "old" }; return f }
        }
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let html = Data("<html>still nope</html>".utf8)
        serve(s.fake, entry, "backgrounds/BG4.png", html)
        let before = try names(s.dir)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(changed: ["backgrounds/BG4.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 0, removed: 0))
        #expect(try names(s.dir) == before)
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG4.png" }
                == InstalledFile(path: "backgrounds/BG4.png", sha: gitBlobSHA(html), local: nil))
    }

    @Test func deletedFileReturnsWhenTheArtistChangesIt() async throws {
        let s = try await installLH()
        try FileManager.default.removeItem(at: s.dir.appendingPathComponent("BG2.png"))
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG2.png", bytes)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 1, removed: 0))
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG2.png")) == bytes)
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG2.png" }?.local == "BG2.png")
    }

    @Test func failedDownloadChangesNothing() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        s.fake.routes[ThemeInstaller.rawURL(entry.repo, ref: entry.commit, path: "backgrounds/BG2.png")!.absoluteString] =
            (500, [:], Data())
        let before = try snapshot(s.root)
        let trasher = FakeTrasher()
        await #expect(throws: InstallError.http(500)) {
            _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
                .apply(UpdateDiff(added: ["backgrounds/BG5.png"], changed: ["backgrounds/BG2.png"],
                                  removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        }
        #expect(try snapshot(s.root) == before)
        #expect(trasher.trashed.isEmpty)
    }

    @Test func failedTrashAfterCommitIsNotFatal() async throws {
        let s = try await installLH()
        let gone: Set<String> = ["backgrounds/BG3.jpg", "backgrounds/BG4.png"]
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { !gone.contains($0) } + ["backgrounds/BG5.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        let trasher = FakeTrasher()
        trasher.failing = ["BG4.png"]
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(added: ["backgrounds/BG5.png"], removed: ["backgrounds/BG3.jpg", "backgrounds/BG4.png"]),
                   theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 1, changed: 0, removed: 1))
        #expect(trasher.trashed.map(\.lastPathComponent) == ["BG3.jpg"])
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2.png", "BG4.png", "BG5.png"])
        let m = try meta(s.root)
        #expect(m.commit == newCommit)
        #expect(m.files?.map(\.path) == ["backgrounds/BG1.jpeg", "backgrounds/BG2.png", "backgrounds/BG5.png"])
    }

    @Test func failedRecordWritePutsEverythingBack() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" } + ["backgrounds/BG5.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        serve(s.fake, entry, "backgrounds/BG2.png", imageData(gray: 0.9))
        let json = s.root.appendingPathComponent("themes.json")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: json.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: json.path) }
        let before = try snapshot(s.root)
        let trasher = FakeTrasher()
        await #expect(throws: (any Error).self) {
            _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
                .apply(UpdateDiff(added: ["backgrounds/BG5.png"], changed: ["backgrounds/BG2.png"],
                                  removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        }
        #expect(try snapshot(s.root) == before)
        #expect(trasher.trashed.isEmpty)
    }

    @Test func badRecordedLocalNamesAreNeverTrashedOrReplaced() async throws {
        for bad in ["", ".", "..", "../x.jpg", "sub/BG1.jpeg", "a:b.jpg"] {
            let s = try await installLH()
            let outside = s.root.appendingPathComponent("HANCORE-linux/x.jpg")
            writeImage(outside, gray: 0.4, type: .jpeg)
            // BG3 is removed upstream and BG2 changes; both records point somewhere unsafe.
            try ThemesFile.update(root: s.root, source: "HANCORE-linux", folder: "Last Horizon") { m in
                m.files = m.files?.map { f in
                    var f = f
                    if f.path == "backgrounds/BG3.jpg" || f.path == "backgrounds/BG2.png" { f.local = bad }
                    return f
                }
            }
            let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" })
            let bytes = imageData(gray: 0.95)
            serve(s.fake, entry, "backgrounds/BG2.png", bytes)
            let dirBefore = try snapshot(s.dir)
            let outsideBytes = try Data(contentsOf: outside)
            let trasher = FakeTrasher()
            let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
                .apply(UpdateDiff(changed: ["backgrounds/BG2.png"], removed: ["backgrounds/BG3.jpg"]),
                       theme: try scanned(s.root), entry: entry)
            #expect(trasher.trashed.isEmpty, "local \(bad)")
            #expect(summary == UpdateSummary(added: 1, changed: 0, removed: 0), "local \(bad)")
            #expect(try Data(contentsOf: outside) == outsideBytes, "local \(bad)")
            // Every file that was there is still there, unchanged; the new BG2 lands under a free name.
            var after = try snapshot(s.dir)
            #expect(after.entries.removeValue(forKey: "BG2-2.png") == .some(bytes), "local \(bad)")
            after.dates.removeValue(forKey: "BG2-2.png")
            #expect(after == dirBefore, "local \(bad)")
            let files = try #require(try meta(s.root).files)
            #expect(files.first { $0.path == "backgrounds/BG2.png" }?.local == "BG2-2.png", "local \(bad)")
            #expect(!files.contains { $0.path == "backgrounds/BG3.jpg" }, "local \(bad)")
        }
    }

    @Test func caseVariantOfADeletedFileIsNotReplaced() async throws {
        let s = try await installLH()
        try FileManager.default.removeItem(at: s.dir.appendingPathComponent("BG2.png"))
        let users = s.dir.appendingPathComponent("bg2.png")
        writeImage(users, gray: 0.3)
        let usersBytes = try Data(contentsOf: users)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths)
        let bytes = imageData(gray: 0.95)
        serve(s.fake, entry, "backgrounds/BG2.png", bytes)
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .apply(UpdateDiff(changed: ["backgrounds/BG2.png"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 1, changed: 0, removed: 0))
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2-2.png", "BG3.jpg", "BG4.png", "bg2.png"])
        #expect(try Data(contentsOf: users) == usersBytes)
        #expect(try Data(contentsOf: s.dir.appendingPathComponent("BG2-2.png")) == bytes)
        #expect(try meta(s.root).files?.first { $0.path == "backgrounds/BG2.png" }?.local == "BG2-2.png")
    }

    @Test func caseVariantOfADeletedFileIsNotTrashed() async throws {
        let s = try await installLH()
        try FileManager.default.removeItem(at: s.dir.appendingPathComponent("BG3.jpg"))
        let users = s.dir.appendingPathComponent("bg3.jpg")
        writeImage(users, gray: 0.3, type: .jpeg)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths.filter { $0 != "backgrounds/BG3.jpg" })
        let trasher = FakeTrasher()
        let summary = try await ThemeUpdater(root: s.root, http: s.fake, trasher: trasher)
            .apply(UpdateDiff(removed: ["backgrounds/BG3.jpg"]), theme: try scanned(s.root), entry: entry)
        #expect(summary == UpdateSummary(added: 0, changed: 0, removed: 0))
        #expect(trasher.trashed.isEmpty)
        #expect(FileManager.default.fileExists(atPath: users.path))
        #expect(try meta(s.root).files?.contains { $0.path == "backgrounds/BG3.jpg" } == false)
    }

    @Test func secondApplyForTheSameThemeIsRefusedWhileOneRuns() async throws {
        let s = try await installLH()
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        let gated = GatedHTTP(s.fake)
        let updater = ThemeUpdater(root: s.root, http: gated, trasher: FakeTrasher())
        let theme = try scanned(s.root)
        let first = Task { try await updater.apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: theme, entry: entry) }
        await gated.waitUntilEntered()
        await #expect(throws: UpdateError.alreadyUpdating) {
            _ = try await updater.apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: theme, entry: entry)
        }
        gated.release()
        #expect(try await first.value == UpdateSummary(added: 1, changed: 0, removed: 0))
        // Cleared once the first finished.
        _ = try await updater.apply(UpdateDiff(), theme: try scanned(s.root), entry: entry)
        #expect(try names(s.dir) == ["BG1.jpeg", "BG2.png", "BG3.jpg", "BG4.png", "BG5.png"])
    }

    @Test func missingFolderThrowsAndChangesNothing() async throws {
        let s = try await installLH()
        let t = try scanned(s.root)
        try FileManager.default.removeItem(at: s.dir)
        let entry = bumped(s.old, paths: s.old.wallpaperPaths + ["backgrounds/BG5.png"])
        serve(s.fake, entry, "backgrounds/BG5.png", imageData(gray: 0.95))
        let before = try snapshot(s.root)
        await #expect(throws: UpdateError.folderMissing) {
            _ = try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
                .apply(UpdateDiff(added: ["backgrounds/BG5.png"]), theme: t, entry: entry)
        }
        #expect(try snapshot(s.root) == before)
        #expect(!FileManager.default.fileExists(atPath: s.dir.path))
    }

    @Test func recordCommitChangesOnlyTheCommit() async throws {
        let s = try await installLH()
        let old = try meta(s.root)
        try await ThemeUpdater(root: s.root, http: s.fake, trasher: FakeTrasher())
            .recordCommit(theme: try scanned(s.root), entry: bumped(s.old, paths: s.old.wallpaperPaths))
        var want = old
        want.commit = newCommit
        #expect(try meta(s.root) == want)
    }

    @Test func adoptWritesRecordsAndKeepsOtherMeta() async throws {
        let root = tempDir()
        let dir = root.appendingPathComponent("HANCORE-linux/Last Horizon")
        writeImage(dir.appendingPathComponent("BG1.jpeg"), type: .jpeg)
        writeImage(dir.appendingPathComponent("mine.png"), gray: 1)
        let json: [String: Any] = [
            "HANCORE-linux": ["Last Horizon": ["display": "Last Horizon", "colors": ["#c38b7b"], "about": "Dusk",
                                               "discover": true, "light": false, "futureKey": ["x": 1],
                                               "repo": "https://github.com/HANCORE-linux/omarchy-lasthorizon-theme"]],
            "other": ["Thing": ["display": "Thing"]],
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: root.appendingPathComponent("themes.json"))
        let t = try scanned(root)
        let entry = try lhCatalogTheme()
        try await ThemeUpdater(root: root, http: FakeHTTP(), trasher: FakeTrasher()).adopt(theme: t, entry: entry)
        let m = try meta(root)
        #expect(m.display == "Last Horizon" && m.colors == ["#c38b7b"] && m.about == "Dusk" && m.discover == true)
        #expect(m.slug == "lasthorizon" && m.commit == entry.commit)
        #expect(m.files == ThemeUpdates.adoptionRecords(theme: t, entry: entry, root: root))
        #expect(m.files?.first?.adopted == true)
        let raw = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("themes.json")))
            as? [String: [String: [String: Any]]])
        #expect((raw["HANCORE-linux"]?["Last Horizon"]?["futureKey"] as? [String: Int]) == ["x": 1])
        #expect((raw["other"]?["Thing"]?["display"] as? String) == "Thing")
    }

    @Test func updatingAThemeWithNoEntryThrows() throws {
        let root = tempDir()
        try Data("{\"other\": {}}".utf8).write(to: root.appendingPathComponent("themes.json"))
        let before = try Data(contentsOf: root.appendingPathComponent("themes.json"))
        #expect(throws: UpdateError.themeMissing) {
            try ThemesFile.update(root: root, source: "HANCORE-linux", folder: "Last Horizon") { $0.commit = newCommit }
        }
        #expect(try Data(contentsOf: root.appendingPathComponent("themes.json")) == before)
    }

    @Test func summaryMessage() {
        #expect(UpdateSummary(added: 3, changed: 0, removed: 1).message == "3 new, 1 removed")
        #expect(UpdateSummary(added: 3, changed: 1, removed: 1).message == "3 new, 1 changed, 1 removed")
        #expect(UpdateSummary(added: 0, changed: 2, removed: 0).message == "2 changed")
    }
}

// MARK: - Update helpers

/// Records what it was asked to trash and moves it into a temp folder; never touches the real Trash.
final class FakeTrasher: Trasher, @unchecked Sendable {
    struct Failure: Error {}
    var trashed: [URL] = []
    /// File names whose trashing fails.
    var failing: Set<String> = []
    let bin = tempDir()
    func trash(_ url: URL) throws {
        if failing.contains(url.lastPathComponent) { throw Failure() }
        trashed.append(url)
        try FileManager.default.moveItem(at: url, to: bin.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent))
    }
    /// The bytes of everything trashed.
    func binContents() throws -> [Data] {
        try FileManager.default.contentsOfDirectory(at: bin, includingPropertiesForKeys: nil).map { try Data(contentsOf: $0) }
    }
}

/// Passes requests to `inner`, but holds each one until `release()` is called.
private final class GatedHTTP: HTTPClient, @unchecked Sendable {
    let inner: FakeHTTP
    private let entered = AsyncStream<Void>.makeStream()
    private let gate = AsyncStream<Void>.makeStream()
    init(_ inner: FakeHTTP) { self.inner = inner }
    func waitUntilEntered() async { for await _ in entered.stream { return } }
    func release() { gate.continuation.yield(); gate.continuation.finish() }
    func get(_ url: URL, headers: [String: String]) async throws -> (Data, HTTPURLResponse) {
        entered.continuation.yield()
        for await _ in gate.stream { break }
        return try await inner.get(url, headers: headers)
    }
}

/// A catalog theme owned by bjarneo, so it installs under the bjarneo source.
private func tokyoNight(commit: String) -> CatalogTheme {
    ct("tokyo-night", name: "Tokyo Night", author: "bjarneo", repo: GitHubRepo(owner: "bjarneo", name: "omarchy-tokyo-night-theme"),
       commit: commit, paths: ["backgrounds/0.png", "backgrounds/1.png"])
}

private struct InstalledLH {
    let root: URL, dir: URL, old: CatalogTheme, fake: FakeHTTP, served: [String: Data], requestsAfterInstall: Int
}

/// A temp library with Last Horizon installed from the fixture catalog through `FakeHTTP`.
private func installLH() async throws -> InstalledLH {
    let old = try lhCatalogTheme()
    let (fake, served) = catalogFake(old)
    let root = tempDir()
    let dir = try await ThemeInstaller(root: root, http: fake, trasher: FakeTrasher()).install(old)
    return InstalledLH(root: root, dir: dir, old: old, fake: fake, served: served, requestsAfterInstall: fake.requests.count)
}

/// The catalog theme at `newCommit` with `paths`, serving every path's bytes unchanged from `old`'s.
private func bumped(_ t: CatalogTheme, paths: [String], commit: String = newCommit) -> CatalogTheme {
    CatalogTheme(slug: t.slug, name: t.name, repo: t.repo, author: t.author, description: t.description,
                 license: t.license, isLight: t.isLight, hue: t.hue, accent: t.accent, background: t.background,
                 foreground: t.foreground, palette: t.palette, wallpaperPaths: paths, hasVideo: t.hasVideo,
                 totalBytes: t.totalBytes, commit: commit, thumb: t.thumb, preview: t.preview,
                 placeholder: t.placeholder, stars: t.stars, added: t.added, pushed: t.pushed, tags: t.tags,
                 featured: t.featured)
}

private func serve(_ fake: FakeHTTP, _ entry: CatalogTheme, _ path: String, _ data: Data) {
    fake.routes[ThemeInstaller.rawURL(entry.repo, ref: entry.commit, path: path)!.absoluteString] = (200, [:], data)
}

private func scanned(_ root: URL) throws -> Theme {
    let meta = MetaIndex.load(from: root.appendingPathComponent("themes.json"))
    return try #require(LibraryScanner.scan(root: root, meta: meta, analyzer: ImageAnalyzer(cacheDir: tempDir()))
        .first { $0.key == "HANCORE-linux/Last Horizon" })
}

private func meta(_ root: URL) throws -> ThemeMeta {
    try #require(MetaIndex.load(from: root.appendingPathComponent("themes.json"))
        .meta(source: "HANCORE-linux", folder: "Last Horizon"))
}

private func names(_ dir: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
}

/// Every file and folder under `root` (hidden ones included), with each file's bytes and modification date.
private struct Snapshot: Equatable {
    var entries: [String: Data?] = [:]
    var dates: [String: Date] = [:]
}

private func snapshot(_ root: URL) throws -> Snapshot {
    var s = Snapshot()
    let fm = FileManager.default
    guard let e = fm.enumerator(atPath: root.path) else { return s }
    for case let rel as String in e {
        let url = root.appendingPathComponent(rel)
        var isDir: ObjCBool = false
        _ = fm.fileExists(atPath: url.path, isDirectory: &isDir)
        s.entries[rel] = isDir.boolValue ? .some(nil) : try Data(contentsOf: url)
        if !isDir.boolValue { s.dates[rel] = try fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date }
    }
    return s
}

