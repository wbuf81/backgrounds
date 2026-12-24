import Foundation

public enum DiscoverSort: String, CaseIterable, Codable, Sendable {
    case trending, installs, stars, newest, updated, wallpapers, name

    public var label: String {
        switch self {
        case .trending: "Trending"
        case .installs: "Most Installed"
        case .stars: "Most Stars"
        case .newest: "Newest"
        case .updated: "Recently Updated"
        case .wallpapers: "Most Wallpapers"
        case .name: "Name"
        }
    }

    /// Sorts that need install counts from the marketplace.
    public var needsMetrics: Bool { self == .trending || self == .installs }

    /// The sorts worth offering: the install-count sorts only once there are install counts.
    public static func offered(hasMetrics: Bool) -> [DiscoverSort] {
        hasMetrics ? allCases : allCases.filter { !$0.needsMetrics }
    }
}

public enum LibraryPresence: String, Codable, Sendable { case any, inLibrary, notInLibrary }

/// What Discover knows about the user's library and the marketplace, used to filter and sort.
public struct DiscoverContext: Sendable {
    /// Slugs of themes already in the library.
    public var inLibrary: Set<String> = []
    /// Slugs of library themes with an update available.
    public var updates: Set<String> = []
    public var bookmarks: Set<String> = []
    /// Lowercased author logins.
    public var following: Set<String> = []
    public var metrics: [String: InstallMetrics] = [:]
    public var now: Date = Date()

    public init() {}
}

/// How Discover is sorted and filtered. Search text is passed separately (it isn't remembered).
public struct DiscoverOptions: Codable, Equatable, Sendable {
    public var sort: DiscoverSort = .trending
    public var tone: Tone = .all
    /// Empty = any hue.
    public var hue: String = ""
    public var featuredOnly = false
    public var newOnly = false
    public var updatesOnly = false
    public var bookmarkedOnly = false
    public var followingOnly = false
    public var presence: LibraryPresence = .any

    public init() {}

    enum CodingKeys: String, CodingKey {
        case sort, tone, hue, featuredOnly, newOnly, updatesOnly, bookmarkedOnly, followingOnly, presence
    }

    /// Tolerates settings saved by older versions (missing keys keep their defaults).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sort = try c.decodeIfPresent(DiscoverSort.self, forKey: .sort) ?? .trending
        tone = try c.decodeIfPresent(Tone.self, forKey: .tone) ?? .all
        hue = try c.decodeIfPresent(String.self, forKey: .hue) ?? ""
        featuredOnly = try c.decodeIfPresent(Bool.self, forKey: .featuredOnly) ?? false
        newOnly = try c.decodeIfPresent(Bool.self, forKey: .newOnly) ?? false
        updatesOnly = try c.decodeIfPresent(Bool.self, forKey: .updatesOnly) ?? false
        bookmarkedOnly = try c.decodeIfPresent(Bool.self, forKey: .bookmarkedOnly) ?? false
        followingOnly = try c.decodeIfPresent(Bool.self, forKey: .followingOnly) ?? false
        presence = try c.decodeIfPresent(LibraryPresence.self, forKey: .presence) ?? .any
    }

    public var activeFilterCount: Int {
        (tone == .all ? 0 : 1) + (hue.isEmpty ? 0 : 1) + (featuredOnly ? 1 : 0) + (newOnly ? 1 : 0)
            + (updatesOnly ? 1 : 0) + (bookmarkedOnly ? 1 : 0) + (followingOnly ? 1 : 0)
            + (presence == .any ? 0 : 1)
    }

    public mutating func clearFilters() {
        let s = sort
        self = DiscoverOptions()
        sort = s
    }

    /// The sort actually used: `.stars` when `sort` needs install counts and there are none yet.
    public func effectiveSort(metrics: [String: InstallMetrics]) -> DiscoverSort {
        sort.needsMetrics && metrics.isEmpty ? .stars : sort
    }

    static let newWindow: TimeInterval = 14 * 86_400

    public func apply(to themes: [CatalogTheme], query: String = "", context: DiscoverContext = .init()) -> [CatalogTheme] {
        let allWords = Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        // The first color word ranks by look; the rest (including any further colors) are dropped as text.
        let colors = allWords.compactMap(ColorSearch.hex)
        let words = allWords.filter { ColorSearch.hex($0) == nil }
        let wantedColor = colors.first
        let cutoff = context.now.addingTimeInterval(-Self.newWindow)
        let wantedHue = hue.lowercased()
        let kept = themes.filter { t in
            (tone == .all || (tone == .light) == t.isLight)
                && (wantedHue.isEmpty || t.hue.lowercased() == wantedHue)
                && (!featuredOnly || t.featured)
                && (!newOnly || t.added.map { $0 >= cutoff } == true)
                && (!updatesOnly || context.updates.contains(t.slug))
                && (!bookmarkedOnly || context.bookmarks.contains(t.slug))
                && (!followingOnly || context.following.contains(t.author.lowercased()))
                && (presence == .any || (presence == .inLibrary) == context.inLibrary.contains(t.slug))
                && Self.matches(t, words: words)
        }

        func byName(_ a: CatalogTheme, _ b: CatalogTheme) -> Bool {
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        /// Descending by `key`, then by name.
        func sorted<K: Comparable>(_ key: (CatalogTheme) -> K) -> [CatalogTheme] {
            kept.sorted { key($0) != key($1) ? key($0) > key($1) : byName($0, $1) }
        }
        /// Descending by date with undated themes last, then by name.
        func sortedByDate(_ key: (CatalogTheme) -> Date?) -> [CatalogTheme] {
            kept.sorted {
                switch (key($0), key($1)) {
                case let (a?, b?) where a != b: return a > b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return byName($0, $1)
                }
            }
        }

        if let wantedColor {
            // Nearest first; themes without an accent, or too far from it, are dropped.
            let near: [(CatalogTheme, Double)] = kept.compactMap { t in
                guard let accent = t.accent, let d = ColorSearch.distance(wantedColor, accent), d <= ColorSearch.cutoff
                else { return nil }
                return (t, d)
            }
            return near.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : byName($0.0, $1.0) }.map(\.0)
        }

        let metrics = context.metrics
        switch effectiveSort(metrics: metrics) {
        case .trending:
            func week(_ t: CatalogTheme) -> Int { metrics[t.slug]?.week ?? 0 }
            return kept.sorted {
                if week($0) != week($1) { return week($0) > week($1) }
                return $0.stars != $1.stars ? $0.stars > $1.stars : byName($0, $1)
            }
        case .installs: return sorted { metrics[$0.slug]?.total ?? 0 }
        case .stars: return sorted(\.stars)
        case .newest: return sortedByDate(\.added)
        case .updated: return sortedByDate(\.pushed)
        case .wallpapers: return sorted { $0.wallpaperPaths.count }
        case .name: return kept.sorted(by: byName)
        }
    }

    /// Lowercased with accents removed; spaces are kept so words can be split.
    private static func fold(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }

    private static func matches(_ t: CatalogTheme, words: [String]) -> Bool {
        guard !words.isEmpty else { return true }
        let haystack = fold(([t.name, t.slug, t.author, t.description, t.hue] + t.tags).joined(separator: " "))
        // A color name matches the theme's hue as well as appearing in its text.
        return words.allSatisfy { word in
            haystack.contains(word) || ColorSearch.hue(word).map { $0 == t.hue.lowercased() } == true
        }
    }
}
