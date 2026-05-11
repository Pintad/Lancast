import Foundation

struct ProcessResult {
    let status: Int32
    let standardOutput: Data
    let standardError: Data

    var standardOutputText: String {
        String(data: standardOutput, encoding: .utf8) ?? ""
    }

    var standardErrorText: String {
        String(data: standardError, encoding: .utf8) ?? ""
    }
}

enum ProcessRunner {
    static func run(executableURL: URL, arguments: [String]) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let outputPipe = Pipe()
            let errorPipe = Pipe()

            process.executableURL = executableURL
            process.arguments = arguments
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            process.terminationHandler = { process in
                let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
                let error = errorPipe.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(
                    returning: ProcessResult(
                        status: process.terminationStatus,
                        standardOutput: output,
                        standardError: error
                    )
                )
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

