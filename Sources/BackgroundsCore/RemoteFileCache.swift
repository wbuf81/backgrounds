import Foundation

/// Downloads remote files once into a folder. Concurrent requests for one key share a single download.
public actor RemoteFileCache {
    private let dir: URL
    private let http: HTTPClient
    private var inFlight: [String: Task<URL, Error>] = [:]

    public init(dir: URL, http: HTTPClient = URLSessionHTTPClient()) {
        self.dir = dir
        self.http = http
    }

    /// A key names one visible file in the cache folder: not empty, no "/", not hidden (so never "." or "..").
    public static func isValidKey(_ key: String) -> Bool { !key.isEmpty && !key.contains("/") && !key.hasPrefix(".") }

    /// Downloads once into `dir/<key>`; concurrent calls for one key share a download. Throws InstallError.
    public func file(for url: URL, key: String) async throws -> URL {
        guard Self.isValidKey(key) else { throw InstallError.network("Bad cache key") }
        let dest = dir.appendingPathComponent(key)
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        if let running = inFlight[key] { return try await running.value }
        let http = self.http, dir = self.dir
        let task = Task<URL, Error> {
            let data = try await githubGET(http, url)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let tmp = dir.appendingPathComponent(".tmp-\(UUID().uuidString)")
            try data.write(to: tmp)
            do { _ = try FileManager.default.replaceItemAt(dest, withItemAt: tmp) }
            catch { try? FileManager.default.removeItem(at: tmp); throw error }
            return dest
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return try await task.value
    }
}
