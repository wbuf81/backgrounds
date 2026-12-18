import Foundation

/// What GitHub says about a theme's repository, for the theme page's About panel.
public struct RepoInfo: Codable, Equatable, Sendable {
    public var htmlURL: URL
    public var description: String?
    public var stars: Int
    public var forks: Int
    public var license: String?
    public var updated: Date?
    public var topics: [String]
    public var homepage: URL?
    public var ownerLogin: String
    public var ownerURL: URL?
    public var avatarURL: URL?
    public var fetchedAt: Date

    /// Parses `GET /repos/{owner}/{repo}`.
    public init(githubJSON data: Data, fetchedAt: Date) throws {
        struct API: Decodable {
            struct License: Decodable { let spdx_id: String?; let name: String? }
            struct Owner: Decodable { let login: String; let avatar_url: URL?; let html_url: URL? }
            let html_url: URL
            let description: String?
            let homepage: String?
            let stargazers_count: Int?
            let forks_count: Int?
            let pushed_at: Date?
            let license: License?
            let topics: [String]?
            let owner: Owner
        }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let a = try d.decode(API.self, from: data)
        htmlURL = a.html_url
        description = a.description?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        stars = a.stargazers_count ?? 0
        forks = a.forks_count ?? 0
        let spdx = a.license?.spdx_id
        license = (spdx == nil || spdx == "NOASSERTION") ? a.license?.name : spdx
        updated = a.pushed_at
        topics = (a.topics ?? []).filter { !["omarchy", "omarchy-theme", "omarchy-themes"].contains($0) }
        homepage = a.homepage.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        ownerLogin = a.owner.login
        ownerURL = a.owner.html_url
        avatarURL = a.owner.avatar_url
        self.fetchedAt = fetchedAt
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Fetches and caches `RepoInfo` on disk: one GitHub call per repo per `maxAge` (a day by default).
/// When GitHub can't be reached or is rate-limited, the last cached copy is returned.
public final class RepoInfoService: Sendable {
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

    private func file(_ r: GitHubRepo) -> URL {
        cacheDir.appendingPathComponent("\(r.owner)__\(r.name).json".replacingOccurrences(of: "/", with: "_"))
    }

    /// The cached copy, however old, without touching the network.
    public func cached(for repo: GitHubRepo) -> RepoInfo? {
        guard let data = try? Data(contentsOf: file(repo)) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(RepoInfo.self, from: data)
    }

    public func info(for repo: GitHubRepo) async throws -> RepoInfo {
        let old = cached(for: repo)
        if let old, now().timeIntervalSince(old.fetchedAt) < maxAge { return old }
        do {
            let data = try await githubGET(http, URL(string: "https://api.github.com/repos/\(repo.owner)/\(repo.name)")!)
            let info = try RepoInfo(githubJSON: data, fetchedAt: now())
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try? e.encode(info).write(to: file(repo), options: .atomic)
            return info
        } catch {
            if let old { return old }
            throw error
        }
    }
}
