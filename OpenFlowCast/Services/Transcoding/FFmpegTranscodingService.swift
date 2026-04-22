import Foundation

final class FFmpegTranscodingService: TranscodingServiceProtocol {
    private let logger: LoggingServiceProtocol
    private var process: Process?

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func startTranscoding(inputURL: URL) throws {
        stop()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["ffmpeg", "-re", "-i", inputURL.path, "-f", "matroska", "pipe:1"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        logger.info("Transcodage ffmpeg démarré: \(inputURL.lastPathComponent)")
        self.process = process
    }

    func stop() {
        process?.terminate()
        process = nil
    }
}
