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
            // Quiet writes are tried at most once per theme per catalog; tree hashes once, or again after a library
            // rescan if the fetch failed.
            treeAttempts = [:]
            writeAttempts = []
            authors = Set(catalog?.themes.map { $0.author.lowercased() } ?? [])
            artists = Artists.all(catalog?.themes ?? [], metrics: metrics)
            refilter()
        }
    }
    @Published private(set) var metrics: [String: InstallMetrics] = [:] {
        didSet {
            artists = Artists.all(catalog?.themes ?? [], metrics: metrics)
            refilter()
        }
    }
    /// Everyone with a theme in the catalog shown, by name.
    private(set) var artists: [Artist] = []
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
            if oldValue.followingOnly && !options.followingOnly { leaveFollowing() }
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
    /// [] = grid. The last entry is what's shown: a theme's slug (its page), or an artist route (see
    /// DiscoverModel+Artists.swift). Opening a new theme's page marks it seen.
    @Published var path: [String] = [] { didSet { if let slug = path.last { markSeen([slug]) } } }
    /// Downloads in progress or failed, by slug.
    @Published private(set) var jobs: [String: Job] = [:]
    /// The full-screen viewer over a theme page.
    @Published var viewer: RemoteViewerState?
    @Published private(set) var linkState: LinkState = .idle
    /// Which library themes are which catalog themes. Empty until a catalog is loaded or cached.
    @Published private(set) var links = LibraryLinks() { didSet { refilter() } }
    /// Updates the cached catalog offers, by slug. Set only by DiscoverModel+Updates.swift and `libraryFolderChanged`.
    @Published var updates: [String: UpdateDiff] = [:] { didSet { refilter() } }
    /// Updates queued, running or failed, by slug. Set only by DiscoverModel+Updates.swift and `libraryFolderChanged`.
    @Published var updateJobs: [String: UpdateJob] = [:]
    /// Bookmarks, follows and release-alert state, saved on change.
    @Published var follow: FollowState {
        didSet {
            settings.follow = follow
            refilter()
        }
    }
    /// Slugs of themes by followed artists that the user hasn't seen yet (NEW badges, the Following count).
    private(set) var newFromFollowed: Set<String> = []
    /// Lowercased author logins in the catalog shown.
    private(set) var authors: Set<String> = []
    /// True when notification permission was refused or later turned off in System Settings.
    @Published var alertsDenied = false
    /// True while Discover is on screen in the main window.
    var onScreen = false { didSet { refilter() } }
    /// The new themes the Following view has shown since it was opened.
    var followingVisit = FollowingVisit()

    private(set) weak var app: AppModel?
    private let settings = SettingsStore(defaults: .standard)
    private var loadTask: Task<Void, Never>?
    private var lastLoaded: Date?
    private var installs: [String: Task<Void, Never>] = [:]
    private var subscriptions: Set<AnyCancellable> = []
    private var linkCheck: Task<Void, Never>?
    private var linkInstall: Task<Void, Never>?
    // The serial queue and reconcile state below belong to DiscoverModel+Updates.swift.
    /// The last job queued to change the library folder; each new one waits for it.
    var lastWrite: Task<Void, Never>?
    var reconciling = false
    /// A reconcile asked for while one runs; it runs once that one ends.
    var reconcileQueued = false
    /// Tree hashes by lowercased "owner/repo@commit" for the current catalog; nil when the fetch failed, until the
    /// next library rescan (see `libraryRescanned`).
    var treeAttempts: [String: [String: String]?] = [:]
    /// "key@commit" of themes adopted or given a new commit for the current catalog, so a write that doesn't take
    /// is never retried in a loop of rescans.
    var writeAttempts: Set<String> = []
    /// Each offered update whole (theme key, the catalog entry its diff came from, diff), by slug.
    var updateTargets: [String: PlannedUpdate] = [:]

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
        c.following = follow.follows
        c.metrics = metrics
        context = c
        let themes = catalog?.themes ?? []
        bookmarkedCount = follow.bookmarks.isEmpty ? 0 : themes.count { follow.bookmarks.contains($0.slug) }
        let fresh = catalog.map { Set(follow.newFromFollowed($0).map(\.slug)) } ?? []
        if fresh != newFromFollowed { newFromFollowed = fresh }
        let kept = options.apply(to: themes, query: query, context: c)
        if kept != visible { visible = kept }
        if onScreen && options.followingOnly { followingVisit.record(visible: kept, new: fresh) }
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

    /// The Discover grid with only the Following filter on, at the top. The sort is kept.
    func showFollowing() {
        query = ""
        var o = options
        o.clearFilters()
        o.followingOnly = true
        if o != options { options = o }
        showGrid()
        scrollToTop += 1
    }

    /// Everything by one author: their artist page, or a search when the catalog shown doesn't list them.
    func showAuthor(_ login: String) {
        if hasThemes(by: login) { showArtist(login) } else { search(login) }
    }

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
            if result.error == nil, let c = result.catalog { noteLoad(c) }
            reconcile()
            // A failed refresh leaves the cached copy up; reopening Discover should try again.
            if result.error == nil { lastLoaded = Date() }
            loadTask = nil
            loading = false
        }
    }

    /// Shows a cached catalog if none is shown yet.
    func showCached(_ cached: CatalogLoad) {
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

    /// A release-alert check loaded the catalog: shows it, notes the load, and returns the themes to announce,
    /// computed against the latest announced set. Nothing is marked announced; see `recordAlertPost`.
    /// Nil when the load failed.
    func alertCheckLoaded(_ result: CatalogLoad) -> [CatalogTheme]? {
        guard result.error == nil, let c = result.catalog else { return nil }
        let changed = c != catalog
        apply(result)
        lastLoaded = Date()
        var f = follow
        let candidates = f.alertCandidates(from: result)
        if f != follow { follow = f }
        if changed { reconcile() }
        return candidates
    }

    /// The notification for `themes` was posted (or not): only a posted one marks them announced.
    func recordAlertPost(_ themes: [CatalogTheme], posted: Bool) {
        var f = follow
        f.recordPost(themes, posted: posted)
        if f != follow { follow = f }
    }

    private static func noticeText(_ error: CatalogError?) -> String {
        switch error {
        case .unsupportedSchema: "Couldn't refresh the marketplace: Discover needs a newer version of Backgrounds."
        case .network(let message): "Couldn't refresh the marketplace (\(message)). Showing the last copy."
        case .invalid, nil: "Couldn't refresh the marketplace. Showing the last copy."
        }
    }

    // MARK: Navigation

    /// Shows a theme's page. From an artist page (or the artists list) Back returns there; another theme's page
    /// is replaced.
    func open(_ slug: String) {
        viewer = nil
        var p = path
        if let last = p.last, Self.route(last) == nil { p.removeLast() }
        p.append(slug)
        path = p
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

    func setLinks(_ new: LibraryLinks) {
        if new != links { links = new }
        // An added theme hands over from "added" to the library once the rescan shows it.
        for (slug, job) in jobs where job == .added && links.keyBySlug[slug] != nil { jobs[slug] = nil }
    }

    /// In the library, or just added and waiting for the rescan to show it.
    func isInLibrary(_ theme: CatalogTheme) -> Bool { libraryKey(for: theme) != nil || jobs[theme.slug] == .added }

    /// The theme's folder is already in the library with pictures in it, whatever the links say (they can be empty
    /// before the first scan, or miss a folder themes.json doesn't describe). Reads the disk, so only the theme page asks.
    func isOnDisk(_ theme: CatalogTheme) -> Bool { app?.installer.isInstalled(theme.listing) ?? false }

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

    /// Downloads the theme's wallpapers at the catalog commit, then rescans the library. Does nothing when the
    /// theme's folder already holds pictures; the installer also refuses any folder holding files it didn't record.
    func add(_ theme: CatalogTheme) {
        guard let app, installs[theme.slug] == nil, !isOnDisk(theme) else { return }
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
