import Foundation
import ImageIO
import CryptoKit

/// Minimal HTTP GET, injectable for tests.
public protocol HTTPClient: Sendable {
    func get(_ url: URL, headers: [String: String]) async throws -> (Data, HTTPURLResponse)
}

extension HTTPClient {
    public func get(_ url: URL) async throws -> (Data, HTTPURLResponse) { try await get(url, headers: [:]) }
}

/// URLSession-backed client. GitHub requires a User-Agent.
public struct URLSessionHTTPClient: HTTPClient {
    public init() {}
    public func get(_ url: URL, headers: [String: String]) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url, timeoutInterval: 60)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("Backgrounds-macOS", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw InstallError.network("Unexpected response") }
        return (data, http)
    }
}

public enum InstallError: Error, Equatable, Sendable {
    case noWallpapers
    case rateLimited(resetsAt: Date?)
    case notFound
    case http(Int)
    case network(String)
    /// The destination ("<source>/<folder>") already holds something the app didn't record for this theme.
    case alreadyInLibrary(String)
    /// themes.json exists but isn't a JSON object; nothing was downloaded or written.
    case themesFileUnreadable

    public var message: String {
        switch self {
        case .alreadyInLibrary(let folder): "A folder named “\(folder)” is already in your library, so nothing was added"
        case .themesFileUnreadable:
            "Couldn't read themes.json in your library, so nothing was added. The file was left untouched."
        case .noWallpapers: "No wallpapers in this theme"
        case .rateLimited(let at):
            "GitHub's hourly limit reached" + (at.map { " — try again after \($0.formatted(date: .omitted, time: .shortened))" } ?? "")
        case .notFound: "Couldn't find that repository on GitHub"
        case .http(let code): "GitHub returned an error (\(code))"
        case .network(let msg): "Couldn't reach GitHub: \(msg)"
        }
    }
}

/// What a theme repo offers: the images in its backgrounds/ folder and its colors.toml.
public struct RemoteTheme: Equatable, Sendable {
    public let listing: ThemeListing
    public let imagePaths: [String]
    public let colorsPath: String?
}

/// Downloads a theme's wallpapers from GitHub into `<root>/<owner>/<Theme Name>/` and records its metadata.
public actor ThemeInstaller {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp"]
    public nonisolated let root: URL
    private let http: HTTPClient
    private let trasher: Trasher
    private var cache: [GitHubRepo: RemoteTheme] = [:]

    public init(root: URL, http: HTTPClient = URLSessionHTTPClient(), trasher: Trasher = FinderTrasher()) {
        self.root = root
        self.http = http
        self.trasher = trasher
    }

    /// The theme's folder: the one themes.json already records for this repo (any name), else `<owner>/<Theme Name>`.
    public nonisolated func folder(for listing: ThemeListing) -> URL {
        if let existing = ThemesFile.folder(root: root, source: listing.repo.owner, repo: listing.repo) {
            return root.appendingPathComponent(listing.repo.owner).appendingPathComponent(existing)
        }
        var name = listing.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = listing.repo.name }
        return root.appendingPathComponent(listing.repo.owner).appendingPathComponent(name)
    }

    /// True if the theme's folder already holds at least one image.
    public nonisolated func isInstalled(_ listing: ThemeListing) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder(for: listing).path)) ?? []
        return files.contains { Self.imageExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
    }

    /// Lists the repo (one GitHub API call, cached per repo). Throws `.noWallpapers` if backgrounds/ has no images.
    public func inspect(_ listing: ThemeListing) async throws -> RemoteTheme {
        if let hit = cache[listing.repo] {
            return RemoteTheme(listing: listing, imagePaths: hit.imagePaths, colorsPath: hit.colorsPath)
        }
        let r = listing.repo
        let url = URL(string: "https://api.github.com/repos/\(r.owner)/\(r.name)/git/trees/HEAD?recursive=1")!
        let data = try await fetch(url)
        struct Tree: Decodable { struct Item: Decodable { let path: String; let type: String }; let tree: [Item] }
        guard let tree = try? JSONDecoder().decode(Tree.self, from: data) else { throw InstallError.http(200) }
        let blobs = tree.tree.filter { $0.type == "blob" }.map(\.path)
        let images = blobs.filter { path in
            let comps = path.split(separator: "/")
            return comps.count >= 2 && comps[0].lowercased() == "backgrounds"
                && Self.imageExtensions.contains((path as NSString).pathExtension.lowercased())
        }.sorted()
        guard !images.isEmpty else { throw InstallError.noWallpapers }
        let remote = RemoteTheme(listing: listing, imagePaths: images,
                                 colorsPath: blobs.first { $0.lowercased() == "colors.toml" })
        cache[r] = remote
        return remote
    }

    /// Downloads every image (keeping only real images), moves them into place, and writes themes.json.
    @discardableResult
    public func install(_ remote: RemoteTheme, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> URL {
        let listing = remote.listing
        return try await perform(repo: listing.repo, ref: "HEAD", paths: remote.imagePaths, colorsPath: remote.colorsPath,
                                 dest: folder(for: listing), slug: nil, progress: progress,
                                 store: { path, data, staging, _ in
            // A missing or non-image file is skipped.
            guard let data, Self.isImage(data) else { return nil }
            var name = (path as NSString).lastPathComponent
            if FileManager.default.fileExists(atPath: staging.appendingPathComponent(name).path) {
                name = path.split(separator: "/").dropFirst().joined(separator: "-")
            }
            try data.write(to: staging.appendingPathComponent(name))
            return .saved
        }, meta: { colors, _ in
            ThemeMeta(display: listing.name, light: colors.isLight,
                      colors: colors.colors.isEmpty ? nil : colors.colors,
                      repo: listing.repo.url, works: nil, discover: true,
                      marketplace: listing.page, about: listing.blurb)
        })
    }

    /// Downloads `theme.wallpaperPaths` at `theme.commit` (no api.github.com request) and records what it fetched.
    @discardableResult
    public func install(_ theme: CatalogTheme, progress: (@Sendable (Int, Int) -> Void)? = nil) async throws -> URL {
        let dest = folder(for: theme)
        return try await perform(repo: theme.repo, ref: theme.commit, paths: theme.wallpaperPaths, colorsPath: "colors.toml",
                                 dest: dest, slug: theme.slug, progress: progress,
                          store: { path, data, staging, records in
            guard let local = Self.localName(for: path, taken: Set(records.compactMap(\.local))) else { return nil }
            guard let data else { return .record(InstalledFile(path: path, sha: nil, local: nil)) }
            let sha = gitBlobSHA(data)
            guard Self.isImage(data) else { return .record(InstalledFile(path: path, sha: sha, local: nil)) }
            try data.write(to: staging.appendingPathComponent(local))
            return .recordSaved(InstalledFile(path: path, sha: sha, local: local))
        }, meta: { colors, records in
            ThemeMeta(display: theme.name, light: colors.isLight,
                      colors: colors.colors.isEmpty ? nil : colors.colors,
                      repo: theme.repo.url, works: nil, discover: true, marketplace: theme.page,
                      about: theme.description.isEmpty ? nil : theme.description,
                      slug: theme.slug, commit: theme.commit, files: records, folder: dest.lastPathComponent)
        })
    }

    public nonisolated func folder(for theme: CatalogTheme) -> URL { folder(for: theme.listing) }

    /// Local file name for a repo path: last component, never empty, hidden or containing "/" or ":".
    /// Nil for a path with a ".." component or no name. A name in `taken` gets "-2", "-3"... before its extension.
    public static func localName(for path: String, taken: Set<String>) -> String? {
        let comps = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !comps.contains(".."), var name = comps.last else { return nil }
        name = name.replacingOccurrences(of: ":", with: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        guard !name.isEmpty else { return nil }
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(name.lowercased()) else { return name }
        let ext = (name as NSString).pathExtension, stem = (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem)-\(n)" : "\(stem)-\(n).\(ext)"
            if !used.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }

    /// `https://raw.githubusercontent.com/<owner>/<repo>/<ref>/<path>`, owner, name, ref and every path component
    /// percent-encoded. Nil when any of them is empty (no URL for it can be made).
    public static func rawURL(_ repo: GitHubRepo, ref: String, path: String) -> URL? {
        let comps = [repo.owner, repo.name, ref] + path.split(separator: "/").map(String.init)
        guard !comps.contains(where: \.isEmpty) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/" + comps.map(encodeComponent).joined(separator: "/"))
    }

    private static func encodeComponent<S: StringProtocol>(_ s: S) -> String {
        String(s).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? String(s)
    }

    // MARK: - Internals

    /// What `store` decided about one downloaded path.
    enum Stored { case saved, record(InstalledFile), recordSaved(InstalledFile) }

    /// The shared install: checks that `dest` may be filled and themes.json can be read, downloads `paths` at `ref`
    /// into a staging folder (`store` keeps each file and may add a record; nil skips it), fetches the palette, checks
    /// again, moves the result to `dest` and writes themes.json, with no `await` between the last check and the write.
    /// A failed download stops the whole install, so a theme is never added with pictures silently missing.
    private func perform(repo: GitHubRepo, ref: String, paths: [String], colorsPath: String?, dest: URL, slug: String?,
                         progress: (@Sendable (Int, Int) -> Void)?,
                         store: (String, Data?, URL, [InstalledFile]) throws -> Stored?,
                         meta: (ThemeColors, [InstalledFile]) -> ThemeMeta) async throws -> URL {
        let source = repo.owner
        try checkDestination(dest, source: source, slug: slug)
        let fm = FileManager.default
        let staging = root.appendingPathComponent(".staging-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var saved = 0
        var records: [InstalledFile] = []
        for (i, path) in paths.enumerated() {
            try Task.checkCancellation()
            progress?(i, paths.count)
            var data: Data?
            // A path no URL can be made for is skipped like a missing file.
            do {
                guard let url = Self.rawURL(repo, ref: ref, path: path) else { throw InstallError.notFound }
                data = try await fetch(url)
            } catch InstallError.notFound { data = nil }
            catch { try Task.checkCancellation(); throw error }
            switch try store(path, data, staging, records) {
            case nil: break
            case .saved: saved += 1
            case .record(let f): records.append(f)
            case .recordSaved(let f): records.append(f); saved += 1
            }
        }
        progress?(paths.count, paths.count)
        guard saved > 0 else { throw InstallError.noWallpapers }

        var colors = ThemeColors(toml: "")
        if let cp = colorsPath, let url = Self.rawURL(repo, ref: ref, path: cp), let data = try? await fetch(url),
           let toml = String(data: data, encoding: .utf8) {
            colors = ThemeColors(toml: toml)
        }
        try Task.checkCancellation()

        // The library may have changed while downloading: check again, then move in and record with no `await`.
        try checkDestination(dest, source: source, slug: slug)
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        // An old folder holding anything (a re-add over its own recorded pictures, or hidden files) goes to the
        // Trash, so an edit or a note kept there can be got back. Only a folder with nothing but .DS_Store is removed.
        if fm.fileExists(atPath: dest.path) {
            let kept = try fm.contentsOfDirectory(atPath: dest.path).filter { $0 != ".DS_Store" }
            if kept.isEmpty { try fm.removeItem(at: dest) } else { try trasher.trash(dest) }
        }
        try fm.moveItem(at: staging, to: dest)
        try ThemesFile.upsert(root: root, source: source, folder: dest.lastPathComponent, meta: meta(colors, records))
        return dest
    }

    /// Throws unless the install may fill `dest`: themes.json must be missing or readable
    /// (`themesFileUnreadable`), and an existing `dest` may hold visible items only when its themes.json entry
    /// records `slug` and every visible item is a plain file that entry records (`alreadyInLibrary`).
    /// A folder with nothing visible in it may be used. Under bjarneo, whose entries are shared by every folder whose
    /// name normalizes the same, an existing entry must record `slug` and name this folder or none, and an existing
    /// folder's entry must name exactly this folder; otherwise the install would take over a hand-curated entry.
    private func checkDestination(_ dest: URL, source: String, slug: String?) throws {
        let all = try ThemesFile.readAll(root: root)
        let folder = dest.lastPathComponent
        let refuse = InstallError.alreadyInLibrary("\(source)/\(folder)")
        let entry = ThemesFile.entry(in: all, source: source, folder: folder)
        if source == "bjarneo", ThemesFile.rawEntry(in: all, source: source, folder: folder) != nil {
            guard let slug, let entry, entry.slug == slug, entry.folder == nil || entry.folder == folder else { throw refuse }
        }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dest.path, isDirectory: &isDir) else { return }
        guard isDir.boolValue else { throw refuse }
        let visible = try fm.contentsOfDirectory(atPath: dest.path).filter { !$0.hasPrefix(".") }
        guard !visible.isEmpty else { return }
        guard let slug, let entry, entry.slug == slug, source != "bjarneo" || entry.folder == folder else { throw refuse }
        let recorded = Set(entry.files?.compactMap(\.local) ?? [])
        for name in visible {
            let type = try? fm.attributesOfItem(atPath: dest.appendingPathComponent(name).path)[.type] as? FileAttributeType
            guard recorded.contains(name), type == .typeRegular else { throw refuse }
        }
    }

    private func fetch(_ url: URL) async throws -> Data { try await githubGET(http, url) }

    static func isImage(_ data: Data) -> Bool {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return false }
        return (props[kCGImagePropertyPixelWidth] as? Int ?? 0) > 0
    }
}

/// GET with GitHub's error handling: rate limits (with reset time), 404 and other statuses become `InstallError`s.
func githubGET(_ http: HTTPClient, _ url: URL) async throws -> Data {
        let data: Data, resp: HTTPURLResponse
        do { (data, resp) = try await http.get(url) } catch let e as InstallError { throw e } catch {
            throw InstallError.network(error.localizedDescription)
        }
        switch resp.statusCode {
        case 200..<300: return data
        case 403, 429:
            if resp.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" {
                let reset = resp.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Double.init)
                throw InstallError.rateLimited(resetsAt: reset.map { Date(timeIntervalSince1970: $0) })
            }
            throw InstallError.http(resp.statusCode)
        case 404: throw InstallError.notFound
        default: throw InstallError.http(resp.statusCode)
        }
}

/// Read-modify-write of `<root>/themes.json`, keeping every existing entry (and unknown keys).
public enum ThemesFile {
    /// The folder name recorded under `source` whose repo is `repo` (case-insensitive), if any.
    /// bjarneo entries are keyed by normalized name, so they can't be mapped back and are skipped.
    public static func folder(root: URL, source: String, repo: GitHubRepo) -> String? {
        guard source != "bjarneo",
              let data = try? Data(contentsOf: root.appendingPathComponent("themes.json")),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bySource = all[source] as? [String: Any] else { return nil }
        let want = repo.url.absoluteString.lowercased()
        return bySource.first { _, v in
            guard let r = (v as? [String: Any])?["repo"] as? String else { return false }
            return GitHubRepo.parse(r)?.url.absoluteString.lowercased() == want
        }?.key
    }

    /// The whole file: empty when it is missing. Throws `InstallError.themesFileUnreadable` when it exists but can't be
    /// read or isn't a JSON object, so a caller never mistakes a damaged file for an empty one and writes over it.
    public static func readAll(root: URL) throws -> [String: Any] {
        let url = root.appendingPathComponent("themes.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        guard let data = try? Data(contentsOf: url),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InstallError.themesFileUnreadable
        }
        return all
    }

    /// The entry `folder` reads under `source` in a file read by `readAll`, whatever its type; nil when there is none.
    static func rawEntry(in all: [String: Any], source: String, folder: String) -> Any? {
        (all[source] as? [String: Any])?[source == "bjarneo" ? normKey(folder) : folder]
    }

    /// The entry for `folder` under `source` in a file read by `readAll`, decoded; nil when missing or unreadable.
    static func entry(in all: [String: Any], source: String, folder: String) -> ThemeMeta? {
        guard let raw = rawEntry(in: all, source: source, folder: folder) as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: raw) else { return nil }
        return try? JSONDecoder().decode(ThemeMeta.self, from: data)
    }

    /// Writes `meta` as the entry for `folder`, keeping every other entry. Throws, writing nothing, when the file
    /// exists but can't be read, or when the source's value isn't an object.
    public static func upsert(root: URL, source: String, folder: String, meta: ThemeMeta) throws {
        let url = root.appendingPathComponent("themes.json")
        var all = try readAll(root: root)
        if all[source] != nil && !(all[source] is [String: Any]) { throw InstallError.themesFileUnreadable }
        var bySource = all[source] as? [String: Any] ?? [:]
        let key = source == "bjarneo" ? normKey(folder) : folder
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(meta))
        bySource[key] = encoded
        all[source] = bySource
        let data = try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }

    /// Changes one theme's entry in place: decodes it as `ThemeMeta`, applies `change`, and writes back only the
    /// keys `ThemeMeta` encodes, so other entries and keys `ThemeMeta` doesn't model are kept.
    /// Throws `UpdateError.themeMissing` (writing nothing) when themes.json or the entry is missing or unreadable, or,
    /// under bjarneo, when the entry's records belong to another folder (see `ThemeMeta.folder`).
    public static func update(root: URL, source: String, folder: String, _ change: (inout ThemeMeta) -> Void) throws {
        let url = root.appendingPathComponent("themes.json")
        let key = source == "bjarneo" ? normKey(folder) : folder
        guard let raw = try? Data(contentsOf: url),
              var all = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              var bySource = all[source] as? [String: Any],
              var entry = bySource[key] as? [String: Any],
              source != "bjarneo" || entry["folder"] as? String == folder,
              let before = try? JSONDecoder().decode(ThemeMeta.self, from: JSONSerialization.data(withJSONObject: entry))
        else { throw UpdateError.themeMissing }
        var after = before
        change(&after)
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(before)) as? [String: Any] ?? [:]
        let new = try JSONSerialization.jsonObject(with: JSONEncoder().encode(after)) as? [String: Any] ?? [:]
        for k in old.keys where new[k] == nil { entry.removeValue(forKey: k) }
        for (k, v) in new { entry[k] = v }
        bySource[key] = entry
        all[source] = bySource
        let data = try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }
}

/// One wallpaper the catalog listed when the theme was added or updated.
public struct InstalledFile: Codable, Equatable, Hashable, Sendable {
    public var path: String        // "backgrounds/BG1.jpeg"
    public var sha: String?        // git blob hash; nil when never downloaded
    public var local: String?      // file name in the theme folder; nil = not kept
    public var adopted: Bool?      // true = on disk before records existed; never trashed

    public init(path: String, sha: String?, local: String?, adopted: Bool? = nil) {
        self.path = path; self.sha = sha; self.local = local; self.adopted = adopted
    }
}

/// SHA-1 of "blob <count>\0" + data, lowercase hex: git's object id for a file.
public func gitBlobSHA(_ data: Data) -> String {
    var h = Insecure.SHA1()
    h.update(data: Data("blob \(data.count)\0".utf8))
    h.update(data: data)
    return h.finalize().map { String(format: "%02x", $0) }.joined()
}
