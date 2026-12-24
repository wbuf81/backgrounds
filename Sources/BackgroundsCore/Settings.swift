import Foundation

public struct RotationSettings: Codable, Equatable, Sendable {
    public var selected: Set<String> = []
    public var mode: RotationMode = .shuffle
    public var interval: RotationInterval = .min30
    public var running = false
    public var launchAtLogin = true
    /// Wallpapers (relPaths) left out of rotation even when their theme is selected.
    public var excluded: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey { case selected, mode, interval, running, launchAtLogin, excluded }

    /// Tolerates settings saved by older versions (missing keys keep their defaults).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selected = try c.decodeIfPresent(Set<String>.self, forKey: .selected) ?? []
        mode = try c.decodeIfPresent(RotationMode.self, forKey: .mode) ?? .shuffle
        interval = try c.decodeIfPresent(RotationInterval.self, forKey: .interval) ?? .min30
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? true
        excluded = try c.decodeIfPresent(Set<String>.self, forKey: .excluded) ?? []
    }
}

/// UserDefaults-backed storage for rotation settings and state (JSON blobs).
public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    static let settingsKey = "rotation.settings"
    static let stateKey = "rotation.state"
    static let favoritesKey = "library.favorites"
    static let browseKey = "library.browse"
    static let discoverKey = "discover.browse"
    static let followKey = "discover.follow"

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var settings: RotationSettings {
        get { read(Self.settingsKey) ?? RotationSettings() }
        set { write(newValue, Self.settingsKey) }
    }

    public var state: RotationState {
        get { read(Self.stateKey) ?? RotationState() }
        set { write(newValue, Self.stateKey) }
    }

    /// Theme keys marked as favorites.
    public var favorites: Set<String> {
        get { read(Self.favoritesKey) ?? [] }
        set { write(newValue, Self.favoritesKey) }
    }

    /// The gallery's sort and filters, remembered between launches.
    public var browse: BrowseOptions {
        get { read(Self.browseKey) ?? BrowseOptions() }
        set { write(newValue, Self.browseKey) }
    }

    /// Discover's sort and filters, remembered between launches.
    public var discoverOptions: DiscoverOptions {
        get { read(Self.discoverKey) ?? DiscoverOptions() }
        set { write(newValue, Self.discoverKey) }
    }

    /// Discover bookmarks, followed artists and release-alert state.
    public var follow: FollowState {
        get { read(Self.followKey) ?? FollowState() }
        set { write(newValue, Self.followKey) }
    }

    private func read<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
