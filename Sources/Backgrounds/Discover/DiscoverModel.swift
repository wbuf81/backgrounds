import AppKit
import BackgroundsCore
import Combine

/// Drives the Discover screen: the marketplace catalog, the grid → theme page path, and downloads.
@MainActor final class DiscoverModel: ObservableObject {
    enum Phase: Equatable { case loading, ready, failed(String), needsAppUpdate }
    /// `added` lasts from the end of the download until the library rescan shows the theme.
    enum Job: Equatable { case downloading(done: Int, total: Int), added, failed(String) }
    /// The link box's add flow, for GitHub repos the catalog doesn't list.
    enum LinkState: Equatable {
        case idle
        case checking(ThemeListing)
        case ready(RemoteTheme)
        case installing(ThemeListing, done: Int, total: Int)
        case installed(ThemeListing)
        case failed(ThemeListing?, String)
    }

    /// Wallpaper thumbnails on the theme page are decoded at this size.
    static let wallpaperPixels = 720
    /// Above this, a theme page waits for "Load wallpapers" instead of downloading them straight away.
    static let autoLoadBytes = 40_000_000

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var catalog: Catalog?
    @Published private(set) var metrics: [String: InstallMetrics] = [:]
    /// "Couldn't refresh…" while an older cached catalog is shown.
    @Published private(set) var notice: String?
    /// True while the catalog is being fetched (the Refresh button spins).
    @Published private(set) var loading = false
    /// Search text. Not remembered between launches, and separate from the Library's.
    @Published var query = ""
    /// Sort and filters, remembered between launches.
    @Published var options: DiscoverOptions { didSet { settings.discoverOptions = options } }
    /// Bumped to scroll the grid back to the top.
    @Published private(set) var scrollToTop = 0
    /// [] = grid, [slug] = theme page.
    @Published var path: [String] = []
    /// Downloads in progress or failed, by slug.
    @Published private(set) var jobs: [String: Job] = [:]
    /// The full-screen viewer over a theme page.
    @Published var viewer: RemoteViewerState?
    @Published private(set) var linkState: LinkState = .idle
    /// Library theme keys by lowercased "owner/repo", rebuilt when the library changes.
    @Published private var libraryRepos: [String: String] = [:]

    private weak var app: AppModel?
    private let settings = SettingsStore(defaults: .standard)
    private var loadTask: Task<Void, Never>?
    private var lastLoaded: Date?
    private var installs: [String: Task<Void, Never>] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    private var linkCheck: Task<Void, Never>?
    private var linkInstall: Task<Void, Never>?

    init(app: AppModel) {
        self.app = app
        options = settings.discoverOptions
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
            .sink { [weak self] in self?.libraryChanged($0) }
            .store(in: &subscriptions)
    }

    /// The themes shown in the grid, searched, filtered and sorted.
    var visible: [CatalogTheme] { options.apply(to: catalog?.themes ?? [], query: query, context: context) }

    /// What filters and sorts need to know about the library and the marketplace.
    var context: DiscoverContext {
        var c = DiscoverContext()
        c.inLibrary = Set((catalog?.themes ?? []).filter(isInLibrary).map(\.slug))
        c.metrics = metrics
        return c
    }

    /// True when a search or any filter narrows the grid.
    var isNarrowed: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty || options.activeFilterCount > 0
    }

    // MARK: Search

    /// Searches for `text` with the filters cleared (the sort is kept), back on the grid at the top.
    func search(_ text: String) {
        options.clearFilters()
        query = text
        showGrid()
        scrollToTop += 1
    }

    /// Everything by one author.
    func showAuthor(_ login: String) { search(login) }

    /// Themes whose accent looks like this one's. Nothing happens for a theme without an accent.
    func moreLike(_ theme: CatalogTheme) {
        guard let accent = theme.accent, let hex = ColorSearch.hex(accent) else { return }
        search(hex)
    }

    /// Typing in the search field: the results are on the grid, so leave a theme page to show them.
    func edit(query text: String) {
        query = text
        if !path.isEmpty { showGrid() }
    }

    /// Clears the search and the filters, keeping the sort.
    func clearSearch() {
        query = ""
        options.clearFilters()
    }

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
        loading = true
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
            // A failed refresh leaves the cached copy up; reopening Discover should try again.
            if result.error == nil { lastLoaded = Date() }
            loadTask = nil
            loading = false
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

    func open(_ slug: String) {
        viewer = nil
        path = [slug]
    }

    /// Closes the viewer, else leaves the theme page. False on the grid.
    func goBack() -> Bool {
        if viewer != nil { viewer = nil; return true }
        guard !path.isEmpty else { return false }
        path.removeLast()
        return true
    }

    /// Moves the viewer by `delta`, wrapping around the theme's wallpapers.
    func stepViewer(_ delta: Int) {
        guard var v = viewer, let n = catalog?.theme(slug: v.slug)?.wallpapers.count, n > 0 else { return }
        v.index = ((v.index + delta) % n + n) % n
        viewer = v
    }

    /// Shared by the page's thumbnails and the viewer, so a wallpaper downloads once.
    static func cacheKey(_ theme: CatalogTheme, _ wallpaper: CatalogWallpaper) -> String {
        "\(theme.slug)-\(theme.commit)-\(wallpaper.name)"
    }

    /// "BG1" for backgrounds/BG1.jpg.
    static func title(_ wallpaper: CatalogWallpaper) -> String { (wallpaper.name as NSString).deletingPathExtension }

    // MARK: Library

    private func libraryChanged(_ repos: [String: String]) {
        libraryRepos = repos
        // An added theme hands over from "added" to the library once the rescan shows it.
        for (slug, job) in jobs where job == .added {
            if let t = catalog?.theme(slug: slug), libraryKey(for: t) != nil { jobs[slug] = nil }
        }
    }

    /// In the library, or just added and waiting for the rescan to show it.
    func isInLibrary(_ theme: CatalogTheme) -> Bool { libraryKey(for: theme) != nil || jobs[theme.slug] == .added }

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
                jobs[slug] = .added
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

    // MARK: Link box

    /// A marketplace theme link or a GitHub link: a listed theme opens its page, a marketplace theme the catalog
    /// doesn't show opens in the browser, and any other GitHub repo is checked and offered in the bar below the grid.
    func openLink(_ text: String) {
        switch Marketplace.target(forLink: text, in: catalog) {
        case .empty: return
        case .theme(let slug):
            dismissLink()
            open(slug)
        case .browser(let url): NSWorkspace.shared.open(url)
        case .github(let repo):
            showGrid()
            checkLink(ThemeListing(repo: repo))
        case .invalid:
            showGrid()
            if case .installing = linkState { return }
            linkCheck?.cancel()
            linkState = .failed(nil, "Paste a themes.omarchy.org or GitHub link")
        }
    }

    /// Leaves a theme page (and its viewer) for the grid.
    func showGrid() {
        viewer = nil
        path = []
    }

    /// Checks the linked repo again after a failure.
    func retryLink(_ listing: ThemeListing) { checkLink(listing) }

    /// Hides the link bar. A running download keeps going.
    func dismissLink() {
        if case .installing = linkState { return }
        linkCheck?.cancel()
        linkState = .idle
    }

    private func checkLink(_ listing: ThemeListing) {
        guard let app else { return }
        // One linked download at a time; its bar stays until it ends.
        if case .installing = linkState { return }
        linkCheck?.cancel()
        if app.installer.isInstalled(listing) { linkState = .installed(listing); return }
        linkState = .checking(listing)
        linkCheck = Task {
            do {
                let remote = try await app.installer.inspect(listing)
                if !Task.isCancelled { linkState = .ready(remote) }
            } catch {
                if !Task.isCancelled { linkState = .failed(listing, (error as? InstallError)?.message ?? error.localizedDescription) }
            }
        }
    }

    /// Downloads the checked repo's wallpapers at HEAD.
    func addLinked() {
        guard case .ready(let remote) = linkState, let app else { return }
        let listing = remote.listing
        linkCheck?.cancel()
        linkState = .installing(listing, done: 0, total: remote.imagePaths.count)
        linkInstall = Task {
            do {
                try await app.installer.install(remote) { done, total in
                    Task { @MainActor in
                        if case .installing = self.linkState { self.linkState = .installing(listing, done: done, total: total) }
                    }
                }
                linkState = .installed(listing)
                app.rescan()
            } catch is CancellationError {
                linkState = .ready(remote)
            } catch {
                linkState = .failed(listing, (error as? InstallError)?.message ?? error.localizedDescription)
            }
            linkInstall = nil
        }
    }

    /// Stops the linked download; nothing is added.
    func cancelLinked() { linkInstall?.cancel() }

    /// Shows the linked theme in the Library.
    func showLinked(_ listing: ThemeListing) {
        guard let app else { return }
        app.open(themeKey: "\(listing.repo.owner)/\(app.installer.folder(for: listing).lastPathComponent)")
    }
}
