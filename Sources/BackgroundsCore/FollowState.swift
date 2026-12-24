import Foundation

/// Themes the user saved for later in Discover. A bookmark whose theme leaves the catalog is kept, just not shown.
public struct FollowState: Codable, Equatable, Sendable {
    /// Catalog slugs.
    public var bookmarks: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey { case bookmarks }

    /// Tolerates state saved by older or newer versions (missing keys keep their defaults).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookmarks = try c.decodeIfPresent(Set<String>.self, forKey: .bookmarks) ?? []
    }

    public mutating func toggleBookmark(_ slug: String) {
        if bookmarks.contains(slug) { bookmarks.remove(slug) } else { bookmarks.insert(slug) }
    }
}
