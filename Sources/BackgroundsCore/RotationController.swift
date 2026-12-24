import Foundation

/// Something that can put an image on the desktop.
@MainActor public protocol WallpaperSetting {
    func set(_ url: URL) throws
}

/// Owns rotation: selection, mode, interval, timer, and applying wallpapers. Persists every change.
@MainActor public final class RotationController: ObservableObject {
    @Published public private(set) var settings: RotationSettings
    @Published public private(set) var current: String?
    @Published public private(set) var lastError: String?

    private let store: SettingsStore
    private let setter: WallpaperSetting
    private var root: URL
    private let now: () -> Date
    /// Published so views (the menu bar panel) refresh when "Up next" or "back" change.
    @Published private var state: RotationState
    private var themes: [Theme] = []
    private var timer: Timer?

    public init(store: SettingsStore, setter: WallpaperSetting, root: URL, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.setter = setter
        self.root = root
        self.now = now
        self.settings = store.settings
        self.state = store.state
        self.current = state.current
    }

    /// Switches the library folder. Call `update(themes:)` with a scan of the new folder afterwards.
    public func setRoot(_ url: URL) { root = url }

    public var pool: [String] { RotationEngine.pool(themes: themes, selected: settings.selected, excluded: settings.excluded) }
    public var canStart: Bool { !pool.isEmpty }


    /// Why there's nothing to rotate, so the UI can say what to do about it.
    public enum PoolProblem: Equatable, Sendable { case nothingSelected, allSkipped }
    public var poolProblem: PoolProblem? {
        guard pool.isEmpty else { return nil }
        return themes.contains { settings.selected.contains($0.key) } ? .allSkipped : .nothingSelected
    }

    /// Sets the current picture again (macOS only sets the wallpaper on the Space that was active).
    /// Called when the Space or the displays change. Only while rotating, so a paused desktop is left alone.
    public func reapplyCurrent() {
        guard settings.running, let cur = state.current else { return }
        let url = root.appendingPathComponent(cur)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        _ = apply(url)
    }

    /// Drops a theme that left the library from the selection and its skipped wallpapers.
    public func forget(themeKey key: String) {
        settings.selected.remove(key)
        settings.excluded = settings.excluded.filter { !$0.hasPrefix(key + "/") }
        poolChanged()
    }
    public var nextChange: Date? { settings.running ? state.nextChange : nil }
    /// The next few planned wallpapers (relPaths), for the menu bar.
    public var upNext: [String] { Array(state.queue.prefix(Self.upNextCount)) }
    /// Every planned wallpaper, in the order rotation will show them (up to `planCount`).
    public var planned: [String] { state.queue }
    public var canGoBack: Bool { !state.history.isEmpty }
    static let upNextCount = 3
    static let planCount = 12
    /// What's in rotation, theme by theme, for the rotation drawer.
    public var rotation: RotationSummary {
        RotationSummary(themes: themes, selected: settings.selected, excluded: settings.excluded)
    }

    private func replan() {
        var rng = SystemRandomNumberGenerator()
        state = RotationEngine.planned(state, pool: pool, mode: settings.mode, count: Self.planCount, rng: &rng)
    }

    /// Goes back to the previous wallpaper. Keeps rotating (the timer restarts).
    public func previous() {
        let p = pool
        var s = state
        while true {
            let (pick, ns) = RotationEngine.back(s, pool: p)
            guard let pick else { return }
            s = ns
            if FileManager.default.fileExists(atPath: root.appendingPathComponent(pick).path),
               apply(root.appendingPathComponent(pick)) { break }
        }
        state = s
        afterManualChange()
    }

    /// Shows one of the "Up next" wallpapers now. Keeps rotating (the timer restarts).
    public func jump(to relPath: String) {
        guard apply(root.appendingPathComponent(relPath)) else { return }
        state = RotationEngine.jump(state, to: relPath)
        afterManualChange()
    }

    private func afterManualChange() {
        replan()
        if settings.running {
            state.nextChange = settings.interval.nextChange(after: now())
            scheduleTimer()
        }
        persist()
    }

    /// Replaces the library (after a scan) and drops history for wallpapers that no longer exist.
    public func update(themes: [Theme]) {
        self.themes = themes
        // An empty scan (e.g. Documents not readable yet at login) must not switch rotation off:
        // keep `running` and let the next scan + tick pick up again.
        if !pool.isEmpty { state = RotationEngine.reconcile(state, pool: pool); replan() }
        persist()
    }

    public func setSelected(_ keys: Set<String>) {
        settings.selected = keys
        poolChanged()
    }

    public func isExcluded(_ relPath: String) -> Bool { settings.excluded.contains(relPath) }

    /// Leaves one wallpaper out of (or back in) rotation. If it's on the desktop now, rotation moves on.
    public func setExcluded(_ relPath: String, _ excluded: Bool) {
        if excluded { settings.excluded.insert(relPath) } else { settings.excluded.remove(relPath) }
        poolChanged()
    }

    private func poolChanged() {
        let p = pool
        state = RotationEngine.reconcile(state, pool: p)
        if settings.running {
            if p.isEmpty { settings.running = false; cancelTimer() }
            else if let cur = state.current, !p.contains(cur) { advanceAndApply() }
        }
        replan()
        persist()
    }

    public func setMode(_ m: RotationMode) {
        settings.mode = m
        state.queue = []
        replan()
        persist()
    }

    /// Throws the plan away and makes a new one (a new random order in shuffle mode).
    public func reshuffle() {
        state.queue = []
        replan()
        persist()
    }
    public func setInterval(_ i: RotationInterval) {
        settings.interval = i
        if settings.running { state.nextChange = i.nextChange(after: now()); scheduleTimer() }
        persist()
    }

    public func setLaunchAtLogin(_ on: Bool) { settings.launchAtLogin = on; persist() }

    public func start() {
        guard canStart else { return }
        settings.running = true
        if state.current == nil || !pool.contains(state.current!) {
            advanceAndApply()
        } else {
            state.nextChange = settings.interval.nextChange(after: now())
            scheduleTimer()
        }
        persist()
    }

    public func pause() {
        settings.running = false
        cancelTimer()
        persist()
    }

    /// Shows the next wallpaper now. Works while paused (stays paused).
    public func next() {
        advanceAndApply()
        persist()
    }

    /// Sets one specific wallpaper and pauses rotation.
    public func setSingle(_ w: Wallpaper) {
        settings.running = false
        cancelTimer()
        if apply(w.url) { state = RotationEngine.jump(state, to: w.relPath); replan() }
        persist()
    }

    /// Call at launch and on wake: login/wake mode always advances; timed modes advance only when overdue.
    public func handleLaunchOrWake() {
        guard settings.running else { return }
        if settings.interval == .loginWake || RotationEngine.isDue(state, interval: settings.interval, now: now()) {
            advanceAndApply()
        } else {
            scheduleTimer()
        }
        persist()
    }

    // MARK: - Internals

    private func timerFired() {
        guard settings.running, RotationEngine.isDue(state, interval: settings.interval, now: now()) else {
            scheduleTimer(); return
        }
        advanceAndApply()
        persist()
    }

    /// Advances until an existing file is applied (at most pool.count tries). Leaves the picture alone if none works,
    /// but always schedules the next attempt while running.
    private func advanceAndApply() {
        let p = pool
        var s = state
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<max(p.count, 1) {
            let (pick, ns) = RotationEngine.advance(s, pool: p, mode: settings.mode, rng: &rng)
            guard let pick else { break }
            s = ns
            let url = root.appendingPathComponent(pick)
            if FileManager.default.fileExists(atPath: url.path), apply(url) {
                state = s
                break
            }
        }
        replan()
        // Always keep the schedule alive, even if nothing could be applied this time.
        if settings.running {
            state.nextChange = settings.interval.nextChange(after: now())
            scheduleTimer()
        }
    }

    private func apply(_ url: URL) -> Bool {
        do {
            try setter.set(url)
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func scheduleTimer() {
        cancelTimer()
        guard settings.running, let at = state.nextChange else { return }
        let t = Timer(fire: at, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.timerFired() }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func cancelTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func persist() {
        current = state.current
        store.settings = settings
        store.state = state
    }
}
