import Foundation

/// Which library themes correspond to which catalog themes.
public struct LibraryLinks: Equatable, Sendable {
    /// Catalog slug → library theme key, for "In library". Any matching theme counts, hand-added ones included.
    public let keyBySlug: [String: String]
    /// Library theme key → catalog slug, for themes the app may update.
    public let updatable: [String: String]

    /// No links, for when there is no catalog.
    public init() {
        keyBySlug = [:]
        updatable = [:]
    }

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
    /// Only themes the app added through Discover: any with a recorded slug (native Discover installed it), or one
    /// marked `discover` by the old Discover, except under bjarneo, where that mark sits in an entry shared by every
    /// folder whose name normalizes the same and so can't be tied to one folder. A bjarneo theme gets a slug only from
    /// an entry that names its exact folder (see `ThemeMeta.folder`).
    public static func isUpdatable(_ theme: Theme) -> Bool {
        theme.slug != nil || (theme.fromDiscover && theme.source != "bjarneo")
    }

    /// Pure comparison of records against the new commit. `hashes` is repo path → blob sha at
    /// `entry.commit`, or nil when the tree could not be fetched (then only added/removed count).
    /// Compares against the records, never the disk, so a file the user deleted does not come back.
    /// A theme that is not updatable is always current, whatever its records say.
    public static func status(theme: Theme, entry: CatalogTheme, hashes: [String: String]?) -> UpdateStatus {
        if !isUpdatable(theme) || theme.commit == entry.commit { return .current }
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

    /// A full git commit id: exactly 40 lowercase hex characters. Checked before a commit goes into any URL.
    public static func isValidCommit(_ commit: String) -> Bool {
        commit.utf8.count == 40 && commit.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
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

/// One update, taken whole: the library theme it applies to, the catalog entry its diff was computed against, the
/// diff, and whether tree hashes were known. Applying a diff with any other entry would record a commit whose changes
/// were never looked at. Without hashes, changed files couldn't be seen, so the update must not record the commit.
public struct PlannedUpdate: Equatable, Sendable {
    /// Library theme key.
    public let key: String
    public let entry: CatalogTheme
    public let diff: UpdateDiff
    public let hashesKnown: Bool

    public init(key: String, entry: CatalogTheme, diff: UpdateDiff, hashesKnown: Bool) {
        self.key = key; self.entry = entry; self.diff = diff; self.hashesKnown = hashesKnown
    }
}

/// What one pass over the library should do: which themes to adopt or quietly move to the new commit, and which
/// updates to offer. Only themes in `LibraryLinks.updatable` are ever considered.
public struct UpdateWork: Equatable, Sendable {
    /// Library keys of Discover themes added before records existed.
    public var adopt: [String] = []
    /// Library keys whose new commit has the same wallpapers.
    public var recordCommit: [String] = []
    /// Updates to offer, by catalog slug.
    public var available: [String: UpdateDiff] = [:]
    /// Each offered update whole (theme key, catalog entry, diff), by slug.
    public var targets: [String: PlannedUpdate] = [:]

    public init() {}

    /// Updatable themes whose recorded commit differs from the catalog's, ordered by key: the only themes that
    /// can need any work, and so the only ones worth fetching tree hashes for.
    public static func stale(themes: [Theme], links: LibraryLinks, catalog: Catalog) -> [(theme: Theme, entry: CatalogTheme)] {
        themes.sorted { $0.key < $1.key }.compactMap { theme in
            guard ThemeUpdates.isUpdatable(theme), let slug = links.updatable[theme.key],
                  let entry = catalog.theme(slug: slug), theme.commit != entry.commit else { return nil }
            return (theme, entry)
        }
    }

    /// Whether a stale theme's status depends on tree hashes. One awaiting adoption has no records to compare.
    public static func needsHashes(_ theme: Theme) -> Bool { theme.files != nil }

    /// `hashes` is tree hashes by library key; a missing key means they couldn't be fetched. Then only added and
    /// removed paths count, and a commit that looks unchanged is not recorded, since that would hide a changed file.
    /// When two library copies have an update for one slug, the one `links.keyBySlug` names wins, else the lowest key.
    public init(themes: [Theme], links: LibraryLinks, catalog: Catalog, hashes: [String: [String: String]]) {
        for (theme, entry) in Self.stale(themes: themes, links: links, catalog: catalog) {
            let treeHashes = hashes[theme.key]
            switch ThemeUpdates.status(theme: theme, entry: entry, hashes: treeHashes) {
            case .current: break
            case .needsAdoption: adopt.append(theme.key)
            case .commitOnly: if treeHashes != nil { recordCommit.append(theme.key) }
            case .available(let diff):
                guard targets[entry.slug] == nil || theme.key == links.keyBySlug[entry.slug] else { continue }
                available[entry.slug] = diff
                targets[entry.slug] = PlannedUpdate(key: theme.key, entry: entry, diff: diff, hashesKnown: treeHashes != nil)
            }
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
        guard ThemeUpdates.isValidCommit(commit) else { throw UpdateError.invalidCommit }
        let id = "\(repo.owner)/\(repo.name)@\(commit)".lowercased()
        if let hit = memory[id] { return hit }
        let file = cacheFile(repo: repo, commit: commit)
        if let data = try? Data(contentsOf: file), let cached = try? JSONDecoder().decode([String: String].self, from: data) {
            memory[id] = cached
            return cached
        }
        let segment = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let owner = repo.owner.addingPercentEncoding(withAllowedCharacters: segment),
              let name = repo.name.addingPercentEncoding(withAllowedCharacters: segment),
              let url = URL(string: "https://api.github.com/repos/\(owner)/\(name)/git/trees/\(commit)?recursive=1")
        else { throw InstallError.notFound }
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

public enum UpdateError: Error, Equatable, Sendable {
    /// The theme was not added through Discover (see `ThemeUpdates.isUpdatable`), so the app never changes it.
    case notUpdatable
    /// The catalog's commit is not a 40-character lowercase hex id.
    case invalidCommit
    /// themes.json has no readable entry for the theme.
    case themeMissing
    /// The theme's folder is not in the library.
    case folderMissing
    /// A repo path that can't be turned into a download URL.
    case badPath(String)
    /// An update of this theme is already running.
    case alreadyUpdating
    /// An update failed and some files could not be put back; the originals are in this folder.
    case rollbackFailed(String)

    public var message: String {
        switch self {
        case .notUpdatable: "This theme wasn't added through Discover, so it can't be updated"
        case .invalidCommit: "The marketplace listed a commit Backgrounds doesn't understand"
        case .themeMissing: "This theme isn't recorded in themes.json"
        case .folderMissing: "This theme's folder is missing from the library"
        case .badPath(let p): "Couldn't download \(p)"
        case .alreadyUpdating: "This theme is already being updated"
        case .rollbackFailed(let path): "The update failed and some pictures couldn't be put back. The originals are in \(path)"
        }
    }
}

/// What an update did: files actually added, replaced and moved to the Trash.
public struct UpdateSummary: Equatable, Sendable {
    public let added: Int, changed: Int, removed: Int

    public init(added: Int, changed: Int, removed: Int) {
        self.added = added; self.changed = changed; self.removed = removed
    }

    /// "3 new, 1 changed, 1 removed", leaving out zero parts.
    public var message: String {
        let parts = [(added, "new"), (changed, "changed"), (removed, "removed")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return parts.isEmpty ? "no wallpapers changed" : parts.joined(separator: ", ")
    }
}

/// Moves a file to the Trash. Injectable so tests never touch the real one.
public protocol Trasher: Sendable { func trash(_ url: URL) throws }

public struct FinderTrasher: Trasher {
    public init() {}
    public func trash(_ url: URL) throws { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
}

/// Changes an updatable theme's folder and records to match a newer catalog commit.
/// Only files with a record are ever replaced or trashed; every other file in the folder is left alone.
public actor ThemeUpdater {
    private let root: URL
    private let http: HTTPClient
    private let trasher: Trasher
    /// Keys of themes with an `apply` running.
    private var updating: Set<String> = []

    public init(root: URL, http: HTTPClient = URLSessionHTTPClient(), trasher: Trasher = FinderTrasher()) {
        self.root = root
        self.http = http
        self.trasher = trasher
    }

    /// Writes records for a pre-release Discover theme and records the catalog commit. No downloads.
    public func adopt(theme: Theme, entry: CatalogTheme) throws {
        try Self.check(theme, entry)
        let records = ThemeUpdates.adoptionRecords(theme: theme, entry: entry, root: root)
        try ThemesFile.update(root: root, source: theme.source, folder: theme.folder) { m in
            m.slug = entry.slug; m.commit = entry.commit; m.files = records
        }
    }

    /// Records the new commit only.
    public func recordCommit(theme: Theme, entry: CatalogTheme) throws {
        try Self.check(theme, entry)
        try ThemesFile.update(root: root, source: theme.source, folder: theme.folder) { m in
            m.slug = entry.slug; m.commit = entry.commit
        }
    }

    /// Downloads added and changed files to a staging folder first, then moves them in, rewrites the
    /// records, and trashes removed ones. Throws with nothing changed if any download fails.
    ///
    /// - A recorded local name is used only if it is a plain file name (see `usableLocal`) and no file that
    ///   differs from it only in case is in the folder; otherwise the record counts as not kept.
    /// - A changed file replaces its recorded local name (bringing it back if the user deleted it), so its
    ///   relPath and any "Skip in rotation" choice survive. If the new version is not an image, the old file stays.
    ///   Only a plain file is replaced; a folder or anything else at that name keeps it, and the new file gets a free
    ///   name. The old file is hashed first: if it isn't what the app recorded (the user edited it, or there is no
    ///   recorded hash), it goes to the Trash once the records are written; if it can't be, staging is kept with it.
    /// - An added file, or a changed one with no usable local name, gets a name no file in the folder
    ///   (or record) has, compared without case.
    /// - A removed file goes to the Trash only if it was not adopted and is in the folder under exactly its
    ///   recorded name; either way its record is dropped.
    /// - Moves and the themes.json write are undone together if either fails, leaving everything as it was.
    ///   Trashing happens only after the records are written; a file that can't be trashed is left in place,
    ///   unrecorded, and is not counted.
    /// - With `hashesKnown` false (the diff was worked out without tree hashes, so in-place changes couldn't be seen),
    ///   the records are written but the recorded commit is left as it was, so the next check looks at it again.
    /// - A second `apply` for a theme that is already updating throws `alreadyUpdating`.
    /// - `progress` is told (downloaded, total) after each download.
    public func apply(_ diff: UpdateDiff, theme: Theme, entry: CatalogTheme, hashesKnown: Bool = true,
                      progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> UpdateSummary {
        try Self.check(theme, entry)
        guard !updating.contains(theme.key) else { throw UpdateError.alreadyUpdating }
        updating.insert(theme.key)
        defer { updating.remove(theme.key) }

        let fm = FileManager.default
        let dir = root.appendingPathComponent(theme.source).appendingPathComponent(theme.folder)
        guard Self.isFolder(dir) else { throw UpdateError.folderMissing }
        guard currentMeta(theme) != nil else { throw UpdateError.themeMissing }

        let fetchPaths = Self.unique(diff.added + diff.changed)
        var urls: [URL] = []
        for path in fetchPaths {
            guard let url = ThemeInstaller.checkedRawURL(entry.repo, ref: entry.commit, path: path) else {
                throw UpdateError.badPath(path)
            }
            urls.append(url)
        }

        // 1. Download everything. The theme folder is not touched until every download has succeeded.
        let staging = root.appendingPathComponent(".staging-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        var keepStaging = false
        defer { if !keepStaging { try? fm.removeItem(at: staging) } }
        struct Fetched { let sha: String; let isImage: Bool; let staged: URL }
        var fetched: [String: Fetched] = [:]
        for (i, path) in fetchPaths.enumerated() {
            try Task.checkCancellation()
            let data = try await githubGET(http, urls[i])
            let staged = staging.appendingPathComponent("new-\(i)")
            try data.write(to: staged)
            fetched[path] = Fetched(sha: gitBlobSHA(data), isImage: ThemeInstaller.isImage(data), staged: staged)
            progress?(i + 1, fetchPaths.count)
        }
        try Task.checkCancellation()

        // 2. Plan. No `await` from here on, so the records and folder read below are what gets changed.
        // Names are only listed, never opened, so files without a record are never read.
        guard Self.isFolder(dir) else { throw UpdateError.folderMissing }
        guard let meta = currentMeta(theme) else { throw UpdateError.themeMissing }
        var records = meta.files ?? []
        var index: [String: Int] = [:]
        for (i, r) in records.enumerated() where index[r.path] == nil { index[r.path] = i }
        let onDisk = Set(try fm.contentsOfDirectory(atPath: dir.path))           // exact names
        let onDiskLower = Set(onDisk.map { $0.lowercased() })
        var taken = onDiskLower.union(records.compactMap { Self.usableLocal($0.local)?.lowercased() })
        /// The record's local name if it is safe, not shadowed by a name differing only in case, and, when something
        /// is there, a plain file (the type is read without following a symlink).
        func ownedLocal(_ r: InstalledFile) -> String? {
            guard let l = Self.usableLocal(r.local) else { return nil }
            if onDisk.contains(l) {
                let type = try? fm.attributesOfItem(atPath: dir.appendingPathComponent(l).path)[.type] as? FileAttributeType
                return type == .typeRegular ? l : nil
            }
            return onDiskLower.contains(l.lowercased()) ? nil : l
        }
        /// `trashOld`: the file being replaced isn't what the app recorded, so it goes to the Trash, not with staging.
        struct Placement { let staged: URL; let dest: URL; let replaces: Bool; var trashOld = false }
        var placements: [Placement] = []
        var added = 0, changed = 0

        for path in fetchPaths {
            guard let f = fetched[path] else { continue }
            var r = index[path].map { records[$0] } ?? InstalledFile(path: path, sha: nil, local: nil)
            r.local = ownedLocal(r)
            if let local = r.local {
                if f.isImage {
                    let dest = dir.appendingPathComponent(local)
                    // Only a recorded file is read here, to tell the app's download from the user's edit of it.
                    let edited = onDisk.contains(local)
                        && (r.sha == nil || (try? Data(contentsOf: dest)).map(gitBlobSHA) != r.sha)
                    placements.append(Placement(staged: f.staged, dest: dest, replaces: true, trashOld: edited))
                    changed += 1
                }
            } else if f.isImage, let name = ThemeInstaller.localName(for: path, taken: taken) {
                taken.insert(name.lowercased())
                placements.append(Placement(staged: f.staged, dest: dir.appendingPathComponent(name), replaces: false))
                r.local = name
                r.adopted = nil
                added += 1
            }
            r.sha = f.sha
            if let i = index[path] { records[i] = r } else { index[path] = records.count; records.append(r) }
        }

        let upstream = Set(entry.wallpaperPaths)
        let destinations = Set(placements.map { $0.dest.lastPathComponent.lowercased() })
        var dropped: Set<String> = []
        var toTrash: [URL] = []
        for path in Self.unique(diff.removed) where !upstream.contains(path) && fetched[path] == nil {
            guard let i = index[path] else { continue }
            dropped.insert(path)
            let r = records[i]
            guard r.adopted != true, let local = Self.usableLocal(r.local), onDisk.contains(local),
                  !destinations.contains(local.lowercased()) else { continue }
            let url = dir.appendingPathComponent(local)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue { toTrash.append(url) }
        }
        records.removeAll { dropped.contains($0.path) }

        // 3. Move into place and write themes.json; undo the moves if either fails.
        enum Step { case placed(URL, back: URL), backedUp(URL, backup: URL) }
        var steps: [Step] = []
        var trashBackups: [URL] = []
        do {
            for (i, p) in placements.enumerated() {
                if p.replaces && onDisk.contains(p.dest.lastPathComponent) {
                    // Kept under its own name, so a copy sent to the Trash is recognisable there.
                    let holder = staging.appendingPathComponent("old-\(i)")
                    try fm.createDirectory(at: holder, withIntermediateDirectories: false)
                    let backup = holder.appendingPathComponent(p.dest.lastPathComponent)
                    try fm.moveItem(at: p.dest, to: backup)
                    steps.append(.backedUp(p.dest, backup: backup))
                    if p.trashOld { trashBackups.append(backup) }
                }
                try fm.moveItem(at: p.staged, to: p.dest)   // fails rather than overwrite an existing file
                steps.append(.placed(p.dest, back: p.staged))
            }
            let final = records
            try ThemesFile.update(root: root, source: theme.source, folder: theme.folder) { m in
                m.slug = entry.slug
                if hashesKnown { m.commit = entry.commit }
                m.files = final
            }
        } catch {
            var undoFailed = false
            for step in steps.reversed() {
                do {
                    switch step {
                    case .placed(let url, let back): try fm.moveItem(at: url, to: back)
                    case .backedUp(let url, let backup): try fm.moveItem(at: backup, to: url)
                    }
                } catch { undoFailed = true }
            }
            if undoFailed {
                keepStaging = true   // it may hold the only copy of a replaced file
                throw UpdateError.rollbackFailed(staging.path)
            }
            throw error
        }

        // 4. The records no longer list these files, so one that can't be trashed is simply left alone.
        var trashed = 0
        for url in toTrash where (try? trasher.trash(url)) != nil { trashed += 1 }
        // A replaced file the user had edited: to the Trash, or, failing that, kept in staging.
        for url in trashBackups where (try? trasher.trash(url)) == nil { keepStaging = true }
        return UpdateSummary(added: added, changed: changed, removed: trashed)
    }

    /// The theme's entry in themes.json as it is now. Nil under bjarneo when the entry's records name another folder.
    private func currentMeta(_ theme: Theme) -> ThemeMeta? {
        let m = MetaIndex.load(from: root.appendingPathComponent("themes.json")).meta(source: theme.source, folder: theme.folder)
        return theme.source != "bjarneo" || m?.folder == theme.folder ? m : nil
    }

    /// A recorded local name the updater may touch: a plain file name, as `ThemeInstaller.localName` would make
    /// it (not empty, `.` or `..`, no `/` or `:`, not hidden). Anything else would resolve to the theme folder or
    /// outside it.
    static func usableLocal(_ local: String?) -> String? {
        guard let local, ThemeInstaller.localName(for: local, taken: []) == local else { return nil }
        return local
    }

    private static func isFolder(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func check(_ theme: Theme, _ entry: CatalogTheme) throws {
        guard ThemeUpdates.isUpdatable(theme) else { throw UpdateError.notUpdatable }
        guard ThemeUpdates.isValidCommit(entry.commit) else { throw UpdateError.invalidCommit }
    }

    private static func unique(_ paths: [String]) -> [String] {
        var seen: Set<String> = []
        return paths.filter { seen.insert($0).inserted }
    }
}
