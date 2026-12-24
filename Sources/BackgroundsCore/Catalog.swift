import Foundation

/// How many times a theme has been installed through the marketplace.
public struct InstallMetrics: Codable, Equatable, Sendable { public let total: Int, week: Int, month: Int }

/// One theme from the marketplace's JSON catalog.
public struct CatalogTheme: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { slug }
    public let slug: String, name: String
    public let repo: GitHubRepo
    public let author: String
    public let description: String
    public let license: String?
    public let isLight: Bool
    public let hue: String
    public let accent: String?, background: String?, foreground: String?
    public let palette: [String]
    public let wallpaperPaths: [String]
    public let hasVideo: Bool
    public let totalBytes: Int
    public let commit: String
    public let thumb: URL?, preview: URL?
    public let placeholder: String?
    public let stars: Int
    public let added: Date?, pushed: Date?
    public let tags: [String]
    public let featured: Bool

    public var page: URL { URL(string: "https://themes.omarchy.org/themes/\(slug)")! }
    public var listing: ThemeListing { ThemeListing(repo: repo, name: name, author: author, page: page, blurb: description) }
    /// The theme's wallpapers at the catalog commit, for showing before it is added.
    public var wallpapers: [CatalogWallpaper] { CatalogWallpaper.list(repo: repo, commit: commit, paths: wallpaperPaths) }
}

/// One wallpaper of a catalog theme: its repo path, a local file name unique within the theme, and its raw URL.
public struct CatalogWallpaper: Equatable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let url: URL

    /// Names come from `ThemeInstaller.localName`, so they match what an install saves; unusable paths are dropped.
    public static func list(repo: GitHubRepo, commit: String, paths: [String]) -> [CatalogWallpaper] {
        var taken: Set<String> = []
        return paths.compactMap { path in
            guard let name = ThemeInstaller.localName(for: path, taken: taken),
                  let url = ThemeInstaller.rawURL(repo, ref: commit, path: path) else { return nil }
            taken.insert(name)
            return CatalogWallpaper(path: path, name: name, url: url)
        }
    }
}

public enum CatalogError: Error, Equatable, Sendable { case unsupportedSchema(Int), invalid, network(String) }

public struct Catalog: Equatable, Sendable {
    public let generatedAt: Date?
    /// Visible themes only: not archived, and with at least one still wallpaper.
    public let themes: [CatalogTheme]

    public static let supportedSchema = 1

    /// Throws `.invalid` when the theme list is missing or not a list, or lists themes of which none can be shown
    /// (a format change that kept the schema number), so a good cached copy is never replaced by an empty one.
    /// One unreadable entry is dropped; one unreadable optional field is ignored.
    public static func parse(_ data: Data) throws -> Catalog {
        guard let root = try? JSONDecoder().decode(Root.self, from: data) else { throw CatalogError.invalid }
        guard root.schemaVersion == supportedSchema else { throw CatalogError.unsupportedSchema(root.schemaVersion) }
        guard let list = root.themes else { throw CatalogError.invalid }
        var seen: Set<String> = []
        // A slug is a theme's identity (grid ids, bookmarks, cache keys): the first entry with it wins.
        let themes = list.compactMap { $0.entry?.theme }.filter { !$0.archived && !$0.theme.wallpaperPaths.isEmpty }
            .filter { seen.insert($0.theme.slug).inserted }
        if !list.isEmpty && themes.isEmpty { throw CatalogError.invalid }
        return Catalog(generatedAt: root.generatedAt.flatMap(parseDate), themes: themes.map(\.theme))
    }

    public static func parseMetrics(_ data: Data) -> [String: InstallMetrics] {
        struct Doc: Decodable { let themes: [String: InstallMetrics] }
        return (try? JSONDecoder().decode(Doc.self, from: data))?.themes ?? [:]
    }

    public func theme(slug: String) -> CatalogTheme? { themes.first { $0.slug == slug } }

    /// The visible theme from `repo`, compared without case.
    public func theme(repo: GitHubRepo) -> CatalogTheme? {
        themes.first {
            $0.repo.owner.caseInsensitiveCompare(repo.owner) == .orderedSame
                && $0.repo.name.caseInsensitiveCompare(repo.name) == .orderedSame
        }
    }

    public func themes(by author: String) -> [CatalogTheme] {
        themes.filter { $0.author.caseInsensitiveCompare(author) == .orderedSame }
    }

    // MARK: Decoding

    private static func parseDate(_ s: String) -> Date? {
        if let d = try? Date(s, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) { return d }
        if let d = try? Date(s, strategy: .iso8601) { return d }
        return try? Date(s, strategy: .iso8601.year().month().day())
    }

    private static func isWallpaper(_ path: String) -> Bool {
        path.wholeMatch(of: /backgrounds\/[^\/]+\.(jpg|jpeg|png|webp)/.ignoresCase()) != nil
    }

    /// Preview images are fetched only over https.
    private static func https(_ s: String?) -> URL? {
        guard let url = s.flatMap(URL.init(string:)), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    private static func hex(_ s: String?) -> String? {
        guard let s = s?.lowercased(), s.wholeMatch(of: /#[0-9a-f]{6}/) != nil else { return nil }
        return s
    }

    private struct Root: Decodable {
        let schemaVersion: Int
        let generatedAt: String?
        /// Nil when missing or not a list.
        let themes: [Lenient]?
        enum CodingKeys: String, CodingKey { case schemaVersion = "schema_version", generatedAt = "generated_at", themes }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
            generatedAt = c.lenient(String.self, .generatedAt)
            // Unsupported schemas may not have a decodable theme list; `parse` reports the schema first.
            themes = try? c.decode([Lenient].self, forKey: .themes)
        }
    }

    /// Wraps one element so a malformed entry becomes nil instead of failing the whole list.
    private struct Lenient: Decodable {
        let entry: Entry?
        init(from decoder: Decoder) throws { entry = try? Entry(from: decoder) }
    }

    /// One catalog entry. The four required fields must decode; every optional one is read leniently, so a field
    /// that changes type upstream is treated as missing instead of dropping the theme.
    private struct Entry: Decodable {
        struct Author: Decodable {
            let login: String?
            init(from decoder: Decoder) throws { login = try decoder.container(keyedBy: AnyKey.self).lenient(String.self, AnyKey("login")) }
        }
        struct Backgrounds: Decodable {
            let has_video: Bool?, total_bytes: Int?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyKey.self)
                has_video = c.lenient(Bool.self, AnyKey("has_video"))
                total_bytes = c.lenient(Int.self, AnyKey("total_bytes"))
            }
        }
        struct Preview: Decodable {
            let src: String?, thumb: String?, placeholder: String?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyKey.self)
                src = c.lenient(String.self, AnyKey("src"))
                thumb = c.lenient(String.self, AnyKey("thumb"))
                placeholder = c.lenient(String.self, AnyKey("placeholder"))
            }
        }

        let slug: String, name: String, repo: String, commit: String
        let author: Author?
        let description: String?, license: String?, mode: String?, hue: String?
        let colors: [String: String]?
        let installed_files: [String]?
        let backgrounds: Backgrounds?
        let preview: Preview?
        let pushed_at: String?, added_at: String?
        let stars: Int?
        let tags: [String]?
        let featured: Bool?
        let archived: Bool?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            slug = try c.decode(String.self, forKey: AnyKey("slug"))
            name = try c.decode(String.self, forKey: AnyKey("name"))
            repo = try c.decode(String.self, forKey: AnyKey("repo"))
            commit = try c.decode(String.self, forKey: AnyKey("commit"))
            author = c.lenient(Author.self, AnyKey("author"))
            description = c.lenient(String.self, AnyKey("description"))
            license = c.lenient(String.self, AnyKey("license"))
            mode = c.lenient(String.self, AnyKey("mode"))
            hue = c.lenient(String.self, AnyKey("hue"))
            colors = c.lenient([String: String].self, AnyKey("colors"))
            installed_files = c.lenient([String].self, AnyKey("installed_files"))
            backgrounds = c.lenient(Backgrounds.self, AnyKey("backgrounds"))
            preview = c.lenient(Preview.self, AnyKey("preview"))
            pushed_at = c.lenient(String.self, AnyKey("pushed_at"))
            added_at = c.lenient(String.self, AnyKey("added_at"))
            stars = c.lenient(Int.self, AnyKey("stars"))
            tags = c.lenient([String].self, AnyKey("tags"))
            featured = c.lenient(Bool.self, AnyKey("featured"))
            archived = c.lenient(Bool.self, AnyKey("archived"))
        }

        /// Nil, dropping the entry, unless the repo parses (see `GitHubRepo.parse`), the commit is a full git id
        /// (it goes into download URLs) and the slug is a plain name (it goes into cache file names and page URLs).
        var theme: (theme: CatalogTheme, archived: Bool)? {
            guard let gh = GitHubRepo.parse(repo), ThemeUpdates.isValidCommit(commit),
                  slug.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil, slug != ".", slug != ".." else { return nil }
            let paths = (installed_files ?? []).filter(Catalog.isWallpaper).sorted()
            let c = colors ?? [:]
            var palette: [String] = []
            for key in ["accent", "background", "foreground", "red", "green", "yellow", "blue", "magenta", "cyan"] {
                if let h = Catalog.hex(c[key]), !palette.contains(h) { palette.append(h) }
            }
            var added: Date?
            if let a = added_at { added = try? Date(a, strategy: .iso8601.year().month().day()) }
            let t = CatalogTheme(
                slug: slug, name: name, repo: gh,
                author: author?.login ?? gh.owner,
                description: description ?? "", license: license,
                isLight: mode == "light", hue: hue ?? "",
                accent: Catalog.hex(c["accent"]), background: Catalog.hex(c["background"]), foreground: Catalog.hex(c["foreground"]),
                palette: palette, wallpaperPaths: paths,
                hasVideo: backgrounds?.has_video ?? false, totalBytes: backgrounds?.total_bytes ?? 0,
                commit: commit,
                thumb: Catalog.https(preview?.thumb), preview: Catalog.https(preview?.src),
                placeholder: preview?.placeholder,
                stars: stars ?? 0, added: added, pushed: pushed_at.flatMap(Catalog.parseDate),
                tags: tags ?? [], featured: featured ?? false)
            return (t, archived ?? false)
        }
    }
}

/// A coding key made from any string.
private struct AnyKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

private extension KeyedDecodingContainer {
    /// The value, or nil when it is missing, null or of another type.
    func lenient<T: Decodable>(_ type: T.Type, _ key: K) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
