import Foundation

@MainActor
public final class SettingsViewModel {
    private let store: PreferencesStoring
    public private(set) var preferences: AppPreferences

    public init(store: PreferencesStoring) {
        self.store = store
        self.preferences = store.load()
    }

    public func update(_ mutate: (inout AppPreferences) -> Void) {
        var copy = preferences
        mutate(&copy)
        preferences = copy
        store.save(copy)
    }

    public func resetToDefaults() {
        preferences = AppPreferences()
        store.save(preferences)
    }
}
