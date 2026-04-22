import Foundation
import AppKit

@MainActor
final class MainViewModel: ObservableObject {
    @Published var selectedFileURL: URL?
    @Published var selectedSubtitleURL: URL?
    @Published var mediaInfo: MediaInfo?
    @Published var devices: [CastDevice] = []
    @Published var selectedDeviceID: CastDevice.ID?
    @Published var sessionState: SessionState = .idle
    @Published var isBusy = false
    @Published var volume: Double = 0.8

    let logger: LoggingService

    private let mediaInspector: MediaInspectorProtocol
    private let subtitleService: SubtitleServiceProtocol
    private let discovery: DeviceDiscoveryServiceProtocol
    private let castTransport: CastTransportProtocol
    private let streamPreparation: StreamPreparationServiceProtocol
    private let playbackControl: PlaybackControlServiceProtocol

    init(container: AppContainer) {
        self.logger = container.logger
        self.mediaInspector = container.mediaInspector
        self.subtitleService = container.subtitleService
        self.discovery = container.deviceDiscovery
        self.castTransport = container.castTransport
        self.streamPreparation = container.streamPreparation
        self.playbackControl = container.playbackControl

        discovery.onDevicesChanged = { [weak self] devices in
            Task { @MainActor in
                self?.devices = devices
            }
        }
        discovery.startBrowsing()
        logger.info("Découverte appareils démarrée")
    }

    deinit {
        discovery.stopBrowsing()
        streamPreparation.stop()
    }

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .video]
        if panel.runModal() == .OK, let url = panel.url {
            Task { await selectMedia(url: url) }
        }
    }

    func openSubtitlePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedFileTypes = ["srt"]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                _ = try subtitleService.loadSubtitle(url: url)
                selectedSubtitleURL = url
                logger.info("Sous-titre sélectionné: \(url.lastPathComponent)")
            } catch {
                logger.error(error.localizedDescription)
            }
        }
    }

    func selectMedia(url: URL) async {
        selectedFileURL = url
        sessionState = .preparing
        isBusy = true
        do {
            mediaInfo = try await mediaInspector.inspectMedia(at: url)
            sessionState = .ready
        } catch {
            sessionState = .failed
            logger.error(error.localizedDescription)
        }
        isBusy = false
    }

    func cast() async {
        guard let selectedFileURL,
              let mediaInfo,
              let device = devices.first(where: { $0.id == selectedDeviceID }) else {
            logger.warning("Cast impossible: média ou appareil manquant")
            return
        }

        sessionState = .preparing
        do {
            let decision = streamPreparation.decide(mediaInfo: mediaInfo)
            switch decision {
            case let .directPlay(reason): logger.info("Direct Play: \(reason)")
            case let .needsTranscoding(reason): logger.info("Transcoding: \(reason)")
            }

            let streamURL = try await streamPreparation.prepareStream(for: selectedFileURL, decision: decision)
            try await castTransport.connect(to: device)
            let subtitle = try selectedSubtitleURL.map { try subtitleService.loadSubtitle(url: $0) }
            try await castTransport.load(mediaURL: streamURL, subtitle: subtitle)
            try await playbackControl.play()
            sessionState = .casting
            logger.info("Casting démarré vers \(device.name)")
        } catch {
            sessionState = .failed
            logger.error(error.localizedDescription)
        }
    }

    func play() async { await executePlayback { try await $0.play() } }
    func pause() async {
        await executePlayback {
            try await $0.pause()
            self.sessionState = .paused
        }
    }
    func stop() async {
        await executePlayback {
            try await $0.stop()
            self.sessionState = .stopped
        }
    }

    func applyVolume() async {
        await executePlayback {
            try await $0.setVolume(Float(volume))
            self.logger.info("Volume appliqué: \(String(format: "%.2f", self.volume))")
        }
    }

    private func executePlayback(_ operation: @escaping (PlaybackControlServiceProtocol) async throws -> Void) async {
        do {
            try await operation(playbackControl)
        } catch {
            logger.error(error.localizedDescription)
            sessionState = .failed
        }
    }
}

extension MainViewModel {
    static var preview: MainViewModel {
        let container = AppContainer()
        let vm = MainViewModel(container: container)
        vm.selectedFileURL = URL(filePath: "/Users/demo/Movies/trailer.mp4")
        vm.mediaInfo = MediaInfo(
            container: "mp4",
            videoCodec: "h264",
            audioCodec: "aac",
            durationSeconds: 402,
            bitrate: 3_500_000,
            width: 1920,
            height: 1080,
            hasSubtitles: false,
            tracks: []
        )
        vm.devices = [
            CastDevice(name: "Salon TV", host: "salon-tv.local", port: 8009),
            CastDevice(name: "Bureau TV", host: "bureau-tv.local", port: 8009)
        ]
        vm.selectedDeviceID = vm.devices.first?.id
        vm.sessionState = .ready
        vm.logger.info("Preview initialized")
        return vm
    }
}
