import Foundation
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

    @Test func bjarneoIsNeverUpdatable() {
        let b = lib("bjarneo/Last Horizon", repo: lhRepo, slug: "lasthorizon", discover: true)
        #expect(!ThemeUpdates.isUpdatable(b))
        let links = LibraryLinks(themes: [b], catalog: Catalog(generatedAt: nil, themes: [lhEntry()]))
        #expect(links.keyBySlug == ["lasthorizon": "bjarneo/Last Horizon"])
        #expect(links.updatable.isEmpty)
    }

    @Test func updatableNeedsSlugOrDiscoverMark() {
        #expect(ThemeUpdates.isUpdatable(lib("o/A", slug: "a")))
        #expect(ThemeUpdates.isUpdatable(lib("o/A", discover: true)))
        #expect(!ThemeUpdates.isUpdatable(lib("o/A", repo: lhRepo)))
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
}
