import Foundation

final class FFProbeMediaInspector: MediaInspectorProtocol {
    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func inspectMedia(at url: URL) async throws -> MediaInfo {
        logger.info("Inspection média démarrée: \(url.lastPathComponent)")

        let output = try await runFFProbe(url: url)
        let decoded: FFProbeOutput

        do {
            decoded = try JSONDecoder().decode(FFProbeOutput.self, from: output)
        } catch {
            throw MediaInspectionError.invalidJSON
        }

        let videoTrack = decoded.streams.first(where: { $0.isVideo })
        let audioTrack = decoded.streams.first(where: { $0.isAudio })

        let mediaInfo = MediaInfo(
            container: decoded.format.formatName ?? "unknown",
            videoCodec: videoTrack?.codecName,
            audioCodec: audioTrack?.codecName,
            durationSeconds: Double(decoded.format.duration ?? ""),
            bitrate: Int(decoded.format.bitRate ?? ""),
            width: videoTrack?.width,
            height: videoTrack?.height,
            hasSubtitles: decoded.streams.contains(where: { $0.isSubtitle }),
            tracks: decoded.streams
        )

        logger.info("Inspection média terminée: container=\(mediaInfo.container), video=\(mediaInfo.videoCodec ?? "n/a"), audio=\(mediaInfo.audioCodec ?? "n/a")")
        return mediaInfo
    }

    private func runFFProbe(url: URL) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/env")
            process.arguments = [
                "ffprobe",
                "-v", "error",
                "-show_entries", "format=format_name,duration,bit_rate:stream=index,codec_type,codec_name,width,height,channels,sample_rate:stream_tags=language",
                "-print_format", "json",
                url.path
            ]

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: MediaInspectionError.ffprobeNotFound)
                return
            }

            process.terminationHandler = { p in
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()

                if p.terminationStatus == 0 {
                    continuation.resume(returning: outData)
                } else {
                    let err = String(data: errData, encoding: .utf8) ?? "unknown"
                    continuation.resume(throwing: MediaInspectionError.processFailed(err))
                }
            }
        }
    }
}
