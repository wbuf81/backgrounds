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
        case .loginWake: "On login / wake"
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

    public init(current: String? = nil, shown: [String] = [], nextChange: Date? = nil) {
        self.current = current
        self.shown = shown
        self.nextChange = nextChange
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

    /// Drops shuffle history that is no longer in the pool. Leaves `current` alone.
    public static func reconcile(_ s: RotationState, pool: [String]) -> RotationState {
        let inPool = Set(pool)
        var out = s
        out.shown = s.shown.filter(inPool.contains)
        return out
    }

    /// Picks the next wallpaper. Returns nil (and the unchanged state) for an empty pool.
    public static func advance(_ s: RotationState, pool: [String], mode: RotationMode,
                               rng: inout some RandomNumberGenerator) -> (String?, RotationState) {
        guard !pool.isEmpty else { return (nil, s) }
        var out = s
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
