import Foundation
import ImageIO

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

    public var message: String {
        switch self {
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
    private var cache: [GitHubRepo: RemoteTheme] = [:]

    public init(root: URL, http: HTTPClient = URLSessionHTTPClient()) {
        self.root = root
        self.http = http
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
        let fm = FileManager.default
        let staging = root.appendingPathComponent(".staging-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var saved = 0
        for (i, path) in remote.imagePaths.enumerated() {
            try Task.checkCancellation()
            progress?(i, remote.imagePaths.count)
            // A missing or non-image file is skipped; a failed download stops the whole install,
            // so a theme is never added with pictures silently missing.
            let data: Data
            do { data = try await fetch(rawURL(remote.listing.repo, path)) }
            catch InstallError.notFound { continue }
            catch { try Task.checkCancellation(); throw error }
            guard Self.isImage(data) else { continue }
            var name = (path as NSString).lastPathComponent
            if fm.fileExists(atPath: staging.appendingPathComponent(name).path) {
                name = path.split(separator: "/").dropFirst().joined(separator: "-")
            }
            try data.write(to: staging.appendingPathComponent(name))
            saved += 1
        }
        progress?(remote.imagePaths.count, remote.imagePaths.count)
        guard saved > 0 else { throw InstallError.noWallpapers }
        try Task.checkCancellation()

        let dest = folder(for: remote.listing)
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: staging, to: dest)

        var colors = ThemeColors(toml: "")
        if let cp = remote.colorsPath, let data = try? await fetch(rawURL(remote.listing.repo, cp)),
           let toml = String(data: data, encoding: .utf8) {
            colors = ThemeColors(toml: toml)
        }
        try ThemesFile.upsert(root: root, source: remote.listing.repo.owner, folder: dest.lastPathComponent,
                              meta: ThemeMeta(display: remote.listing.name, light: colors.isLight,
                                              colors: colors.colors.isEmpty ? nil : colors.colors,
                                              repo: remote.listing.repo.url, works: nil, discover: true,
                                              marketplace: remote.listing.page, about: remote.listing.blurb))
        return dest
    }

    // MARK: - Internals

    private func rawURL(_ r: GitHubRepo, _ path: String) -> URL {
        let encoded = path.split(separator: "/").map {
            String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? String($0)
        }.joined(separator: "/")
        return URL(string: "https://raw.githubusercontent.com/\(r.owner)/\(r.name)/HEAD/\(encoded)")!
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

    public static func upsert(root: URL, source: String, folder: String, meta: ThemeMeta) throws {
        let url = root.appendingPathComponent("themes.json")
        var all = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        var bySource = all[source] as? [String: Any] ?? [:]
        let key = source == "bjarneo" ? normKey(folder) : folder
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(meta))
        bySource[key] = encoded
        all[source] = bySource
        let data = try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: .atomic)
    }
}
