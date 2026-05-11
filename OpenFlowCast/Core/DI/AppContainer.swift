import Foundation

enum AppContainer {
    @MainActor
    static func makeMainViewModel() -> MainViewModel {
        let logger = LoggingService()
        let mediaInspector = FFprobeMediaInspector(logger: logger)
        let subtitleService = SubtitleService(logger: logger)
        let bonjourDiscovery = BonjourDeviceDiscoveryService(logger: logger)
        let developmentDiscovery = DevelopmentDeviceDiscoveryService(logger: logger)
        let discoveryService = HybridDeviceDiscoveryService(
            primary: bonjourDiscovery,
            development: developmentDiscovery
        )
        let compatibilityAnalyzer = PlaybackCompatibilityAnalyzer(logger: logger)
        let httpServer = LocalHTTPStreamingServer(logger: logger)
        let transcodingService = FFmpegTranscodingService(logger: logger)
        let streamPreparationService = StreamPreparationService(
            httpServer: httpServer,
            transcodingService: transcodingService,
            logger: logger
        )
        let castTransportFactory = CastTransportFactory(logger: logger)
        let sleepPreventer = SleepPreventer(logger: logger)
        let playbackControlService = PlaybackControlService(
            factory: castTransportFactory,
            logger: logger,
            sleepPreventer: sleepPreventer
        )
        let sessionManager = PlaybackSessionManager(
            mediaInspector: mediaInspector,
            subtitleService: subtitleService,
            compatibilityAnalyzer: compatibilityAnalyzer,
            streamPreparationService: streamPreparationService,
            logger: logger
        )

        logger.log(.info, category: "App", "OpenFlowCast started")

        return MainViewModel(
            sessionManager: sessionManager,
            deviceDiscoveryService: discoveryService,
            playbackControlService: playbackControlService,
            sleepPreventer: sleepPreventer,
            logger: logger
        )
    }
}
