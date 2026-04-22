import Foundation

protocol MediaInspectorServiceProtocol {
    func inspectMedia(at fileURL: URL) async throws -> MediaFile
}

enum MediaInspectorError: LocalizedError {
    case ffprobeNotFound
    case invalidInputFile
    case processFailed(code: Int32, output: String)
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .ffprobeNotFound:
            return "ffprobe introuvable dans le PATH."
        case .invalidInputFile:
            return "Le fichier média est invalide ou introuvable."
        case .processFailed(let code, let output):
            return "ffprobe a échoué (code \(code)): \(output)"
        case .invalidJSON:
            return "Impossible de parser la sortie JSON de ffprobe."
        }
    }
}

final class MediaInspectorService: MediaInspectorServiceProtocol {
    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func inspectMedia(at fileURL: URL) async throws -> MediaFile {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            logger.error("MediaInspector: fichier absent \(fileURL.path)")
            throw MediaInspectorError.invalidInputFile
        }

        let ffprobeURL = try findExecutable(named: "ffprobe")
        logger.info("MediaInspector: lancement ffprobe sur \(fileURL.lastPathComponent)")

        let output = try await runFFProbe(ffprobeURL: ffprobeURL, input: fileURL)
        let data = Data(output.utf8)

        let decoded: FFProbeResponse
        do {
            decoded = try JSONDecoder().decode(FFProbeResponse.self, from: data)
        } catch {
            logger.error("MediaInspector: JSON invalide - \(error.localizedDescription)")
            throw MediaInspectorError.invalidJSON
        }

        let videoTracks = decoded.streams
            .filter { $0.codecType == "video" }
            .map {
                VideoTrack(
                    id: $0.index.map(String.init) ?? UUID().uuidString,
                    codec: $0.codecName,
                    width: $0.width,
                    height: $0.height,
                    bitrate: $0.bitRateInt,
                    frameRate: $0.avgFrameRateValue
                )
            }

        let audioTracks = decoded.streams
            .filter { $0.codecType == "audio" }
            .map {
                AudioTrack(
                    id: $0.index.map(String.init) ?? UUID().uuidString,
                    codec: $0.codecName,
                    channels: $0.channels,
                    sampleRate: $0.sampleRateInt,
                    bitrate: $0.bitRateInt,
                    language: $0.tags?.language
                )
            }

        let subtitleTracks = decoded.streams
            .filter { $0.codecType == "subtitle" }
            .map {
                SubtitleTrack(
                    id: $0.index.map(String.init) ?? UUID().uuidString,
                    codec: $0.codecName,
                    language: $0.tags?.language,
                    title: $0.tags?.title
                )
            }

        return MediaFile(
            url: fileURL,
            container: decoded.format?.formatName,
            duration: decoded.format?.durationDouble,
            overallBitrate: decoded.format?.bitRateInt,
            videoTracks: videoTracks,
            audioTracks: audioTracks,
            subtitleTracks: subtitleTracks
        )
    }

    private func findExecutable(named executable: String) throws -> URL {
        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        for path in envPath.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(path)).appendingPathComponent(executable)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        logger.error("MediaInspector: exécutable \(executable) introuvable")
        throw MediaInspectorError.ffprobeNotFound
    }

    private func runFFProbe(ffprobeURL: URL, input: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = ffprobeURL
            process.arguments = [
                "-v", "error",
                "-show_streams",
                "-show_format",
                "-print_format", "json",
                input.path
            ]

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            process.terminationHandler = { process in
                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

                let out = String(data: outData, encoding: .utf8) ?? ""
                let err = String(data: errData, encoding: .utf8) ?? ""

                if process.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else {
                    continuation.resume(throwing: MediaInspectorError.processFailed(code: process.terminationStatus, output: err))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: MediaInspectorError.ffprobeNotFound)
            }
        }
    }
}

private struct FFProbeResponse: Decodable {
    let streams: [FFProbeStream]
    let format: FFProbeFormat?
}

private struct FFProbeStream: Decodable {
    let index: Int?
    let codecName: String?
    let codecType: String?
    let width: Int?
    let height: Int?
    let channels: Int?
    let sampleRate: String?
    let bitRate: String?
    let avgFrameRate: String?
    let tags: FFProbeTags?

    var sampleRateInt: Int? { sampleRate.flatMap(Int.init) }
    var bitRateInt: Int? { bitRate.flatMap(Int.init) }

    var avgFrameRateValue: Double? {
        guard let avgFrameRate else { return nil }
        let parts = avgFrameRate.split(separator: "/")
        guard parts.count == 2,
              let numerator = Double(parts[0]),
              let denominator = Double(parts[1]),
              denominator != 0 else {
            return nil
        }
        return numerator / denominator
    }

    enum CodingKeys: String, CodingKey {
        case index
        case codecName = "codec_name"
        case codecType = "codec_type"
        case width
        case height
        case channels
        case sampleRate = "sample_rate"
        case bitRate = "bit_rate"
        case avgFrameRate = "avg_frame_rate"
        case tags
    }
}

private struct FFProbeTags: Decodable {
    let language: String?
    let title: String?
}

private struct FFProbeFormat: Decodable {
    let formatName: String?
    let duration: String?
    let bitRate: String?

    var durationDouble: Double? { duration.flatMap(Double.init) }
    var bitRateInt: Int? { bitRate.flatMap(Int.init) }

    enum CodingKeys: String, CodingKey {
        case formatName = "format_name"
        case duration
        case bitRate = "bit_rate"
    }
}
