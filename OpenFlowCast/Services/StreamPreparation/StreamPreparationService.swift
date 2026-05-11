import Foundation
import Combine

protocol StreamPreparationServiceProtocol {
    var transcodingProgressPublisher: AnyPublisher<TranscodingJob, Never> { get }

    func prepare(
        media: MediaFile,
        metadata: MediaMetadata,
        audioTrack: AudioTrackSelection?,
        subtitle: SubtitleTrack?,
        decision: PlaybackDecision
    ) async throws -> PreparedStream

    func stop()
}

final class StreamPreparationService: StreamPreparationServiceProtocol {
    private let httpServer: HTTPStreamingServerProtocol
    private let transcodingService: TranscodingServiceProtocol
    private let logger: LoggingServiceProtocol
    private var activeTranscodingJob: TranscodingJob?

    init(
        httpServer: HTTPStreamingServerProtocol,
        transcodingService: TranscodingServiceProtocol,
        logger: LoggingServiceProtocol
    ) {
        self.httpServer = httpServer
        self.transcodingService = transcodingService
        self.logger = logger
    }

    var transcodingProgressPublisher: AnyPublisher<TranscodingJob, Never> {
        transcodingService.progressPublisher
    }

    func prepare(
        media: MediaFile,
        metadata: MediaMetadata,
        audioTrack: AudioTrackSelection?,
        subtitle: SubtitleTrack?,
        decision: PlaybackDecision
    ) async throws -> PreparedStream {
        try httpServer.start()
        logger.log(.info, category: "StreamPreparation", "HTTP server started for stream publishing")

        let subtitleURL = try subtitle.map {
            try httpServer.registerFile($0.url, routePrefix: "subtitles", suggestedName: $0.url.lastPathComponent)
        }

        switch decision {
        case .directPlay:
            logger.log(.info, category: "StreamPreparation", "Preparing direct HTTP stream")
            let mediaURL = try httpServer.registerFile(media.url, routePrefix: "media", suggestedName: media.displayName)
            logger.log(.info, category: "StreamPreparation", "Direct stream ready at \(mediaURL.absoluteString)")
            logger.log(.info, category: "HTTPServer", "Publishing stream at \(mediaURL.absoluteString)")

            return PreparedStream(
                mode: .directPlay,
                mediaURL: mediaURL,
                subtitleURL: subtitleURL,
                metadata: metadata,
                decision: decision,
                transcodingJob: nil
            )

        case .needsTranscoding:
            logger.log(.info, category: "StreamPreparation", "Preparing HLS transcoding stream")
            logger.log(.debug, category: "StreamPreparation", "Decision reasons: \(decision.reasons.joined(separator: "; "))")
            logger.log(.info, category: "Transcoding", "Starting transcoding job")
            let job = try await transcodingService.startTranscoding(input: media.url, metadata: metadata, audioTrack: audioTrack, subtitle: subtitle)
            activeTranscodingJob = job
            let playlistURL = try httpServer.registerDirectory(
                job.outputDirectory,
                routePrefix: "hls",
                routeName: job.id.uuidString,
                indexFileName: job.playlistFile.lastPathComponent
            )
            logger.log(.info, category: "StreamPreparation", "HLS stream ready at \(playlistURL.absoluteString)")
            logger.log(.info, category: "HTTPServer", "Publishing stream at \(playlistURL.absoluteString)")

            return PreparedStream(
                mode: .transcoded,
                mediaURL: playlistURL,
                subtitleURL: subtitleURL,
                metadata: metadata,
                decision: decision,
                transcodingJob: job
            )

        case let .unsupported(reasons):
            throw OpenFlowCastError.unsupportedMedia(reasons)
        }
    }

    func stop() {
        httpServer.stop()
        if let activeTranscodingJob {
            transcodingService.cleanup(job: activeTranscodingJob)
            self.activeTranscodingJob = nil
        }
    }
}
