import Foundation

public struct RotationSettings: Codable, Equatable, Sendable {
    public var selected: Set<String> = []
    public var mode: RotationMode = .shuffle
    public var interval: RotationInterval = .min30
    public var running = false
    public var launchAtLogin = true

    public init() {}
}

/// UserDefaults-backed storage for rotation settings and state (JSON blobs).
public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    static let settingsKey = "rotation.settings"
    static let stateKey = "rotation.state"

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var settings: RotationSettings {
        get { read(Self.settingsKey) ?? RotationSettings() }
        set { write(newValue, Self.settingsKey) }
    }

    public var state: RotationState {
        get { read(Self.stateKey) ?? RotationState() }
        set { write(newValue, Self.stateKey) }
    }

    private func read<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}
