import Foundation

/// The result of loading the marketplace catalog.
public struct CatalogLoad: Equatable, Sendable {
    /// nil only when there is no usable copy at all.
    public let catalog: Catalog?
    public let metrics: [String: InstallMetrics]
    /// True when a refresh failed and the cached copy is being shown.
    public let fromCacheAfterFailure: Bool
    public let error: CatalogError?
}

/// Fetches the marketplace catalog and install counts, caching both on disk.
public actor CatalogStore {
    public static let catalogURL = URL(string: "https://cdn.themes.omarchy.org/v1/catalog.json")!
    public static let metricsURL = URL(string: "https://themes.omarchy.org/api/metrics.json")!
    public static let staleAfter: TimeInterval = 21600

    private struct State: Codable {
        var catalogETag: String?, metricsETag: String?
        var catalogFetched: Date?, metricsFetched: Date?
    }

    private let cacheDir: URL
    private let http: HTTPClient
    private let now: @Sendable () -> Date

    public init(cacheDir: URL, http: HTTPClient = URLSessionHTTPClient(), now: @escaping @Sendable () -> Date = Date.init) {
        self.cacheDir = cacheDir
        self.http = http
        self.now = now
    }

    private var catalogFile: URL { cacheDir.appendingPathComponent("catalog.json") }
    private var metricsFile: URL { cacheDir.appendingPathComponent("metrics.json") }
    private var stateFile: URL { cacheDir.appendingPathComponent("state.json") }

    /// Disk only, never the network.
    public func cached() -> CatalogLoad {
        CatalogLoad(catalog: cachedCatalog(), metrics: cachedMetrics(), fromCacheAfterFailure: false, error: nil)
    }

    public func load(force: Bool = false) async -> CatalogLoad {
        var state = readState()
        var error: CatalogError?
        var failed = false

        var catalog = cachedCatalog()
        if force || catalog == nil || isStale(state.catalogFetched) {
            let etag = catalog == nil ? nil : state.catalogETag
            switch await fetch(Self.catalogURL, etag: etag) {
            case .notModified where catalog != nil:
                state.catalogFetched = now()
            case .body(let data, let newETag):
                do {
                    let parsed = try Catalog.parse(data)
                    write(data, to: catalogFile)
                    catalog = parsed
                    state.catalogETag = newETag
                    state.catalogFetched = now()
                } catch let e {
                    failed = true
                    error = e as? CatalogError ?? .invalid
                }
            case .failure(let message):
                failed = true
                error = .network(message)
            case .notModified:
                failed = true
                error = .network("Unexpected response")
            }
        }

        var metrics = cachedMetrics()
        if force || metrics.isEmpty || isStale(state.metricsFetched) {
            let etag = metrics.isEmpty ? nil : state.metricsETag
            switch await fetch(Self.metricsURL, etag: etag) {
            case .notModified where !metrics.isEmpty:
                state.metricsFetched = now()
            case .body(let data, let newETag):
                let parsed = Catalog.parseMetrics(data)
                if !parsed.isEmpty {
                    write(data, to: metricsFile)
                    metrics = parsed
                    state.metricsETag = newETag
                    state.metricsFetched = now()
                }
            default: break
            }
        }

        writeState(state)
        return CatalogLoad(catalog: catalog, metrics: metrics,
                           fromCacheAfterFailure: failed && catalog != nil, error: failed ? error : nil)
    }

    // MARK: Fetching

    private enum Fetched { case body(Data, etag: String?), notModified, failure(String) }

    private func fetch(_ url: URL, etag: String?) async -> Fetched {
        do {
            let (data, resp) = try await http.get(url, headers: etag.map { ["If-None-Match": $0] } ?? [:])
            switch resp.statusCode {
            case 200..<300: return .body(data, etag: resp.value(forHTTPHeaderField: "ETag"))
            case 304: return .notModified
            default: return .failure("HTTP \(resp.statusCode)")
            }
        } catch {
            return .failure((error as? InstallError)?.message ?? error.localizedDescription)
        }
    }

    private func isStale(_ fetched: Date?) -> Bool {
        guard let fetched else { return true }
        return now().timeIntervalSince(fetched) >= Self.staleAfter
    }

    // MARK: Disk

    private func cachedCatalog() -> Catalog? {
        (try? Data(contentsOf: catalogFile)).flatMap { try? Catalog.parse($0) }
    }

    private func cachedMetrics() -> [String: InstallMetrics] {
        (try? Data(contentsOf: metricsFile)).map(Catalog.parseMetrics) ?? [:]
    }

    private func readState() -> State {
        (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    }

    private func writeState(_ state: State) {
        if let data = try? JSONEncoder().encode(state) { write(data, to: stateFile) }
    }

    private func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
