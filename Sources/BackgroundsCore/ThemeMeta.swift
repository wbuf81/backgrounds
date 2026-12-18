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

    public init(display: String?, light: Bool?, colors: [String]?, repo: URL?, works: [String: String]?,
                discover: Bool? = nil, marketplace: URL? = nil, about: String? = nil) {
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

    public init(data: Data) throws {
        bySource = try JSONDecoder().decode([String: [String: ThemeMeta]].self, from: data)
    }

    private init() { bySource = [:] }

    /// Loads the index, or an empty one if the file is missing or invalid.
    public static func load(from url: URL) -> MetaIndex {
        guard let data = try? Data(contentsOf: url), let idx = try? MetaIndex(data: data) else { return MetaIndex() }
        return idx
    }

    public func meta(source: String, folder: String) -> ThemeMeta? {
        let key = source == "bjarneo" ? normKey(folder) : folder
        return bySource[source]?[key]
    }
}
