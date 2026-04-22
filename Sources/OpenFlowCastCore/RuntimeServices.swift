import Foundation

public final class ProcessSupervisor {
    private var runningProcesses: [UUID: Process] = [:]
    private let lock = NSLock()

    public init() {}

    @discardableResult
    public func launch(executablePath: String, arguments: [String]) throws -> UUID {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        let id = UUID()

        lock.lock()
        runningProcesses[id] = process
        lock.unlock()

        try process.run()
        return id
    }

    public func terminate(id: UUID) {
        lock.lock()
        let process = runningProcesses[id]
        runningProcesses[id] = nil
        lock.unlock()

        process?.terminate()
    }

    public func terminateAll() {
        lock.lock()
        let processes = runningProcesses.values
        runningProcesses.removeAll()
        lock.unlock()
        processes.forEach { $0.terminate() }
    }
}

public final class TemporaryFilesManager {
    private let rootDirectory: URL

    public init(rootDirectory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("OpenFlowCast", isDirectory: true)) {
        self.rootDirectory = rootDirectory
    }

    public func createTemporaryFile(named: String) throws -> URL {
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let fileURL = rootDirectory.appendingPathComponent(named)
        _ = FileManager.default.createFile(atPath: fileURL.path, contents: Data(), attributes: nil)
        return fileURL
    }

    public func cleanup() {
        try? FileManager.default.removeItem(at: rootDirectory)
    }
}

public struct ResourceCleanupService {
    private let processSupervisor: ProcessSupervisor
    private let temporaryFilesManager: TemporaryFilesManager

    public init(processSupervisor: ProcessSupervisor, temporaryFilesManager: TemporaryFilesManager) {
        self.processSupervisor = processSupervisor
        self.temporaryFilesManager = temporaryFilesManager
    }

    public func runGlobalCleanup() {
        processSupervisor.terminateAll()
        temporaryFilesManager.cleanup()
    }
}
