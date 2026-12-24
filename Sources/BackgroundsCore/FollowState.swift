import Foundation

/// Themes the user saved for later in Discover, and the artists they follow. A bookmark whose theme leaves the catalog is kept, just not shown.
public struct FollowState: Codable, Equatable, Sendable {
    /// Catalog slugs.
    public var bookmarks: Set<String> = []
    /// Lowercased author logins.
    public var follows: Set<String> = []
    /// Every slug the user has been shown; nil until the first catalog load.
    public var known: Set<String>? = nil
    /// Slugs a release alert has already covered.
    public var announced: Set<String> = []
    public var alerts = false

    public init() {}

    enum CodingKeys: String, CodingKey { case bookmarks, follows, known, announced, alerts }

    /// Tolerates state saved by older or newer versions (missing keys keep their defaults).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookmarks = try c.decodeIfPresent(Set<String>.self, forKey: .bookmarks) ?? []
        follows = try c.decodeIfPresent(Set<String>.self, forKey: .follows) ?? []
        known = try c.decodeIfPresent(Set<String>.self, forKey: .known)
        announced = try c.decodeIfPresent(Set<String>.self, forKey: .announced) ?? []
        alerts = try c.decodeIfPresent(Bool.self, forKey: .alerts) ?? false
    }

    public mutating func toggleBookmark(_ slug: String) {
        if bookmarks.contains(slug) { bookmarks.remove(slug) } else { bookmarks.insert(slug) }
    }

    public func isFollowing(_ login: String) -> Bool { follows.contains(login.lowercased()) }

    /// Marks the artist's current slugs known (so nothing already listed counts as new), then follows.
    /// Other artists' unseen new themes are left alone; with no catalog load recorded yet, every slug becomes known.
    public mutating func follow(_ login: String, catalog: Catalog) {
        noteLoad(catalog)
        markSeen(catalog.themes(by: login).map(\.slug))
        follows.insert(login.lowercased())
    }

    /// Unfollows; turns `alerts` off when no follows remain.
    public mutating func unfollow(_ login: String) {
        follows.remove(login.lowercased())
        if follows.isEmpty { alerts = false }
    }

    /// Call on every catalog load: the first one fills `known` with every slug.
    public mutating func noteLoad(_ catalog: Catalog) {
        if known == nil { known = Set(catalog.themes.map(\.slug)) }
    }

    /// Themes by followed artists that are not known, newest first.
    public func newFromFollowed(_ catalog: Catalog) -> [CatalogTheme] {
        guard let known else { return [] }
        return catalog.themes
            .filter { follows.contains($0.author.lowercased()) && !known.contains($0.slug) }
            .sorted {
                let (a, b) = ($0.added ?? .distantPast, $1.added ?? .distantPast)
                return a != b ? a > b : $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    /// Adds slugs to `known` (the user has looked at them).
    public mutating func markSeen(_ slugs: some Sequence<String>) {
        known = (known ?? []).union(slugs)
    }

    /// New-from-followed themes not yet announced; marks them announced. Does not check `alerts`.
    public mutating func takeUnannounced(_ catalog: Catalog) -> [CatalogTheme] {
        let fresh = newFromFollowed(catalog).filter { !announced.contains($0.slug) }
        announced.formUnion(fresh.map(\.slug))
        return fresh
    }

    /// A release-alert check's first step: on a successful load, notes it and returns the new-from-followed themes
    /// not announced yet. Nothing is marked announced here; see `recordPost`. A failed load (even one that fell
    /// back to the cached copy) returns nil and changes nothing.
    public mutating func alertCandidates(from load: CatalogLoad) -> [CatalogTheme]? {
        guard load.error == nil, let catalog = load.catalog else { return nil }
        noteLoad(catalog)
        return newFromFollowed(catalog).filter { !announced.contains($0.slug) }
    }

    /// After posting the notification for `themes`: announced only if it was posted, so a failed post offers them
    /// again at the next check.
    public mutating func recordPost(_ themes: [CatalogTheme], posted: Bool) {
        guard posted else { return }
        announced.formUnion(themes.map(\.slug))
    }

    /// "New theme from A", "2 new themes from A", "3 new themes from A and B", "4 new themes from A and 2 others".
    public static func alertText(for themes: [CatalogTheme]) -> String {
        guard !themes.isEmpty else { return "" }
        var names: [String] = []
        for t in themes where !names.contains(where: { $0.caseInsensitiveCompare(t.author) == .orderedSame }) {
            names.append(t.author)
        }
        let who: String
        switch names.count {
        case 0, 1: who = names.first ?? ""
        case 2: who = "\(names[0]) and \(names[1])"
        default: who = "\(names[0]) and \(names.count - 1) others"
        }
        return themes.count == 1 ? "New theme from \(who)" : "\(themes.count) new themes from \(who)"
    }
}

/// The new-from-followed themes the Following view has shown since it was opened. They are marked seen when the
/// user leaves it (turns the filter off, switches to the Library or closes the window), not as the grid scrolls.
public struct FollowingVisit: Equatable, Sendable {
    public private(set) var shown: Set<String> = []

    public init() {}

    /// Notes which of `visible` (the grid as the Following view shows it) are in `new`.
    public mutating func record(visible: [CatalogTheme], new: Set<String>) {
        guard !new.isEmpty else { return }
        shown.formUnion(visible.lazy.map(\.slug).filter(new.contains))
    }

    /// Ends the visit: the slugs to mark seen. The next visit starts empty.
    public mutating func end() -> Set<String> {
        defer { shown = [] }
        return shown
    }
}

/// When release alerts check the marketplace again.
public enum ReleaseSchedule {
    public static let interval: TimeInterval = 21600
    public static let retryAfterFailure: TimeInterval = 3600

    public static func nextDelay(succeeded: Bool) -> TimeInterval { succeeded ? interval : retryAfterFailure }
}
