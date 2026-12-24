import AppKit
import BackgroundsCore
import Combine

/// Drives the Discover screen: the marketplace catalog, the grid → theme page path, downloads, updates and bookmarks.
/// Every change to the library folder (installs, adoption, commit records, updates) runs through one queue, one at
/// a time, so `themes.json` never has two writers.
@MainActor final class DiscoverModel: ObservableObject {
    enum Phase: Equatable { case loading, ready, failed(String), needsAppUpdate }
    /// `queued` waits for another download or update to finish. `added` lasts from the end of the download until
    /// the library rescan shows the theme.
    enum Job: Equatable { case queued, downloading(done: Int, total: Int), added, failed(String) }
    /// An update of a library theme, by slug. It ends (nil) when the update succeeds.
    enum UpdateJob: Equatable { case queued, downloading(done: Int, total: Int), failed(String) }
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
    @Published private(set) var catalog: Catalog? {
        didSet {
            // Tree hashes and quiet writes are tried at most once per theme per catalog.
            treeAttempts = [:]
            writeAttempts = []
            refilter()
        }
    }
    @Published private(set) var metrics: [String: InstallMetrics] = [:] { didSet { refilter() } }
    /// "Couldn't refresh…" while an older cached catalog is shown.
    @Published private(set) var notice: String?
    /// True while the catalog is being fetched (the Refresh button spins).
    @Published private(set) var loading = false
    /// Search text. Not remembered between launches, and separate from the Library's.
    @Published var query = "" { didSet { refilter() } }
    /// Sort and filters, remembered between launches.
    @Published var options: DiscoverOptions {
        didSet {
            settings.discoverOptions = options
            refilter()
        }
    }
    /// The themes shown in the grid, searched, filtered and sorted. Recomputed only when something it depends on changes.
    @Published private(set) var visible: [CatalogTheme] = []
    /// What filters and sorts need to know about the library and the marketplace, as of the last recompute.
    private(set) var context = DiscoverContext()
    /// How many catalog themes are bookmarked (bookmarks of themes that left the catalog don't count).
    private(set) var bookmarkedCount = 0
    /// Bumped to scroll the grid back to the top.
    @Published private(set) var scrollToTop = 0
    /// [] = grid, [slug] = theme page.
    @Published var path: [String] = []
    /// Downloads in progress or failed, by slug.
    @Published private(set) var jobs: [String: Job] = [:]
    /// The full-screen viewer over a theme page.
    @Published var viewer: RemoteViewerState?
    @Published private(set) var linkState: LinkState = .idle
    /// Which library themes are which catalog themes. Empty until a catalog is loaded or cached.
    @Published private(set) var links = LibraryLinks() { didSet { refilter() } }
    /// Updates the cached catalog offers, by slug.
    @Published private(set) var updates: [String: UpdateDiff] = [:] { didSet { refilter() } }
    /// Updates queued, running or failed, by slug.
    @Published private(set) var updateJobs: [String: UpdateJob] = [:]
    /// Bookmarks, saved on change.
    @Published private(set) var follow: FollowState {
        didSet {
            settings.follow = follow
            refilter()
        }
    }

    private weak var app: AppModel?
    private let settings = SettingsStore(defaults: .standard)
    private var loadTask: Task<Void, Never>?
    private var lastLoaded: Date?
    private var installs: [String: Task<Void, Never>] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    private var linkCheck: Task<Void, Never>?
    private var linkInstall: Task<Void, Never>?
    /// The last job queued to change the library folder; each new one waits for it.
    private var lastWrite: Task<Void, Never>?
    private var reconciling = false
    /// A reconcile asked for while one runs; it runs once that one ends.
    private var reconcileQueued = false
    /// Tree hashes by lowercased "owner/repo@commit" for the current catalog; nil when the fetch failed.
    private var treeAttempts: [String: [String: String]?] = [:]
    /// "key@commit" of themes adopted or given a new commit for the current catalog, so a write that doesn't take
    /// is never retried in a loop of rescans.
    private var writeAttempts: Set<String> = []
    /// Each offered update whole (theme key, the catalog entry its diff came from, diff), by slug.
    private var updateTargets: [String: PlannedUpdate] = [:]

    init(app: AppModel) {
        self.app = app
        options = settings.discoverOptions
        follow = settings.follow
        // Library cards and theme pages show "Update available" from these.
        $links.removeDuplicates().dropFirst()
            .sink { [weak app] _ in app?.objectWillChange.send() }
            .store(in: &subscriptions)
        $updates.removeDuplicates().dropFirst()
            .sink { [weak app] _ in app?.objectWillChange.send() }
            .store(in: &subscriptions)
    }

    private func refilter() {
        var c = DiscoverContext()
        c.inLibrary = Set(links.keyBySlug.keys)
        c.updates = Set(updates.keys)
        c.bookmarks = follow.bookmarks
        c.metrics = metrics
        context = c
        let themes = catalog?.themes ?? []
        bookmarkedCount = follow.bookmarks.isEmpty ? 0 : themes.count { follow.bookmarks.contains($0.slug) }
        let kept = options.apply(to: themes, query: query, context: c)
        if kept != visible { visible = kept }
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
                showCached(await store.cached())
            }
            let result = await store.load(force: force)
            apply(result)
            reconcile()
            // A failed refresh leaves the cached copy up; reopening Discover should try again.
            if result.error == nil { lastLoaded = Date() }
            loadTask = nil
            loading = false
        }
    }

    /// Shows a cached catalog if none is shown yet.
    private func showCached(_ cached: CatalogLoad) {
        guard let c = cached.catalog, catalog == nil else { return }
        catalog = c
        metrics = cached.metrics
        phase = .ready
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

    private func setLinks(_ new: LibraryLinks) {
        if new != links { links = new }
        // An added theme hands over from "added" to the library once the rescan shows it.
        for (slug, job) in jobs where job == .added && links.keyBySlug[slug] != nil { jobs[slug] = nil }
    }

    /// In the library, or just added and waiting for the rescan to show it.
    func isInLibrary(_ theme: CatalogTheme) -> Bool { libraryKey(for: theme) != nil || jobs[theme.slug] == .added }

    /// The library theme linked to this catalog theme, however it was added.
    func libraryKey(for theme: CatalogTheme) -> String? { links.keyBySlug[theme.slug] }

    /// The library folder moved: what was known about the old one no longer applies.
    func libraryFolderChanged() {
        links = LibraryLinks()
        updates = [:]
        updateTargets = [:]
        writeAttempts = []
        updateJobs = updateJobs.filter { if case .failed = $0.value { false } else { true } }
    }

    /// Runs `work` once every job queued before it has finished. Installs, adoption, commit records and updates
    /// all go through here, so only one of them writes to the library at a time.
    @discardableResult
    private func serially<T: Sendable>(_ work: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let previous = lastWrite
        let task = Task { @MainActor in
            await previous?.value
            return await work()
        }
        lastWrite = Task { _ = await task.value }
        return task
    }

    private static func message(_ error: Error) -> String {
        (error as? UpdateError)?.message ?? (error as? InstallError)?.message ?? error.localizedDescription
    }

    /// Downloads the theme's wallpapers at the catalog commit, then rescans the library.
    func add(_ theme: CatalogTheme) {
        guard let app, installs[theme.slug] == nil else { return }
        let slug = theme.slug
        jobs[slug] = .queued
        installs[slug] = serially {
            // The folder may have changed while this waited.
            let installer = app.installer
            do {
                try Task.checkCancellation()
                self.jobs[slug] = .downloading(done: 0, total: theme.wallpaperPaths.count)
                try await installer.install(theme) { done, total in
                    Task { @MainActor in
                        guard case .downloading = self.jobs[slug] else { return }
                        self.jobs[slug] = .downloading(done: done, total: total)
                    }
                }
                self.jobs[slug] = .added
                app.rescan()
            } catch is CancellationError {
                self.jobs[slug] = nil
            } catch {
                self.jobs[slug] = .failed(Self.message(error))
            }
            self.installs[slug] = nil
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

    // MARK: Updates

    /// Relinks the library to the catalog and works out each updatable theme's status: adopts pre-release Discover
    /// themes, quietly records new commits whose wallpapers didn't change, and collects the updates to offer.
    /// Uses the catalog shown, else the one cached on disk, and does nothing without one; it never fetches a catalog.
    /// A call while one runs is folded into one more run once it ends.
    func reconcile() {
        guard !reconciling else { reconcileQueued = true; return }
        reconciling = true
        Task {
            await runReconcile()
            reconciling = false
            if reconcileQueued {
                reconcileQueued = false
                reconcile()
            }
        }
    }

    private func runReconcile() async {
        guard let app else { return }
        if catalog == nil { showCached(await app.catalogStore.cached()) }
        guard let catalog else { return }
        // Until a newly chosen folder has been scanned, the themes belong to the old one. Its scan reconciles.
        let root = app.root
        guard app.themesRoot == root else { return }
        let themes = app.themes
        let links = await Task.detached(priority: .utility) { LibraryLinks(themes: themes, catalog: catalog) }.value
        guard catalog == self.catalog else { reconcileQueued = true; return }
        setLinks(links)

        // Tree hashes only for updatable themes whose commit changed and that have records to compare,
        // at most once per repo and commit for this catalog. A failure counts as no hashes.
        var hashes: [String: [String: String]] = [:]
        for (theme, entry) in UpdateWork.stale(themes: themes, links: links, catalog: catalog)
        where UpdateWork.needsHashes(theme) {
            let id = "\(entry.repo.owner)/\(entry.repo.name)@\(entry.commit)".lowercased()
            let tree: [String: String]?
            if let tried = treeAttempts[id] {
                tree = tried
            } else {
                tree = try? await app.treeHashes.hashes(repo: entry.repo, commit: entry.commit)
                treeAttempts[id] = .some(tree)
            }
            if let tree { hashes[theme.key] = tree }
        }
        // The catalog or library changed while hashes were fetched: start over with the new one.
        guard catalog == self.catalog, themes == app.themes, app.root == root else { reconcileQueued = true; return }

        let work = UpdateWork(themes: themes, links: links, catalog: catalog, hashes: hashes)
        if work.available != updates { updates = work.available }
        updateTargets = work.targets
        // A failed update stays shown only while its update is still on offer.
        for (slug, job) in updateJobs where updates[slug] == nil { if case .failed = job { updateJobs[slug] = nil } }

        let byKey = Dictionary(themes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let writes: [(theme: Theme, entry: CatalogTheme, adopt: Bool)] =
            (work.adopt.map { ($0, true) } + work.recordCommit.map { ($0, false) }).compactMap { key, adopt in
                guard let theme = byKey[key], let slug = links.updatable[key], let entry = catalog.theme(slug: slug),
                      writeAttempts.insert("\(key)@\(entry.commit)").inserted else { return nil }
                return (theme, entry, adopt)
            }
        guard !writes.isEmpty else { return }
        let wrote = await serially {
            guard app.root == root else { return false }
            let updater = app.updater
            var any = false
            for w in writes {
                do {
                    if w.adopt { try await updater.adopt(theme: w.theme, entry: w.entry) }
                    else { try await updater.recordCommit(theme: w.theme, entry: w.entry) }
                    any = true
                } catch {
                    NSLog("Backgrounds: couldn't record \(w.theme.key) at \(w.entry.commit): \(error)")
                }
            }
            return any
        }.value
        // One rescan for all of them. The reconcile it triggers finds nothing left to write, so it stops there.
        if wrote { app.rescan() }
    }

    /// The library key an update applies to.
    func updateTarget(_ slug: String) -> String? { updateTargets[slug]?.key }

    /// True while an update of this theme is waiting or downloading.
    func isUpdating(_ slug: String) -> Bool {
        switch updateJobs[slug] {
        case .queued?, .downloading?: true
        default: false
        }
    }

    /// Updates the library theme linked to `slug`, after any other download or update. Rescans when done.
    func update(_ slug: String) {
        // The theme, entry and diff were worked out together; a catalog refreshed since then is not mixed in.
        guard let app, updates[slug] != nil, let planned = updateTargets[slug], !isUpdating(slug) else { return }
        let diff = planned.diff, entry = planned.entry
        updateJobs[slug] = .queued
        let root = app.root
        serially {
            // Dropped if the library folder changed while this waited.
            let updater = app.updater
            guard app.root == root, app.themesRoot == root,
                  let theme = app.themes.first(where: { $0.key == planned.key }) else {
                self.updateJobs[slug] = nil
                return
            }
            self.updateJobs[slug] = .downloading(done: 0, total: Set(diff.added + diff.changed).count)
            do {
                let summary = try await updater.apply(diff, theme: theme, entry: entry) { done, total in
                    Task { @MainActor in
                        guard case .downloading = self.updateJobs[slug] else { return }
                        self.updateJobs[slug] = .downloading(done: done, total: total)
                    }
                }
                self.updateJobs[slug] = nil
                self.updates[slug] = nil
                app.rescan()
                app.show(Toast(message: Self.updatedMessage(theme.name, summary)))
            } catch UpdateError.alreadyUpdating {
                // Another run of this update is under way; it reports for both.
                self.updateJobs[slug] = nil
            } catch {
                self.updateJobs[slug] = .failed(Self.message(error))
            }
        }
    }

    /// Updates every theme in the grid that has one, one at a time.
    func updateAll() {
        for t in visible where updates[t.slug] != nil { update(t.slug) }
    }

    /// True when some theme in the grid has an update that isn't already running.
    var canUpdateAll: Bool { visible.contains { updates[$0.slug] != nil && !isUpdating($0.slug) } }

    /// "3 new, 1 removed".
    static func diffText(_ diff: UpdateDiff) -> String {
        UpdateSummary(added: diff.added.count, changed: diff.changed.count, removed: diff.removed.count).message
    }

    static func updatedMessage(_ name: String, _ summary: UpdateSummary) -> String {
        summary.added + summary.changed + summary.removed == 0
            ? "\(name) is up to date" : "\(name) updated: \(summary.message)"
    }

    // MARK: Bookmarks

    func isBookmarked(_ slug: String) -> Bool { follow.bookmarks.contains(slug) }

    func toggleBookmark(_ slug: String) { follow.toggleBookmark(slug) }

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
        linkInstall = serially {
            do {
                try Task.checkCancellation()
                try await app.installer.install(remote) { done, total in
                    Task { @MainActor in
                        if case .installing = self.linkState { self.linkState = .installing(listing, done: done, total: total) }
                    }
                }
                self.linkState = .installed(listing)
                app.rescan()
            } catch is CancellationError {
                self.linkState = .ready(remote)
            } catch {
                self.linkState = .failed(listing, Self.message(error))
            }
            self.linkInstall = nil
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
