import Foundation

public final class RecentFilesStore {
    private let defaults: UserDefaults
    private let key = "openflowcast.recentFiles"
    private let maxEntries: Int

    public init(defaults: UserDefaults = .standard, maxEntries: Int = 20) {
        self.defaults = defaults
        self.maxEntries = maxEntries
    }

    public func add(_ path: String) {
        var current = list()
        current.removeAll { $0 == path }
        current.insert(path, at: 0)
        defaults.set(Array(current.prefix(maxEntries)), forKey: key)
    }

    public func list() -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}
