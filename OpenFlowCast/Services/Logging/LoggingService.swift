import Combine
import Foundation

protocol LoggingServiceProtocol: AnyObject {
    var entriesPublisher: AnyPublisher<[LogEntry], Never> { get }
    var currentEntries: [LogEntry] { get }
    var logFileURL: URL? { get }

    func log(_ level: LogLevel, category: String, _ message: String)
    func clear()
    func formattedEntries(minimumLevel: LogLevel) -> String
    func exportEntries(to url: URL, minimumLevel: LogLevel) throws
}

final class LoggingService: ObservableObject, LoggingServiceProtocol {
    private let store: DiagnosticLogStore

    init(maximumEntries: Int = 500) {
        self.store = DiagnosticLogStore(maximumEntries: maximumEntries)
    }

    var entriesPublisher: AnyPublisher<[LogEntry], Never> {
        store.entriesPublisher
    }

    var currentEntries: [LogEntry] {
        store.currentEntries
    }

    var logFileURL: URL? {
        store.logFileURL
    }

    func log(_ level: LogLevel, category: String, _ message: String) {
        store.append(LogEntry(level: level, category: category, message: message))
    }

    func clear() {
        store.clear()
    }

    func formattedEntries(minimumLevel: LogLevel) -> String {
        store.formattedEntries(minimumLevel: minimumLevel)
    }

    func exportEntries(to url: URL, minimumLevel: LogLevel) throws {
        try store.exportEntries(to: url, minimumLevel: minimumLevel)
    }
}

final class DiagnosticLogStore {
    @Published private(set) var entries: [LogEntry] = []

    private let maximumEntries: Int
    private let writer: LogFileWriter?

    init(maximumEntries: Int, writer: LogFileWriter? = LogFileWriter()) {
        self.maximumEntries = maximumEntries
        self.writer = writer
    }

    var entriesPublisher: AnyPublisher<[LogEntry], Never> {
        $entries.eraseToAnyPublisher()
    }

    var currentEntries: [LogEntry] {
        entries
    }

    var logFileURL: URL? {
        writer?.logFileURL
    }

    func append(_ entry: LogEntry) {
        writer?.append(entry)

        DispatchQueue.main.async {
            self.entries.append(entry)

            if self.entries.count > self.maximumEntries {
                self.entries.removeFirst(self.entries.count - self.maximumEntries)
            }
        }
    }

    func clear() {
        DispatchQueue.main.async {
            self.entries.removeAll()
        }
    }

    func formattedEntries(minimumLevel: LogLevel) -> String {
        filteredEntries(minimumLevel: minimumLevel)
            .map { "\($0.formattedTimestamp) [\($0.level.rawValue)] \($0.category): \($0.message)" }
            .joined(separator: "\n")
    }

    func exportEntries(to url: URL, minimumLevel: LogLevel) throws {
        let data = formattedEntries(minimumLevel: minimumLevel).data(using: .utf8) ?? Data()
        try data.write(to: url, options: .atomic)
    }

    private func filteredEntries(minimumLevel: LogLevel) -> [LogEntry] {
        entries.filter { $0.level.severity >= minimumLevel.severity }
    }
}

final class LogFileWriter {
    private let queue = DispatchQueue(label: "OpenFlowCast.LogFileWriter")
    let logFileURL: URL

    init?() {
        let fileManager = FileManager.default

        guard let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directoryURL = appSupportURL
            .appendingPathComponent("OpenFlowCast", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
        let fileURL = directoryURL.appendingPathComponent("openflowcast.log")

        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)
            if !fileManager.fileExists(atPath: fileURL.path) {
                _ = fileManager.createFile(atPath: fileURL.path, contents: nil)
            }
        } catch {
            return nil
        }

        self.logFileURL = fileURL
    }

    func append(_ entry: LogEntry) {
        let line = "\(entry.formattedTimestamp) [\(entry.level.rawValue)] \(entry.category): \(entry.message)\n"

        queue.async {
            guard let data = line.data(using: .utf8) else { return }

            do {
                let handle = try FileHandle(forWritingTo: self.logFileURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                try? data.write(to: self.logFileURL, options: .atomic)
            }
        }
    }
}
