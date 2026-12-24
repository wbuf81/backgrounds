import Foundation

public enum RotationMode: String, Codable, Sendable, CaseIterable {
    case shuffle, inOrder

    public var label: String { self == .shuffle ? "Shuffle" : "In order" }
}

public enum RotationInterval: Int, Codable, Sendable, CaseIterable {
    case min5 = 300, min15 = 900, min30 = 1800, hour1 = 3600, day1 = 86400, loginWake = 0

    public var label: String {
        switch self {
        case .min5: "Every 5 minutes"
        case .min15: "Every 15 minutes"
        case .min30: "Every 30 minutes"
        case .hour1: "Every hour"
        case .day1: "Every day"
        case .loginWake: "On login and wake"
        }
    }

    /// When the next timed change should happen, or nil for login/wake-only rotation.
    public func nextChange(after now: Date) -> Date? {
        self == .loginWake ? nil : now.addingTimeInterval(TimeInterval(rawValue))
    }
}

public struct RotationState: Codable, Equatable, Sendable {
    /// relPath of the wallpaper currently set by the app.
    public var current: String?
    /// Shuffle history: relPaths shown since the pool was last exhausted.
    public var shown: [String]
    public var nextChange: Date?
    /// Planned upcoming picks ("Up next"), taken in order by `advance`.
    public var queue: [String]
    /// Previously shown wallpapers, most recent last (for "back").
    public var history: [String]

    public init(current: String? = nil, shown: [String] = [], nextChange: Date? = nil,
                queue: [String] = [], history: [String] = []) {
        self.current = current
        self.shown = shown
        self.nextChange = nextChange
        self.queue = queue
        self.history = history
    }

    enum CodingKeys: String, CodingKey { case current, shown, nextChange, queue, history }

    /// Tolerates state saved by older versions.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        current = try c.decodeIfPresent(String.self, forKey: .current)
        shown = try c.decodeIfPresent([String].self, forKey: .shown) ?? []
        nextChange = try c.decodeIfPresent(Date.self, forKey: .nextChange)
        queue = try c.decodeIfPresent([String].self, forKey: .queue) ?? []
        history = try c.decodeIfPresent([String].self, forKey: .history) ?? []
    }
}

public enum RotationEngine {
    static func before(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }

    /// relPaths of all wallpapers in the selected themes, ordered by theme key then file name.
    /// Unknown keys (deleted themes) are ignored.
    /// Every wallpaper of the selected themes, minus the ones left out individually.
    public static func pool(themes: [Theme], selected: Set<String>, excluded: Set<String> = []) -> [String] {
        themes.filter { selected.contains($0.key) }
            .sorted { before($0.key, $1.key) }
            .flatMap { $0.wallpapers.map(\.relPath) }
            .filter { !excluded.contains($0) }
    }

    public static let historyLimit = 20

    /// Drops shuffle history, planned picks and back-history that are no longer in the pool. Leaves `current` alone.
    public static func reconcile(_ s: RotationState, pool: [String]) -> RotationState {
        let inPool = Set(pool)
        var out = s
        out.shown = s.shown.filter(inPool.contains)
        out.queue = s.queue.filter(inPool.contains)
        out.history = s.history.filter(inPool.contains)
        return out
    }

    /// Tops up the planned picks to `count` (fewer for small pools). In order: the next ones after `current`.
    /// Shuffle: keeps existing plans and adds random pictures not yet shown, never repeating within the plan.
    public static func planned(_ s: RotationState, pool: [String], mode: RotationMode, count: Int,
                               rng: inout some RandomNumberGenerator) -> RotationState {
        var out = reconcile(s, pool: pool)
        guard !pool.isEmpty else { out.queue = []; return out }
        switch mode {
        case .inOrder:
            var q: [String] = []
            var cur = s.current
            while q.count < count {
                let (next, _) = advance(RotationState(current: cur), pool: pool, mode: .inOrder, rng: &rng)
                guard let next, next != s.current, !q.contains(next) else { break }
                q.append(next)
                cur = next
            }
            out.queue = q
        case .shuffle:
            var q: [String] = []
            for p in out.queue where p != s.current && !q.contains(p) { q.append(p) }
            while q.count < count {
                let taken = Set(q).union([s.current].compactMap { $0 })
                var candidates = pool.filter { !taken.contains($0) && !out.shown.contains($0) }
                if candidates.isEmpty { candidates = pool.filter { !taken.contains($0) } }
                guard let pick = candidates.randomElement(using: &rng) else { break }
                q.append(pick)
            }
            out.queue = q
        }
        return out
    }

    /// Goes back to the previously shown wallpaper; the current one becomes the next planned pick.
    public static func back(_ s: RotationState, pool: [String]) -> (String?, RotationState) {
        var out = reconcile(s, pool: pool)
        guard let prev = out.history.popLast() else { return (nil, s) }
        if let cur = s.current, pool.contains(cur), !out.queue.contains(cur) { out.queue.insert(cur, at: 0) }
        out.current = prev
        return (prev, out)
    }

    /// Shows a specific wallpaper now (e.g. one from "Up next"), remembering the current one for "back".
    public static func jump(_ s: RotationState, to relPath: String) -> RotationState {
        var out = s
        if let cur = s.current, cur != relPath { pushHistory(&out, cur) }
        out.current = relPath
        out.queue.removeAll { $0 == relPath }
        if !out.shown.contains(relPath) { out.shown.append(relPath) }
        return out
    }

    static func pushHistory(_ s: inout RotationState, _ relPath: String) {
        s.history.append(relPath)
        if s.history.count > historyLimit { s.history.removeFirst(s.history.count - historyLimit) }
    }

    /// Picks the next wallpaper. Returns nil (and the unchanged state) for an empty pool.
    public static func advance(_ s: RotationState, pool: [String], mode: RotationMode,
                               rng: inout some RandomNumberGenerator) -> (String?, RotationState) {
        guard !pool.isEmpty else { return (nil, s) }
        var out = s
        if let cur = s.current { pushHistory(&out, cur) }
        // Planned picks first.
        let inPool = Set(pool)
        while !out.queue.isEmpty {
            let p = out.queue.removeFirst()
            guard inPool.contains(p), p != s.current else { continue }
            if mode == .shuffle {
                if inPool.isSubset(of: Set(out.shown + [p])) { out.shown = [] }
                out.shown.append(p)
            }
            out.current = p
            return (p, out)
        }
        let pick: String
        switch mode {
        case .shuffle:
            let shown = Set(s.shown)
            var candidates = pool.filter { !shown.contains($0) && $0 != s.current }
            if candidates.isEmpty {
                out.shown = []
                candidates = pool.filter { $0 != s.current }
            }
            if candidates.isEmpty { candidates = pool }
            pick = candidates.randomElement(using: &rng)!
            out.shown.append(pick)
        case .inOrder:
            if let cur = s.current, let i = pool.firstIndex(of: cur) {
                pick = pool[(i + 1) % pool.count]
            } else if let cur = s.current, let after = pool.first(where: { before(cur, $0) }) {
                pick = after
            } else {
                pick = pool[0]
            }
        }
        out.current = pick
        return (pick, out)
    }

    /// True when a timed change is overdue. Login/wake rotation is driven by events, never by time.
    public static func isDue(_ s: RotationState, interval: RotationInterval, now: Date) -> Bool {
        guard interval != .loginWake else { return false }
        guard let next = s.nextChange else { return true }
        return now >= next
    }
}

/// What the selected themes put into rotation: per theme, the wallpapers that rotate and the ones skipped.
public struct RotationSummary: Equatable, Sendable {
    public struct Group: Identifiable, Equatable, Sendable {
        public let theme: Theme
        /// Wallpapers that rotate, in rotation order.
        public let included: [Wallpaper]
        /// Wallpapers of this theme left out individually.
        public let skipped: [Wallpaper]
        public var id: String { theme.key }
    }

    /// Selected themes in rotation order, including ones whose every wallpaper is skipped.
    public let groups: [Group]

    public init(themes: [Theme], selected: Set<String>, excluded: Set<String> = []) {
        groups = themes.filter { selected.contains($0.key) && !$0.wallpapers.isEmpty }
            .sorted { RotationEngine.before($0.key, $1.key) }
            .map { t in
                Group(theme: t, included: t.wallpapers.filter { !excluded.contains($0.relPath) },
                      skipped: t.wallpapers.filter { excluded.contains($0.relPath) })
            }
    }

    /// Wallpapers that rotate.
    public var wallpaperCount: Int { groups.reduce(0) { $0 + $1.included.count } }
    public var skippedCount: Int { groups.reduce(0) { $0 + $1.skipped.count } }
    /// Themes with at least one wallpaper that rotates.
    public var themeCount: Int { groups.count { !$0.included.isEmpty } }

    /// "212 wallpapers · 14 themes", or nil when nothing rotates.
    public var label: String? {
        let w = wallpaperCount, t = themeCount
        guard w > 0 else { return nil }
        return "\(w.formatted()) wallpaper\(w == 1 ? "" : "s") · \(t.formatted()) theme\(t == 1 ? "" : "s")"
    }
}
