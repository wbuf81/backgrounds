import Foundation

/// A dotted version ("1.2", "v1.10.1"), compared number by number; missing parts count as 0.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let parts: [Int]
    public let description: String

    public init(_ s: String) {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        let bare = trimmed.lowercased().hasPrefix("v") ? String(trimmed.dropFirst()) : trimmed
        description = bare
        parts = bare.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    private func padded(_ n: Int) -> [Int] { parts + Array(repeating: 0, count: max(0, n - parts.count)) }

    public static func == (a: AppVersion, b: AppVersion) -> Bool {
        let n = max(a.parts.count, b.parts.count)
        return a.padded(n) == b.padded(n)
    }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        let n = max(a.parts.count, b.parts.count)
        return a.padded(n).lexicographicallyPrecedes(b.padded(n))
    }
}

/// A published release newer than the running app.
public struct AvailableUpdate: Equatable, Sendable {
    public let version: String
    public let page: URL
    public let download: URL?
    public let notes: String?
}

/// Asks GitHub for the latest release of the app's own repo.
public struct UpdateChecker: Sendable {
    public static let repo = GitHubRepo(owner: "wbuf81", name: "backgrounds")
    private let http: HTTPClient

    public init(http: HTTPClient = URLSessionHTTPClient()) { self.http = http }

    /// The latest release if it's newer than `current`; nil when up to date or nothing is published yet.
    public func newer(than current: String) async throws -> AvailableUpdate? {
        let url = URL(string: "https://api.github.com/repos/\(Self.repo.owner)/\(Self.repo.name)/releases/latest")!
        let data: Data
        do { data = try await githubGET(http, url) } catch InstallError.notFound { return nil }
        struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let tag_name: String
            let html_url: URL
            let draft: Bool?
            let prerelease: Bool?
            let body: String?
            let assets: [Asset]?
        }
        guard let r = try? JSONDecoder().decode(Release.self, from: data) else { throw InstallError.http(200) }
        guard r.draft != true, r.prerelease != true, AppVersion(r.tag_name) > AppVersion(current) else { return nil }
        let zip = r.assets?.first { $0.name.lowercased().hasSuffix(".zip") }?.browser_download_url
        return AvailableUpdate(version: AppVersion(r.tag_name).description, page: r.html_url, download: zip, notes: r.body)
    }
}
