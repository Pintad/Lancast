import Combine
import Foundation

enum PreviewData {
    @MainActor
    static func makeMainViewModel() -> MainViewModel {
        let logger = LoggingService()
        let streamPreparationService = PreviewStreamPreparationService()
        let sessionManager = PlaybackSessionManager(
            mediaInspector: PreviewMediaInspector(),
            subtitleService: PreviewSubtitleService(),
            compatibilityAnalyzer: PreviewCompatibilityAnalyzer(),
            streamPreparationService: streamPreparationService,
            logger: logger
        )
        let sleepPreventer = SleepPreventer(logger: logger)
        let viewModel = MainViewModel(
            sessionManager: sessionManager,
            deviceDiscoveryService: PreviewDeviceDiscoveryService(),
            playbackControlService: PlaybackControlService(castTransport: MockCastTransport(logger: logger)),
            sleepPreventer: sleepPreventer,
            logger: logger
        )

        Task { @MainActor in
            viewModel.mediaFile = MediaFile(url: URL(fileURLWithPath: "/Users/demo/Movies/sample.mp4"))
            viewModel.metadata = sampleMetadata
            viewModel.audioTracks = sampleMetadata.audioStreams.map { AudioTrackSelection(stream: $0) }
            viewModel.selectedAudioTrackID = viewModel.audioTracks.first?.id
            viewModel.subtitleTracks = [.none] + sampleSubtitles.map { SubtitleTrackSelection(id: "external-\($0.id.uuidString)", kind: .externalSRT($0)) }
            viewModel.subtitles = sampleSubtitles
            viewModel.selectedSubtitleTrackID = SubtitleTrackSelection.none.id
            viewModel.selectedSubtitleID = nil
            viewModel.devices = sampleDevices
            viewModel.selectedDeviceID = sampleDevices.first?.id
            viewModel.decision = .directPlay
            viewModel.compatibilityReport = PlaybackCompatibilityReport(mode: .directPlay, reasons: [])
            viewModel.sessionState = .ready
            logger.log(.info, category: "Preview", "Preview data loaded")
        }

        return viewModel
    }

    static let sampleDevices = [
        PlaybackDevice(
            id: "living-room",
            name: "Living Room TV",
            bonjourName: "Living Room TV",
            host: "192.168.1.42",
            port: 8009,
            modelName: "Chromecast",
            type: .googleCast,
            isAvailable: true,
            discoveryState: .ready,
            lastSeen: Date(),
            lastError: nil
        ),
        PlaybackDevice(
            id: "mock",
            name: "Mock Receiver",
            bonjourName: nil,
            host: "127.0.0.1",
            port: nil,
            modelName: "Development",
            type: .developmentMock,
            isAvailable: true,
            discoveryState: .ready,
            lastSeen: Date(),
            lastError: nil
        )
    ]

    static let sampleMetadata = MediaMetadata(
        fileURL: URL(fileURLWithPath: "/Users/demo/Movies/sample.mp4"),
        container: "mov,mp4,m4a,3gp,3g2,mj2",
        duration: 5420,
        bitrate: 4_500_000,
        streams: [
            MediaStream(
                index: 0,
                type: .video,
                codecName: "h264",
                codecLongName: "H.264 / AVC / MPEG-4 AVC",
                language: nil,
                title: "Main Video",
                bitrate: 4_000_000,
                width: 1920,
                height: 1080,
                channels: nil,
                sampleRate: nil,
                duration: 5420
            ),
            MediaStream(
                index: 1,
                type: .audio,
                codecName: "aac",
                codecLongName: "AAC",
                language: "eng",
                title: "English Stereo",
                bitrate: 160_000,
                width: nil,
                height: nil,
                channels: 2,
                sampleRate: 48_000,
                duration: 5420
            ),
            MediaStream(
                index: 2,
                type: .audio,
                codecName: "ac3",
                codecLongName: "AC-3",
                language: "fra",
                title: "French Surround",
                bitrate: 384_000,
                width: nil,
                height: nil,
                channels: 6,
                sampleRate: 48_000,
                duration: 5420
            ),
            MediaStream(
                index: 3,
                type: .subtitle,
                codecName: "subrip",
                codecLongName: "SubRip subtitle",
                language: "eng",
                title: "English SDH",
                bitrate: nil,
                width: nil,
                height: nil,
                channels: nil,
                sampleRate: nil,
                duration: 5420
            )
        ]
    )

    static let sampleSubtitles = [
        SubtitleTrack(url: URL(fileURLWithPath: "/Users/demo/Movies/sample.en.srt"), language: "en", format: "srt")
    ]
}

private final class PreviewMediaInspector: MediaInspectorProtocol {
    func inspect(url: URL) async throws -> MediaMetadata {
        PreviewData.sampleMetadata
    }
}

private final class PreviewSubtitleService: SubtitleServiceProtocol {
    func discoverExternalSubtitles(for mediaURL: URL) async throws -> [SubtitleTrack] {
        PreviewData.sampleSubtitles
    }

    func makeSubtitle(from url: URL) throws -> SubtitleTrack {
        SubtitleTrack(url: url, language: "en", format: "srt")
    }
}

private final class PreviewDeviceDiscoveryService: DeviceDiscoveryServiceProtocol {
    private let subject = CurrentValueSubject<[PlaybackDevice], Never>(PreviewData.sampleDevices)
    private let statusSubject = CurrentValueSubject<DeviceDiscoveryStatus, Never>(.devicesFound(1))

    var devicesPublisher: AnyPublisher<[PlaybackDevice], Never> {
        subject.eraseToAnyPublisher()
    }

    var statusPublisher: AnyPublisher<DeviceDiscoveryStatus, Never> {
        statusSubject.eraseToAnyPublisher()
    }

    func start() {
        subject.send(PreviewData.sampleDevices)
        statusSubject.send(.devicesFound(1))
    }

    func refresh() {
        start()
    }

    func stop() {
        statusSubject.send(.idle)
    }
}

private final class PreviewCompatibilityAnalyzer: PlaybackCompatibilityAnalyzing {
    func evaluate(metadata: MediaMetadata, externalSubtitles: [SubtitleTrack]) -> PlaybackCompatibilityReport {
        PlaybackCompatibilityReport(mode: .directPlay, reasons: [])
    }
}

private final class PreviewStreamPreparationService: StreamPreparationServiceProtocol {
    var transcodingProgressPublisher: AnyPublisher<TranscodingJob, Never> {
        Empty().eraseToAnyPublisher()
    }

    func prepare(
        media: MediaFile,
        metadata: MediaMetadata,
        audioTrack: AudioTrackSelection?,
        subtitle: SubtitleTrack?,
        decision: PlaybackDecision
    ) async throws -> PreparedStream {
        PreparedStream(
            mode: .directPlay,
            mediaURL: URL(string: "http://192.168.1.10:49200/media/sample.mp4")!,
            subtitleURL: URL(string: "http://192.168.1.10:49200/subtitles/sample.en.srt"),
            metadata: metadata,
            decision: decision,
            transcodingJob: nil
        )
    }

    func stop() {}
}
