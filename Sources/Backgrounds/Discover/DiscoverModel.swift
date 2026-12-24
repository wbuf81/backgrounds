import AppKit
import BackgroundsCore
import Combine

/// Drives the Discover screen: the marketplace catalog, the grid → theme page path, and downloads.
@MainActor final class DiscoverModel: ObservableObject {
    enum Phase: Equatable { case loading, ready, failed(String), needsAppUpdate }
    enum Job: Equatable { case downloading(done: Int, total: Int), failed(String) }

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var catalog: Catalog?
    @Published private(set) var metrics: [String: InstallMetrics] = [:]
    /// "Couldn't refresh…" while an older cached catalog is shown.
    @Published private(set) var notice: String?
    /// [] = grid, [slug] = theme page.
    @Published var path: [String] = []
    /// Downloads in progress or failed, by slug.
    @Published private(set) var jobs: [String: Job] = [:]
    /// Library theme keys by lowercased "owner/repo", rebuilt when the library changes.
    @Published private var libraryRepos: [String: String] = [:]

    private weak var app: AppModel?
    private var loadTask: Task<Void, Never>?
    private var lastLoaded: Date?
    private var installs: [String: Task<Void, Never>] = [:]
    private var subscriptions: Set<AnyCancellable> = []

    init(app: AppModel) {
        self.app = app
        app.$themes
            .map { themes in
                var index: [String: String] = [:]
                for t in themes {
                    guard let url = t.repo, let repo = GitHubRepo.parse(url.absoluteString) else { continue }
                    index[Self.repoKey(repo)] = index[Self.repoKey(repo)] ?? t.key
                }
                return index
            }
            .removeDuplicates()
            .sink { [weak self] in self?.libraryRepos = $0 }
            .store(in: &subscriptions)
    }

    /// The themes shown in the grid, in catalog order (search, sort and filters come later).
    var visible: [CatalogTheme] { catalog?.themes ?? [] }

    // MARK: Loading

    /// Loads the catalog the first time, or again when the last load is older than the catalog's refresh interval.
    func appear() {
        if catalog != nil, let last = lastLoaded, Date().timeIntervalSince(last) < CatalogStore.staleAfter { return }
        load(force: false)
    }

    /// Fetches the catalog now, whatever the cached copy's age.
    func refresh() { load(force: true) }

    private func load(force: Bool) {
        guard loadTask == nil, let app else { return }
        let store = app.catalogStore
        if catalog == nil { phase = .loading }
        loadTask = Task {
            if catalog == nil {
                // Show the cached copy straight away while a stale one refreshes.
                let cached = await store.cached()
                if let c = cached.catalog, catalog == nil {
                    catalog = c
                    metrics = cached.metrics
                    phase = .ready
                }
            }
            let result = await store.load(force: force)
            apply(result)
            lastLoaded = Date()
            loadTask = nil
        }
    }

    private func apply(_ result: CatalogLoad) {
        if let c = result.catalog {
            if c != catalog { catalog = c }
            if result.metrics != metrics { metrics = result.metrics }
            phase = .ready
            notice = result.fromCacheAfterFailure ? Self.noticeText(result.error) : nil
            return
        }
        notice = nil
        switch result.error {
        case .unsupportedSchema: phase = .needsAppUpdate
        case .network(let message): phase = .failed("Couldn't load the marketplace: \(message)")
        case .invalid, nil: phase = .failed("The marketplace catalog couldn't be read.")
        }
    }

    private static func noticeText(_ error: CatalogError?) -> String {
        switch error {
        case .unsupportedSchema: "Couldn't refresh the marketplace: Discover needs a newer version of Backgrounds."
        case .network(let message): "Couldn't refresh the marketplace (\(message)). Showing the last copy."
        case .invalid, nil: "Couldn't refresh the marketplace. Showing the last copy."
        }
    }

    // MARK: Navigation

    func open(_ slug: String) { path = [slug] }

    /// Leaves the theme page. False on the grid.
    func goBack() -> Bool {
        guard !path.isEmpty else { return false }
        path.removeLast()
        return true
    }

    // MARK: Library

    private static func repoKey(_ repo: GitHubRepo) -> String { "\(repo.owner)/\(repo.name)".lowercased() }

    /// The library theme from the same GitHub repo, however it was added.
    func libraryKey(for theme: CatalogTheme) -> String? { libraryRepos[Self.repoKey(theme.repo)] }

    /// Downloads the theme's wallpapers at the catalog commit, then rescans the library.
    func add(_ theme: CatalogTheme) {
        guard let app, installs[theme.slug] == nil else { return }
        let slug = theme.slug
        jobs[slug] = .downloading(done: 0, total: theme.wallpaperPaths.count)
        let installer = app.installer
        installs[slug] = Task {
            do {
                try await installer.install(theme) { done, total in
                    Task { @MainActor in
                        guard case .downloading = self.jobs[slug] else { return }
                        self.jobs[slug] = .downloading(done: done, total: total)
                    }
                }
                jobs[slug] = nil
                app.rescan()
            } catch is CancellationError {
                jobs[slug] = nil
            } catch {
                jobs[slug] = .failed((error as? InstallError)?.message ?? error.localizedDescription)
            }
            installs[slug] = nil
        }
    }

    /// Stops a download; nothing is added.
    func cancel(_ slug: String) { installs[slug]?.cancel() }

    /// Shows the theme's page in the Library.
    func showInLibrary(_ theme: CatalogTheme) {
        guard let app else { return }
        let key = libraryKey(for: theme)
            ?? "\(theme.repo.owner)/\(app.installer.folder(for: theme).lastPathComponent)"
        app.open(themeKey: key)
    }
}
