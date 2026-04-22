import Foundation

public struct RestorableSessionState: Codable, Equatable {
    public var lastMediaPath: String?
    public var lastDeviceID: String?
    public var wasPlaying: Bool

    public init(lastMediaPath: String? = nil, lastDeviceID: String? = nil, wasPlaying: Bool = false) {
        self.lastMediaPath = lastMediaPath
        self.lastDeviceID = lastDeviceID
        self.wasPlaying = wasPlaying
    }
}

public final class SessionRestorationService {
    private let defaults: UserDefaults
    private let key = "openflowcast.sessionState"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func save(state: RestorableSessionState) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(state) {
            defaults.set(data, forKey: key)
        }
    }

    public func restore() -> RestorableSessionState {
        guard let data = defaults.data(forKey: key) else { return RestorableSessionState() }
        let decoder = JSONDecoder()
        return (try? decoder.decode(RestorableSessionState.self, from: data)) ?? RestorableSessionState()
    }
}
