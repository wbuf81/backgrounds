import AppKit
import BackgroundsCore
import ServiceManagement
import SwiftUI

enum Screen: String, CaseIterable { case library, discover }

/// A short notice at the bottom of the window, optionally with one action (Undo, Resume).
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

@MainActor final class AppModel: ObservableObject {
    static let defaultRoot = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/Backgrounds")
    static let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.wbuf81.Backgrounds")
    private static let rootKey = "library.path"

    /// The library folder: `<root>/<source>/<theme>/*.jpg|png|webp`. Chosen in Settings; defaults to ~/Documents/Backgrounds.
    @Published private(set) var root: URL = UserDefaults.standard.string(forKey: AppModel.rootKey)
        .map { URL(fileURLWithPath: $0) } ?? AppModel.defaultRoot
    var rootExists: Bool { FileManager.default.fileExists(atPath: root.path) }
    /// False when the folder exists but can't be listed (e.g. Documents access was denied).
    @Published private(set) var rootReadable = true
    private var lastSignature: String?

    @Published private(set) var themes: [Theme] = [] { didSet { newKeys = LibraryScanner.newKeys(themes) } }
    /// The library folder `themes` was scanned from; differs from `root` until a scan of a newly chosen folder ends.
    private(set) var themesRoot: URL?
    /// Keys of recently added themes (see LibraryScanner.newKeys), recomputed on each scan.
    private(set) var newKeys: Set<String> = []
    @Published private(set) var loaded = false
    @Published var query = ""
    /// Sort + filters, remembered between launches.
    @Published var browse: BrowseOptions { didSet { store.browse = browse } }
    @Published private(set) var favorites: Set<String> { didSet { store.favorites = favorites } }
    private let store = SettingsStore(defaults: .standard)
    @Published var path: [String] = []
    @Published var viewer: ViewerState?
    /// True when the window is too narrow for the full toolbar: counts are hidden, search and sort shrink.
    @Published var compactToolbar = false
    static let compactBelow: CGFloat = 1180
    /// The "In rotation" drawer over the window.
    @Published var showRotation = false
    @Published var screen: Screen = .library {
        didSet { if oldValue == .discover && screen != .discover { discover.leftDiscover() } }
    }
    /// Opens (or brings forward) the main window, like the menu bar's Open Backgrounds. Set by the menu bar icon,
    /// which is always on screen, for code outside SwiftUI (a click on a release alert).
    var openMainWindow: (() -> Void)?
    @Published private(set) var toast: Toast?

    // MARK: Updates
    static let autoCheckUpdatesKey = "updates.autoCheck"
    private static let lastUpdateCheckKey = "updates.lastCheck"
    private static let skippedUpdateKey = "updates.skipped"
    /// A newer release on GitHub, if the last check found one.
    @Published private(set) var update: AvailableUpdate?
    @Published private(set) var checkingForUpdates = false
    /// One line for Settings: up to date / couldn't check.
    @Published private(set) var updateStatus: String?
    private let updates = UpdateChecker()
    var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    /// The update, unless the user chose to skip that version.
    var visibleUpdate: AvailableUpdate? {
        guard let u = update, u.version != UserDefaults.standard.string(forKey: Self.skippedUpdateKey) else { return nil }
        return u
    }
    /// Downloads marketplace themes into the library folder. One per library folder, made with `updater`.
    private(set) lazy var installer = ThemeInstaller(root: root)
    /// Updates themes added through Discover. One per library folder, made with `installer`.
    private(set) lazy var updater = ThemeUpdater(root: root)
    /// Wallpaper hashes of a theme repo at a commit, from GitHub, cached on disk per commit.
    let treeHashes = TreeHashes(cacheDir: caches.appendingPathComponent("trees"))
    /// Created by the first library scan, which reconciles it with the cached catalog.
    private(set) lazy var discover = DiscoverModel(app: self)
    /// The marketplace catalog and install counts, cached on disk.
    let catalogStore = CatalogStore(cacheDir: caches.appendingPathComponent("catalog"))
    static let remoteDir = caches.appendingPathComponent("remote")
    /// Marketplace previews and wallpapers, downloaded once.
    let remoteFiles = RemoteFileCache(dir: remoteDir)
    private var pendingOpenKey: String?

    let controller: RotationController
    /// GitHub details for theme pages, cached on disk for a day.
    let repoInfo = RepoInfoService(cacheDir: caches.appendingPathComponent("repos"))
    let artistInfo = ArtistInfoService(cacheDir: caches.appendingPathComponent("artists"))
    static let showRepoInfoKey = "themes.showGitHubInfo"
    let thumbs = ThumbnailCache(dir: caches.appendingPathComponent("thumbs"))
    @Published private(set) var scanning = false
    @Published private(set) var lastScan: Date?
    private var didInitialWakeCheck = false

    init() {
        browse = store.browse
        favorites = store.favorites
        controller = RotationController(store: SettingsStore(defaults: .standard), setter: SystemWallpaper(),
                                        root: UserDefaults.standard.string(forKey: AppModel.rootKey)
                                            .map { URL(fileURLWithPath: $0) } ?? AppModel.defaultRoot)
        applyLaunchAtLogin()
    }

    var sources: [String] {
        Array(Set(themes.map(\.source))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var filtered: [Theme] {
        browse.apply(to: themes, query: query, favorites: favorites, selected: controller.settings.selected)
    }

    func isFavorite(_ key: String) -> Bool { favorites.contains(key) }

    func toggleFavorite(_ key: String) {
        if favorites.contains(key) { favorites.remove(key) } else { favorites.insert(key) }
    }

    func showInFinder(_ theme: Theme) {
        NSWorkspace.shared.activateFileViewerSelecting([root.appendingPathComponent(theme.key)])
    }

    /// Asks, then moves the theme's folder to the Trash and drops it from rotation and favorites.
    func moveToTrash(_ theme: Theme) {
        let alert = NSAlert()
        alert.messageText = "Move “\(theme.name)” to the Trash?"
        alert.informativeText = "Its \(theme.wallpapers.count) wallpaper\(theme.wallpapers.count == 1 ? "" : "s") will be moved to the Trash. You can put them back from there."
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at: root.appendingPathComponent(theme.key), resultingItemURL: nil)
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        controller.forget(themeKey: theme.key)
        favorites.remove(theme.key)
        if path.last == theme.key { path.removeAll() }
        rescan()
    }

    /// The wallpaper + theme for a relPath, if still in the library.
    func lookup(_ relPath: String?) -> (Wallpaper, Theme)? {
        guard let relPath else { return nil }
        for t in themes { if let w = t.wallpapers.first(where: { $0.relPath == relPath }) { return (w, t) } }
        return nil
    }

    /// Rescans only if folders changed since the last scan (cheap check; used when the app is activated).
    func rescanIfChanged() {
        let root = self.root
        Task.detached(priority: .utility) {
            let sig = LibraryScanner.signature(root: root)
            await MainActor.run { if sig != self.lastSignature { self.rescan() } }
        }
    }

    /// Lets the user pick a different library folder, then rescans it.
    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = rootExists ? root : root.deletingLastPathComponent()
        panel.prompt = "Use Folder"
        panel.message = "Choose the folder that holds your wallpaper themes (<source>/<theme>/images)."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: Self.rootKey)
        root = url
        controller.setRoot(url)
        installer = ThemeInstaller(root: url)
        updater = ThemeUpdater(root: url)
        discover.libraryFolderChanged()
        path.removeAll()
        lastSignature = nil
        rescan()
    }

    /// Creates the default folder (for first run) and opens it in Finder.
    func createDefaultFolder() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
        rescan()
    }

    /// A rescan asked for while one is running (e.g. right after Discover adds a theme) runs once it finishes,
    /// so the change is never missed.
    private var rescanQueued = false

    func rescan() {
        guard !scanning else { rescanQueued = true; return }
        scanning = true
        let root = self.root, caches = Self.caches
        Task.detached(priority: .userInitiated) {
            let signature = LibraryScanner.signature(root: root)
            let readable = !FileManager.default.fileExists(atPath: root.path)
                || (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil
            let meta = MetaIndex.load(from: root.appendingPathComponent("themes.json"))
            let result = LibraryScanner.scan(root: root, meta: meta,
                                             analyzer: ImageAnalyzer(cacheDir: caches.appendingPathComponent("stats")))
            await MainActor.run {
                self.scanning = false
                self.lastSignature = signature
                self.rootReadable = readable
                self.lastScan = Date()
                if result != self.themes { self.themes = result }
                self.themesRoot = root
                self.loaded = true
                self.controller.update(themes: result)
                if let key = self.pendingOpenKey, result.contains(where: { $0.key == key }) {
                    self.pendingOpenKey = nil
                    self.screen = .library
                    self.path = [key]
                }
                if !self.didInitialWakeCheck {
                    self.didInitialWakeCheck = true
                    self.controller.handleLaunchOrWake()
                }
                // Uses the catalog Discover has, else the one cached on disk; never fetches one.
                self.discover.libraryRescanned()
                self.discover.reconcile()
                if self.rescanQueued {
                    self.rescanQueued = false
                    self.rescan()
                }
            }
        }
    }

    // MARK: Theme updates

    /// True when the cached catalog has an update for this theme. False when no catalog is cached.
    func updateAvailable(for theme: Theme) -> Bool {
        guard let slug = discover.links.updatable[theme.key] else { return false }
        return discover.updates[slug] != nil && discover.updateTarget(slug) == theme.key
    }

    /// What macOS actually says about the login item (it can need approval in System Settings).
    var loginItemStatus: SMAppService.Status { SMAppService.mainApp.status }

    func setLaunchAtLogin(_ on: Bool) {
        controller.setLaunchAtLogin(on)
        applyLaunchAtLogin()
        objectWillChange.send()
    }

    private func applyLaunchAtLogin() {
        do {
            if controller.settings.launchAtLogin {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Backgrounds: launch at login change failed: \(error)")
        }
        NSLog("Backgrounds: launch at login status \(SMAppService.mainApp.status.rawValue)")
    }

    /// Asks GitHub for the latest release. Automatic checks run at most once a day and only if turned on in Settings.
    func checkForUpdates(manual: Bool = false) {
        let d = UserDefaults.standard
        if !manual {
            guard d.object(forKey: Self.autoCheckUpdatesKey) as? Bool ?? true else { return }
            if let last = d.object(forKey: Self.lastUpdateCheckKey) as? Date, Date().timeIntervalSince(last) < 86400 { return }
        }
        guard !checkingForUpdates else { return }
        checkingForUpdates = true
        let current = appVersion, checker = updates
        Task {
            do {
                let found = try await checker.newer(than: current)
                update = found
                updateStatus = found == nil
                    ? "Backgrounds is up to date (checked \(Date().formatted(date: .omitted, time: .shortened)))" : nil
                d.set(Date(), forKey: Self.lastUpdateCheckKey)
            } catch {
                updateStatus = "Couldn't check for updates: \((error as? InstallError)?.message ?? error.localizedDescription)"
            }
            checkingForUpdates = false
            if manual, let u = update { d.removeObject(forKey: Self.skippedUpdateKey); update = u }
        }
    }

    /// Hides the notice for this version (a later one shows again).
    func skipUpdate() {
        guard let u = update else { return }
        UserDefaults.standard.set(u.version, forKey: Self.skippedUpdateKey)
        objectWillChange.send()
    }

    func openUpdate(download: Bool) {
        guard let u = update else { return }
        NSWorkspace.shared.open(download ? (u.download ?? u.page) : u.page)
    }

    /// Rotate just this theme, starting now. Replacing a bigger selection can be undone.
    func rotateOnly(_ key: String) {
        let before = controller.settings.selected
        let wasRunning = controller.settings.running
        controller.setSelected([key])
        controller.start()
        guard !before.subtracting([key]).isEmpty else { return }
        let name = themes.first { $0.key == key }?.name ?? "this theme"
        show(Toast(message: "Now rotating only \(name)", actionTitle: "Undo") { [weak self] in
            guard let self else { return }
            self.controller.setSelected(before)
            if !wasRunning { self.controller.pause() }
        })
    }

    /// Puts one wallpaper on the desktop. That pauses rotation, so say so and offer to resume.
    func setSingle(_ w: Wallpaper) {
        let wasRunning = controller.settings.running
        controller.setSingle(w)
        guard wasRunning, controller.lastError == nil else { return }
        show(Toast(message: "Rotation paused", actionTitle: "Resume") { [weak self] in self?.controller.start() })
    }

    func show(_ t: Toast) {
        toast = t
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(7))
            if self?.toast?.id == t.id { self?.toast = nil }
        }
    }

    func dismissToast() { toast = nil }

    /// Keyboard handling for the full-screen viewers (the library's and Discover's). Returns true if consumed.
    func handleViewerKey(_ e: NSEvent) -> Bool {
        if viewer != nil {
            switch e.keyCode {
            case 53: viewer = nil          // Esc
            case 123: stepViewer(-1)       // ←
            case 124: stepViewer(1)        // →
            default: return false
            }
            return true
        }
        guard screen == .discover, discover.viewer != nil else { return false }
        switch e.keyCode {
        case 53: discover.viewer = nil
        case 123: discover.stepViewer(-1)
        case 124: discover.stepViewer(1)
        default: return false
        }
        return true
    }

    /// Shows a theme's page (switching to the library), waiting for the next scan if it isn't loaded yet.
    func open(themeKey key: String) {
        showRotation = false
        if themes.contains(where: { $0.key == key }) {
            screen = .library
            path = [key]
        } else {
            pendingOpenKey = key
            rescan()
        }
    }

    /// Back one level: closes the viewer, leaves the theme page, or goes back in Discover (closing its viewer first). False when there's nowhere to go.
    @discardableResult
    func goBack() -> Bool {
        if viewer != nil { viewer = nil; return true }
        if showRotation { showRotation = false; return true }
        if screen == .discover { return discover.goBack() }
        if !path.isEmpty { path.removeLast(); return true }
        return false
    }

    /// Moves the viewer by `delta`, wrapping around the theme.
    func stepViewer(_ delta: Int) {
        guard var v = viewer, let n = themes.first(where: { $0.key == v.themeKey })?.wallpapers.count, n > 0 else { return }
        v.index = ((v.index + delta) % n + n) % n
        viewer = v
    }

    func toggle(_ key: String) {
        objectWillChange.send()
        var s = controller.settings.selected
        if s.contains(key) { s.remove(key) } else { s.insert(key) }
        controller.setSelected(s)
    }
}
