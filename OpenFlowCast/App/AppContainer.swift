import Foundation

@MainActor
final class AppContainer {
    let logger: LoggingService
    let mediaInspector: MediaInspectorProtocol
    let subtitleService: SubtitleServiceProtocol
    let deviceDiscovery: DeviceDiscoveryServiceProtocol
    let castTransport: CastTransportProtocol
    let streamPreparation: StreamPreparationServiceProtocol
    let playbackControl: PlaybackControlServiceProtocol

    init() {
        let logger = LoggingService()
        let castTransport = MockCastTransport()
        let transcoding = FFmpegTranscodingService(logger: logger)

        self.logger = logger
        self.mediaInspector = FFProbeMediaInspector(logger: logger)
        self.subtitleService = SubtitleService()
        self.deviceDiscovery = BonjourDeviceDiscoveryService()
        self.castTransport = castTransport
        self.streamPreparation = LocalHTTPStreamPreparationService(transcoder: transcoding, logger: logger)
        self.playbackControl = PlaybackControlService(transport: castTransport)
    }
}
