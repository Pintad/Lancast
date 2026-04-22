import Foundation
import AVFoundation

@MainActor
final class AppState: ObservableObject {
    @Published var currentFile: URL?
    @Published var mediaInfo: MediaFile?
    @Published var playbackMode: PlaybackMode?
    @Published var castState: CastState = .idle
    @Published var logs: [LogEntry] = []
    @Published var pipelineStatus: String = "Idle"
    @Published var localPlayer: AVPlayer = AVPlayer()

    let mediaInspector: MediaInspectorServiceProtocol
    let decisionService: PlaybackDecisionServiceProtocol
    let transcodingService: TranscodingServiceProtocol
    let streamingServer: LocalStreamingServerProtocol
    let castTransport: CastTransportProtocol
    let logger: LoggingServiceProtocol

    init(
        mediaInspector: MediaInspectorServiceProtocol,
        decisionService: PlaybackDecisionServiceProtocol,
        transcodingService: TranscodingServiceProtocol,
        streamingServer: LocalStreamingServerProtocol,
        castTransport: CastTransportProtocol,
        logger: LoggingServiceProtocol
    ) {
        self.mediaInspector = mediaInspector
        self.decisionService = decisionService
        self.transcodingService = transcodingService
        self.streamingServer = streamingServer
        self.castTransport = castTransport
        self.logger = logger

        logger.addObserver { [weak self] entry in
            Task { @MainActor in
                self?.logs.append(entry)
            }
        }
    }
}
