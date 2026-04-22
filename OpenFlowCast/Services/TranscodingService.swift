import Foundation

protocol TranscodingServiceProtocol: AnyObject {
    func startTranscoding(inputURL: URL, outputURL: URL) async throws
    func stopTranscoding()
}

enum TranscodingError: LocalizedError {
    case ffmpegNotFound
    case processAlreadyRunning
    case processFailed(code: Int32, output: String)

    var errorDescription: String? {
        switch self {
        case .ffmpegNotFound:
            return "ffmpeg introuvable dans le PATH."
        case .processAlreadyRunning:
            return "Un transcodage est déjà en cours."
        case .processFailed(let code, let output):
            return "Transcodage ffmpeg échoué (\(code)): \(output)"
        }
    }
}

final class TranscodingService: TranscodingServiceProtocol {
    private let logger: LoggingServiceProtocol
    private let queue = DispatchQueue(label: "openflowcast.transcoding", qos: .userInitiated)

    private var process: Process?
    private var outputTask: Task<Void, Never>?

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func startTranscoding(inputURL: URL, outputURL: URL) async throws {
        if process != nil {
            throw TranscodingError.processAlreadyRunning
        }

        let ffmpegURL = try findExecutable(named: "ffmpeg")

        try? FileManager.default.removeItem(at: outputURL)

        let process = Process()
        process.executableURL = ffmpegURL
        process.arguments = [
            "-y",
            "-i", inputURL.path,
            "-c:v", "libx264",
            "-preset", "veryfast",
            "-profile:v", "high",
            "-level", "4.1",
            "-pix_fmt", "yuv420p",
            "-c:a", "aac",
            "-b:a", "192k",
            "-movflags", "+faststart",
            outputURL.path
        ]

        let stdErr = Pipe()
        process.standardError = stdErr
        process.standardOutput = Pipe()

        self.process = process

        outputTask = Task.detached { [weak self] in
            guard let self else { return }
            for try await line in stdErr.fileHandleForReading.bytes.lines {
                if !line.isEmpty {
                    self.logger.info("ffmpeg: \(line)")
                }
            }
        }

        logger.info("Transcoding: démarrage ffmpeg")

        try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { [weak self] process in
                self?.process = nil
                self?.outputTask?.cancel()
                if process.terminationStatus == 0 {
                    self?.logger.info("Transcoding: terminé avec succès")
                    continuation.resume()
                } else {
                    continuation.resume(throwing: TranscodingError.processFailed(code: process.terminationStatus, output: "Voir logs ffmpeg"))
                }
            }

            queue.async {
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: TranscodingError.ffmpegNotFound)
                }
            }
        }
    }

    func stopTranscoding() {
        guard let process else { return }
        logger.warning("Transcoding: arrêt demandé")
        process.terminate()
        self.process = nil
        outputTask?.cancel()
    }

    private func findExecutable(named executable: String) throws -> URL {
        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for path in envPath.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(path)).appendingPathComponent(executable)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        throw TranscodingError.ffmpegNotFound
    }
}
