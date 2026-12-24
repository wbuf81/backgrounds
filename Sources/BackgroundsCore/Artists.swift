import Foundation

/// Everyone with a theme in the marketplace catalog, and who the user might want to follow.
public struct Artist: Identifiable, Equatable, Sendable {
    /// The author as the catalog spells it.
    public let login: String
    /// Their themes, newest first (undated last), then by name.
    public let themes: [CatalogTheme]
    /// Marketplace installs across their themes.
    public let installs: Int
    /// Stars across their repos (a repo holding several themes counts once).
    public let stars: Int
    public let wallpapers: Int
    /// When their newest theme was added to the marketplace.
    public let latest: Date?

    public var id: String { login.lowercased() }
    /// The GitHub account their themes live under, for the avatar and profile.
    public var account: String { themes.first?.repo.owner ?? login }
}

public enum Artists {
    /// One entry per author (compared without case), sorted by name.
    public static func all(_ themes: [CatalogTheme], metrics: [String: InstallMetrics] = [:]) -> [Artist] {
        Dictionary(grouping: themes) { $0.author.lowercased() }.values.map { list in
            let sorted = list.sorted {
                switch ($0.added, $1.added) {
                case let (a?, b?) where a != b: return a > b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            }
            var repos: [String: Int] = [:]
            for t in list { repos["\(t.repo.owner)/\(t.repo.name)".lowercased()] = t.stars }
            return Artist(login: sorted[0].author, themes: sorted,
                          installs: list.reduce(0) { $0 + (metrics[$1.slug]?.total ?? 0) },
                          stars: repos.values.reduce(0, +),
                          wallpapers: list.reduce(0) { $0 + $1.wallpaperPaths.count },
                          latest: list.compactMap(\.added).max())
        }
        .sorted(by: byName)
    }

    static func byName(_ a: Artist, _ b: Artist) -> Bool {
        a.login.localizedStandardCompare(b.login) == .orderedAscending
    }

    /// How many of the artist's themes the user already has in the library or bookmarked.
    public static func affinity(_ artist: Artist, context: DiscoverContext) -> Int {
        artist.themes.count { context.inLibrary.contains($0.slug) || context.bookmarks.contains($0.slug) }
    }

    /// The artists the user follows, by name.
    public static func following(_ artists: [Artist], context: DiscoverContext) -> [Artist] {
        artists.filter { context.following.contains($0.id) }
    }

    /// Artists the user doesn't follow, best match first: the most themes already in the library or bookmarked,
    /// then the most installed, the most starred, and by name.
    public static func suggested(_ artists: [Artist], context: DiscoverContext) -> [Artist] {
        artists.filter { !context.following.contains($0.id) }
            .map { ($0, affinity($0, context: context)) }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                if a.0.installs != b.0.installs { return a.0.installs > b.0.installs }
                if a.0.stars != b.0.stars { return a.0.stars > b.0.stars }
                return byName(a.0, b.0)
            }
            .map(\.0)
    }

    /// Artists whose name contains every word of `query` (case and accents ignored). An empty query keeps all.
    public static func matching(_ artists: [Artist], query: String) -> [Artist] {
        func fold(_ s: String) -> String { s.lowercased().folding(options: .diacriticInsensitive, locale: nil) }
        let words = fold(query).split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return artists }
        return artists.filter { a in let name = fold(a.login); return words.allSatisfy { name.contains($0) } }
    }
}

/// What GitHub says about an artist's account, for the artist page.
public struct ArtistInfo: Codable, Equatable, Sendable {
    public var login: String
    public var name: String?
    public var bio: String?
    public var location: String?
    public var website: URL?
    public var avatarURL: URL?
    public var htmlURL: URL
    public var followers: Int
    public var fetchedAt: Date

    /// Parses `GET /users/{login}`.
    public init(githubJSON data: Data, fetchedAt: Date) throws {
        struct API: Decodable {
            let login: String
            let name: String?
            let bio: String?
            let location: String?
            let blog: String?
            let avatar_url: URL?
            let html_url: URL
            let followers: Int?
        }
        let a = try JSONDecoder().decode(API.self, from: data)
        func clean(_ s: String?) -> String? { s?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
        login = a.login
        name = clean(a.name)
        bio = clean(a.bio)
        location = clean(a.location)
        website = clean(a.blog).flatMap(Self.website)
        avatarURL = a.avatar_url
        htmlURL = a.html_url
        followers = a.followers ?? 0
        self.fetchedAt = fetchedAt
    }

    /// A profile's website as a link: http(s) only, with https assumed when no scheme is given.
    static func website(_ s: String) -> URL? {
        let text = s.contains("://") ? s : "https://" + s
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host?.contains(".") == true else { return nil }
        return url
    }
}

/// Fetches and caches `ArtistInfo` on disk: one GitHub call per account per `maxAge` (a day by default).
/// When GitHub can't be reached or is rate-limited, the last cached copy is returned.
public final class ArtistInfoService: Sendable {
    private let cacheDir: URL
    private let http: HTTPClient
    private let now: @Sendable () -> Date
    private let maxAge: TimeInterval

    public init(cacheDir: URL, http: HTTPClient = URLSessionHTTPClient(), maxAge: TimeInterval = 86400,
                now: @escaping @Sendable () -> Date = Date.init) {
        self.cacheDir = cacheDir
        self.http = http
        self.maxAge = maxAge
        self.now = now
    }

    /// GitHub account names: letters, digits and hyphens, at most 39 characters. Anything else is never looked up.
    public static func isAccount(_ login: String) -> Bool {
        !login.isEmpty && login.count <= 39 && !login.hasPrefix("-")
            && login.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-") }
    }

    /// The account's picture, served by GitHub without an API call. Nil for a name that isn't an account.
    public static func avatar(_ login: String, size: Int = 160) -> URL? {
        isAccount(login) ? URL(string: "https://github.com/\(login).png?size=\(size)") : nil
    }

    private func file(_ login: String) -> URL { cacheDir.appendingPathComponent("\(login.lowercased()).json") }

    /// The cached copy, however old, without touching the network.
    public func cached(for login: String) -> ArtistInfo? {
        guard Self.isAccount(login), let data = try? Data(contentsOf: file(login)) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(ArtistInfo.self, from: data)
    }

    public func info(for login: String) async throws -> ArtistInfo {
        guard Self.isAccount(login) else { throw InstallError.notFound }
        let old = cached(for: login)
        if let old, now().timeIntervalSince(old.fetchedAt) < maxAge { return old }
        do {
            let data = try await githubGET(http, URL(string: "https://api.github.com/users/\(login)")!)
            guard let info = try? ArtistInfo(githubJSON: data, fetchedAt: now()) else { throw InstallError.http(200) }
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try? e.encode(info).write(to: file(login), options: .atomic)
            return info
        } catch {
            if let old { return old }
            throw error
        }
    }
}
