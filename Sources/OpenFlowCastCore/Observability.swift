import Foundation

public struct LogEntry: Codable, Equatable {
    public let timestamp: Date
    public let level: LogLevel
    public let category: String
    public let message: String

    public init(timestamp: Date = Date(), level: LogLevel, category: String, message: String) {
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.message = message
    }
}

public final class LogStore {
    private(set) var entries: [LogEntry] = []

    public init() {}

    public func append(_ entry: LogEntry) {
        entries.append(entry)
    }

    public func filtered(level: LogLevel) -> [LogEntry] {
        let ordered = LogLevel.allCases
        guard let threshold = ordered.firstIndex(of: level) else { return entries }
        return entries.filter { entry in
            guard let index = ordered.firstIndex(of: entry.level) else { return false }
            return index <= threshold
        }
    }

    public func export(to url: URL) throws {
        let formatter = ISO8601DateFormatter()
        let rendered = entries.map { "[\(formatter.string(from: $0.timestamp))] [\($0.level.rawValue.uppercased())] [\($0.category)] \($0.message)" }.joined(separator: "\n")
        try rendered.write(to: url, atomically: true, encoding: .utf8)
    }
}

public final class DiagnosticBundleService {
    public init() {}

    public func createBundle(at directory: URL, appVersion: String, dependencyStatus: DependencyStatus, sessionState: RestorableSessionState, logs: [LogEntry]) throws -> URL {
        let bundle = directory.appendingPathComponent("OpenFlowCast-Diagnostics-\(Int(Date().timeIntervalSince1970))", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)

        let appInfo = "app_version=\(appVersion)\nos=\(ProcessInfo.processInfo.operatingSystemVersionString)\n"
        try appInfo.write(to: bundle.appendingPathComponent("app-info.txt"), atomically: true, encoding: .utf8)

        let deps = "ffmpeg=\(dependencyStatus.ffmpegPath ?? "missing")\nffprobe=\(dependencyStatus.ffprobePath ?? "missing")\nissues=\(dependencyStatus.issues)\n"
        try deps.write(to: bundle.appendingPathComponent("dependency-status.txt"), atomically: true, encoding: .utf8)

        let sessionData = try JSONEncoder().encode(sessionState)
        try sessionData.write(to: bundle.appendingPathComponent("session.json"))

        let logStore = LogStore()
        logs.forEach { logStore.append($0) }
        try logStore.export(to: bundle.appendingPathComponent("logs.txt"))

        return bundle
    }
}
