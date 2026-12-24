import Foundation

/// Which library themes correspond to which catalog themes.
public struct LibraryLinks: Equatable, Sendable {
    /// Catalog slug → library theme key, for "In library". Any matching theme counts, hand-added ones included.
    public let keyBySlug: [String: String]
    /// Library theme key → catalog slug, for themes the app may update.
    public let updatable: [String: String]

    /// Each theme links by its recorded slug when the catalog has it, else by repo (compared without case).
    /// When several themes link to one catalog theme, an updatable one wins, then the lowest key.
    public init(themes: [Theme], catalog: Catalog) {
        var bySlug: [String: Theme] = [:]
        var updatable: [String: String] = [:]
        for theme in themes {
            guard let slug = Self.linkedSlug(theme, catalog: catalog) else { continue }
            let canUpdate = ThemeUpdates.isUpdatable(theme)
            if canUpdate { updatable[theme.key] = slug }
            if let current = bySlug[slug] {
                let currentUpdates = ThemeUpdates.isUpdatable(current)
                if currentUpdates && !canUpdate { continue }
                if currentUpdates == canUpdate && current.key <= theme.key { continue }
            }
            bySlug[slug] = theme
        }
        keyBySlug = bySlug.mapValues(\.key)
        self.updatable = updatable
    }

    private static func linkedSlug(_ theme: Theme, catalog: Catalog) -> String? {
        if let slug = theme.slug, catalog.theme(slug: slug) != nil { return slug }
        guard let url = theme.repo, let repo = GitHubRepo.parse(url.absoluteString) else { return nil }
        return catalog.theme(repo: repo)?.slug
    }
}

/// How a theme's recorded wallpapers differ from the catalog's. Repo paths, each list ordered by path.
public struct UpdateDiff: Equatable, Sendable {
    public var added: [String] = []
    public var changed: [String] = []
    public var removed: [String] = []
    public var isEmpty: Bool { added.isEmpty && changed.isEmpty && removed.isEmpty }

    public init(added: [String] = [], changed: [String] = [], removed: [String] = []) {
        self.added = added; self.changed = changed; self.removed = removed
    }
}

public enum UpdateStatus: Equatable, Sendable {
    case current
    /// A Discover theme with no records: adopt it quietly.
    case needsAdoption
    /// New commit, same wallpapers: record it quietly.
    case commitOnly
    case available(UpdateDiff)
}

public enum ThemeUpdates {
    /// Only themes the app added through Discover, and never bjarneo's (their keys can't be mapped back to a folder).
    public static func isUpdatable(_ theme: Theme) -> Bool {
        (theme.slug != nil || theme.fromDiscover) && theme.source != "bjarneo"
    }

    /// Pure comparison of records against the new commit. `hashes` is repo path → blob sha at
    /// `entry.commit`, or nil when the tree could not be fetched (then only added/removed count).
    /// Compares against the records, never the disk, so a file the user deleted does not come back.
    public static func status(theme: Theme, entry: CatalogTheme, hashes: [String: String]?) -> UpdateStatus {
        if theme.commit == entry.commit { return .current }
        guard let files = theme.files else { return .needsAdoption }
        let upstream = Set(entry.wallpaperPaths)
        let recorded = Set(files.map(\.path))
        var diff = UpdateDiff()
        diff.added = upstream.subtracting(recorded).sorted()
        // A record that was never kept has nothing to remove.
        diff.removed = Set(files.filter { !upstream.contains($0.path) && $0.local != nil }.map(\.path)).sorted()
        if let hashes {
            diff.changed = Set(files.filter { f in
                guard upstream.contains(f.path), let old = f.sha, let new = hashes[f.path] else { return false }
                return old != new
            }.map(\.path)).sorted()
        }
        return diff.isEmpty ? .commitOnly : .available(diff)
    }

    /// Records for a pre-release Discover theme: local files whose names match catalog wallpapers
    /// (hashed, adopted = true), and catalog wallpapers missing locally (local = nil, sha = nil).
    /// Names are compared without case against what an install would have saved; other files get no record.
    public static func adoptionRecords(theme: Theme, entry: CatalogTheme, root: URL) -> [InstalledFile] {
        let dir = root.appendingPathComponent(theme.key)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var onDisk: [String: String] = [:]   // lowercased name → name on disk
        for name in names { onDisk[name.lowercased()] = name }
        return entry.wallpaperPaths.map { path in
            if let expected = ThemeInstaller.localName(for: path, taken: []),
               let local = onDisk[expected.lowercased()],
               let data = try? Data(contentsOf: dir.appendingPathComponent(local)) {
                return InstalledFile(path: path, sha: gitBlobSHA(data), local: local, adopted: true)
            }
            return InstalledFile(path: path, sha: nil, local: nil)
        }
    }
}

/// Blob hashes of a theme repo's `backgrounds/` folder at a commit, from GitHub's tree API, cached on disk per commit.
public actor TreeHashes {
    private let cacheDir: URL
    private let http: HTTPClient
    private var memory: [String: [String: String]] = [:]

    public init(cacheDir: URL, http: HTTPClient = URLSessionHTTPClient()) {
        self.cacheDir = cacheDir
        self.http = http
    }

    /// Blob sha by path for `backgrounds/` at a commit: one api.github.com call, cached on disk per commit.
    /// A truncated tree is an error, never a partial answer.
    public func hashes(repo: GitHubRepo, commit: String) async throws -> [String: String] {
        let id = "\(repo.owner)/\(repo.name)@\(commit)".lowercased()
        if let hit = memory[id] { return hit }
        let file = cacheFile(repo: repo, commit: commit)
        if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode([String: String].self, from: data) {
            memory[id] = cached
            return cached
        }
        let url = URL(string: "https://api.github.com/repos/\(repo.owner)/\(repo.name)/git/trees/\(commit)?recursive=1")!
        let data = try await githubGET(http, url)
        struct Tree: Decodable {
            struct Item: Decodable { let path: String; let type: String; let sha: String }
            let tree: [Item]
            let truncated: Bool?
        }
        // Same mapping as ThemeInstaller.inspect for a reply that isn't a usable tree.
        guard let tree = try? JSONDecoder().decode(Tree.self, from: data), tree.truncated != true else {
            throw InstallError.http(200)
        }
        var result: [String: String] = [:]
        for item in tree.tree where item.type == "blob" && item.path.hasPrefix("backgrounds/") {
            result[item.path] = item.sha
        }
        memory[id] = result
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? JSONEncoder().encode(result).write(to: file, options: .atomic)
        return result
    }

    private func cacheFile(repo: GitHubRepo, commit: String) -> URL {
        let raw = "\(repo.owner)_\(repo.name)_\(commit)".lowercased()
        let safe = String(raw.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." ? $0 : "-" })
        return cacheDir.appendingPathComponent("tree-\(safe).json")
    }
}
