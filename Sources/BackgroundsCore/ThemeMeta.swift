import Foundation

/// Per-theme metadata extracted from the HTML gallery into themes.json.
public struct ThemeMeta: Codable, Sendable, Equatable {
    public var display: String?
    public var light: Bool?
    public var colors: [String]?
    public var repo: URL?
    public var works: [String: String]?
    /// True for themes added through Discover.
    public var discover: Bool?
    /// The theme's page on themes.omarchy.org, if added from there.
    public var marketplace: URL?
    /// One-line description (from the marketplace).
    public var about: String?
    /// Catalog slug, commit and wallpapers recorded when installed from the catalog.
    public var slug: String?
    public var commit: String?
    public var files: [InstalledFile]?
    /// The exact folder name `slug`, `commit` and `files` belong to. Under bjarneo, where every folder whose name
    /// normalizes the same shares one entry, those records count only for this folder.
    public var folder: String?

    public init(display: String?, light: Bool?, colors: [String]?, repo: URL?, works: [String: String]?,
                discover: Bool? = nil, marketplace: URL? = nil, about: String? = nil,
                slug: String? = nil, commit: String? = nil, files: [InstalledFile]? = nil, folder: String? = nil) {
        self.folder = folder
        self.slug = slug
        self.commit = commit
        self.files = files
        self.discover = discover
        self.marketplace = marketplace
        self.about = about
        self.display = display
        self.light = light
        self.colors = colors
        self.repo = repo
        self.works = works
    }
}

/// themes.json: `{source: {key: ThemeMeta}}`. bjarneo is keyed by `normKey(theme)`, others by folder name.
public struct MetaIndex: Sendable {
    private let bySource: [String: [String: ThemeMeta]]

    /// Throws only when the file isn't a JSON object. An entry (or a whole source) that can't be read is left out
    /// on its own, so one typo doesn't blank every theme's metadata.
    public init(data: Data) throws {
        struct Entry: Decodable {
            let meta: ThemeMeta?
            init(from decoder: Decoder) throws { meta = try? ThemeMeta(from: decoder) }
        }
        struct Source: Decodable {
            let entries: [String: Entry]?
            init(from decoder: Decoder) throws { entries = try? [String: Entry](from: decoder) }
        }
        bySource = try JSONDecoder().decode([String: Source].self, from: data)
            .compactMapValues { $0.entries?.compactMapValues(\.meta) }
    }

    private init() { bySource = [:] }

    /// Loads the index, or an empty one if the file is missing or not a JSON object.
    public static func load(from url: URL) -> MetaIndex {
        guard let data = try? Data(contentsOf: url), let idx = try? MetaIndex(data: data) else { return MetaIndex() }
        return idx
    }

    public func meta(source: String, folder: String) -> ThemeMeta? {
        let key = source == "bjarneo" ? normKey(folder) : folder
        return bySource[source]?[key]
    }
}
