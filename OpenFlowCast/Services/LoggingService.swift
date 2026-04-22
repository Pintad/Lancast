import Foundation

protocol LoggingServiceProtocol: AnyObject {
    func info(_ message: String)
    func warning(_ message: String)
    func error(_ message: String)
    func addObserver(_ observer: @escaping @Sendable (LogEntry) -> Void)
}

struct LogEntry: Identifiable, Sendable {
    enum Level: String, Sendable {
        case info
        case warning
        case error
    }

    let id = UUID()
    let date: Date
    let level: Level
    let message: String
}

final class LoggingService: LoggingServiceProtocol {
    static let shared = LoggingService()

    private let queue = DispatchQueue(label: "openflowcast.logging", qos: .utility)
    private var observers: [@Sendable (LogEntry) -> Void] = []

    func info(_ message: String) {
        log(level: .info, message: message)
    }

    func warning(_ message: String) {
        log(level: .warning, message: message)
    }

    func error(_ message: String) {
        log(level: .error, message: message)
    }

    func addObserver(_ observer: @escaping @Sendable (LogEntry) -> Void) {
        queue.async {
            self.observers.append(observer)
        }
    }

    private func log(level: LogEntry.Level, message: String) {
        let entry = LogEntry(date: Date(), level: level, message: message)
        queue.async {
            self.observers.forEach { $0(entry) }
        }
    }
}
