import Foundation

public enum Tone: String, CaseIterable, Codable, Sendable { case all, dark, light }

public enum ThemeSort: String, CaseIterable, Codable, Sendable {
    case recent, name, wallpapers, author

    public var label: String {
        switch self {
        case .recent: "Recently Added"
        case .name: "Name"
        case .wallpapers: "Most Wallpapers"
        case .author: "Author"
        }
    }
}

/// How the gallery is sorted and filtered. Search text is passed separately (it isn't remembered).
public struct BrowseOptions: Codable, Equatable, Sendable {
    public var sort: ThemeSort = .recent
    /// Empty = every author.
    public var sources: Set<String> = []
    public var tone: Tone = .all
    public var favoritesOnly = false
    public var inRotationOnly = false
    public var discoverOnly = false

    public init() {}

    public var activeFilterCount: Int {
        (sources.isEmpty ? 0 : 1) + (tone == .all ? 0 : 1) + (favoritesOnly ? 1 : 0)
            + (inRotationOnly ? 1 : 0) + (discoverOnly ? 1 : 0)
    }

    public mutating func clearFilters() {
        let s = sort
        self = BrowseOptions()
        sort = s
    }

    public func apply(to themes: [Theme], query: String = "", favorites: Set<String> = [],
                      selected: Set<String> = []) -> [Theme] {
        let q = normKey(query)
        let kept = themes.filter { t in
            (sources.isEmpty || sources.contains(t.source))
                && (tone == .all || (tone == .light) == t.isLight)
                && (!favoritesOnly || favorites.contains(t.key))
                && (!inRotationOnly || selected.contains(t.key))
                && (!discoverOnly || t.fromDiscover)
                && (q.isEmpty || normKey("\(t.folder) \(t.name) \(t.source) \(t.wallpapers.map(\.title).joined(separator: " "))").contains(q))
        }
        func byName(_ a: Theme, _ b: Theme) -> Bool { a.name.localizedStandardCompare(b.name) == .orderedAscending }
        switch sort {
        case .recent: return kept.sorted { $0.added != $1.added ? $0.added > $1.added : byName($0, $1) }
        case .name: return kept.sorted(by: byName)
        case .wallpapers:
            return kept.sorted { $0.wallpapers.count != $1.wallpapers.count ? $0.wallpapers.count > $1.wallpapers.count : byName($0, $1) }
        case .author:
            return kept.sorted {
                let c = $0.source.localizedCaseInsensitiveCompare($1.source)
                return c != .orderedSame ? c == .orderedAscending : byName($0, $1)
            }
        }
    }
}
