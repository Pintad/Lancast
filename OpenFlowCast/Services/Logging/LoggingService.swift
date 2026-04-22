import Foundation

struct LogEntry: Identifiable, Equatable {
    enum Level: String {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERROR"
    }

    let id: UUID = UUID()
    let date: Date
    let level: Level
    let message: String
}

final class LoggingService: LoggingServiceProtocol, ObservableObject {
    @Published private(set) var entries: [LogEntry] = []

    func info(_ message: String) {
        append(level: .info, message: message)
    }

    func warning(_ message: String) {
        append(level: .warning, message: message)
    }

    func error(_ message: String) {
        append(level: .error, message: message)
    }

    private func append(level: LogEntry.Level, message: String) {
        DispatchQueue.main.async {
            self.entries.append(LogEntry(date: Date(), level: level, message: message))
        }
    }
}
