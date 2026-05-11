import Foundation

protocol SubtitleServiceProtocol {
    func discoverExternalSubtitles(for mediaURL: URL) async throws -> [SubtitleTrack]
    func makeSubtitle(from url: URL) throws -> SubtitleTrack
}

final class SubtitleService: SubtitleServiceProtocol {
    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func discoverExternalSubtitles(for mediaURL: URL) async throws -> [SubtitleTrack] {
        let directory = mediaURL.deletingLastPathComponent()
        let baseName = mediaURL.deletingPathExtension().lastPathComponent
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )

        let subtitles = contents
            .filter { $0.pathExtension.lowercased() == "srt" }
            .filter { $0.deletingPathExtension().lastPathComponent.hasPrefix(baseName) }
            .map { SubtitleTrack(url: $0, language: Self.languageCode(from: $0), format: "srt") }

        logger.log(.info, category: "SubtitleService", "Found \(subtitles.count) external subtitle file(s)")
        return subtitles
    }

    func makeSubtitle(from url: URL) throws -> SubtitleTrack {
        guard url.pathExtension.lowercased() == "srt" else {
            throw OpenFlowCastError.subtitleFailed("Only .srt subtitles are supported in the MVP.")
        }

        return SubtitleTrack(url: url, language: Self.languageCode(from: url), format: "srt")
    }

    private static func languageCode(from url: URL) -> String? {
        let components = url.deletingPathExtension().lastPathComponent.split(separator: ".")
        guard let last = components.last, last.count == 2 || last.count == 3 else {
            return nil
        }

        return String(last)
    }
}

