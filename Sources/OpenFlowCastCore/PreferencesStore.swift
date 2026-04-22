import Foundation

public protocol PreferencesStoring {
    func load() -> AppPreferences
    func save(_ preferences: AppPreferences)
}

public final class PreferencesStore: PreferencesStoring {
    private enum Keys {
        static let preferences = "openflowcast.preferences"
    }

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> AppPreferences {
        guard let data = defaults.data(forKey: Keys.preferences),
              let preferences = try? decoder.decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return preferences
    }

    public func save(_ preferences: AppPreferences) {
        guard let data = try? encoder.encode(preferences) else {
            return
        }
        defaults.set(data, forKey: Keys.preferences)
    }
}
