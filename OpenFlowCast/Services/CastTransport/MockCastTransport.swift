import Combine
import Foundation

struct MockCastTransportConfiguration {
    var connectionLatency: TimeInterval = 0.35
    var loadLatency: TimeInterval = 0.45
    var bufferingDuration: TimeInterval = 0.6
    var networkFailureRate: Double = 0
    var capabilities: CastDeviceCapabilities = .developmentDefault
}

final class MockCastTransport: CastTransportProtocol, @unchecked Sendable {
    @Published private var status: PlaybackStatus = .idle
    @Published private var sessionInfo: CastSessionInfo = .disconnected

    private let logger: LoggingServiceProtocol
    private let configuration: MockCastTransportConfiguration
    private var timer: Timer?
    private var loadedStream: PreparedStream?
    private var failNextNetworkCommand = false
    private var loseDeviceOnNextCommand = false

    init(logger: LoggingServiceProtocol, configuration: MockCastTransportConfiguration = MockCastTransportConfiguration()) {
        self.logger = logger
        self.configuration = configuration
    }

    var statusPublisher: AnyPublisher<PlaybackStatus, Never> {
        $status.eraseToAnyPublisher()
    }

    var sessionInfoPublisher: AnyPublisher<CastSessionInfo, Never> {
        $sessionInfo.eraseToAnyPublisher()
    }

    func connect(to device: PlaybackDevice) async throws {
        guard device.isAvailable else {
            let error = CastError.deviceUnavailable("\(device.name) is marked unavailable")
            await failSession(error)
            throw error
        }

        try await checkSimulatedFailure(command: "connect")
        logger.log(.info, category: "CastTransport", "Mock connect to \(device.name)")
        await updateStatus { status in
            status.state = .connecting
            status.device = device
            status.message = "Connecting"
        }
        await updateSession {
            $0.state = .connecting
            $0.transportKind = .mock
            $0.connectionState = .connecting
            $0.device = device
            $0.capabilities = configuration.capabilities
            $0.lastCommand = "connect"
            $0.message = "Connecting to mock receiver"
        }

        try await sleep(seconds: configuration.connectionLatency)

        await updateStatus {
            $0.state = .idle
            $0.message = "Connected to mock transport"
        }
        await updateSession {
            $0.state = .connected
            $0.connectionState = .connected
            $0.message = "Connected"
        }
    }

    func disconnect() async {
        logger.log(.info, category: "CastTransport", "Mock disconnect")
        await stopTicker()
        loadedStream = nil
        await updateStatus { status in
            status = .idle
        }
        await updateSession { session in
            session = .disconnected
            session.transportKind = .mock
            session.lastCommand = "disconnect"
            session.message = "Disconnected"
        }
    }

    func load(stream: PreparedStream) async throws {
        try await checkSimulatedFailure(command: "load")

        guard sessionInfo.device != nil else {
            throw CastError.notConnected
        }

        guard let scheme = stream.mediaURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              stream.mediaURL.host != nil else {
            let error = CastError.invalidMediaURL(stream.mediaURL)
            await failSession(error)
            throw error
        }

        logger.log(.info, category: "CastTransport", "Mock load \(stream.mediaURL.absoluteString)")
        loadedStream = stream
        await updateStatus { status in
            status.state = .buffering
            status.position = 0
            status.duration = stream.metadata.duration
            status.message = "Loading media"
        }
        await updateSession {
            $0.state = .loading
            $0.transportKind = .mock
            $0.loadedURL = stream.mediaURL
            $0.streamMode = stream.mode
            $0.mediaMetadata = CastMediaMetadata(
                title: stream.metadata.fileURL.lastPathComponent,
                contentType: stream.mode == .transcoded ? "application/vnd.apple.mpegurl" : "video/mp4",
                duration: stream.metadata.duration,
                streamMode: stream.mode,
                subtitleURL: stream.subtitleURL
            )
            $0.lastCommand = "load"
            $0.message = "Loading media URL"
        }

        try await sleep(seconds: configuration.loadLatency)
        await updateSession {
            $0.state = .buffering
            $0.message = "Buffering"
        }
        try await sleep(seconds: configuration.bufferingDuration)

        await updateStatus {
            $0.state = .playing
            $0.message = "Mock playback started"
        }
        await updateSession {
            $0.state = .playing
            $0.message = "Playing"
        }
        await startTicker()
    }

    func play() async throws {
        try await checkSimulatedFailure(command: "play")

        guard loadedStream != nil else {
            throw CastError.noLoadedMedia
        }

        logger.log(.info, category: "CastTransport", "Mock play")
        await updateStatus { $0.state = .playing }
        await updateSession {
            $0.state = .playing
            $0.lastCommand = "play"
            $0.message = "Playing"
        }
        await startTicker()
    }

    func pause() async throws {
        try await checkSimulatedFailure(command: "pause")

        logger.log(.info, category: "CastTransport", "Mock pause")
        await stopTicker()
        await updateStatus { $0.state = .paused }
        await updateSession {
            $0.state = .paused
            $0.lastCommand = "pause"
            $0.message = "Paused"
        }
    }

    func stop() async throws {
        try await checkSimulatedFailure(command: "stop")

        logger.log(.info, category: "CastTransport", "Mock stop")
        await stopTicker()
        await updateStatus {
            $0.state = .stopped
            $0.position = 0
        }
        await updateSession {
            $0.state = .stopped
            $0.connectionState = .connected
            $0.lastCommand = "stop"
            $0.message = "Stopped"
        }
    }

    func seek(to position: TimeInterval) async throws {
        try await checkSimulatedFailure(command: "seek")

        guard loadedStream != nil else {
            throw CastError.noLoadedMedia
        }

        let duration = status.duration ?? .greatestFiniteMagnitude
        let clampedPosition = min(max(0, position), duration)
        logger.log(.info, category: "CastTransport", "Mock seek to \(Int(clampedPosition))s")
        await updateStatus { $0.position = clampedPosition }
        await updateSession {
            $0.lastCommand = "seek"
            $0.message = "Seek to \(Int(clampedPosition))s"
        }
    }

    func setVolume(_ volume: Double) async throws {
        try await checkSimulatedFailure(command: "volume")

        let clampedVolume = min(max(volume, 0), 1)
        logger.log(.debug, category: "CastTransport", "Mock volume \(Int(clampedVolume * 100))%")
        await updateStatus { $0.volume = clampedVolume }
        await updateSession {
            $0.lastCommand = "volume"
            $0.message = "Volume \(Int(clampedVolume * 100))%"
        }
    }

    func simulateNextNetworkFailure() {
        failNextNetworkCommand = true
    }

    func simulateNextDeviceLoss() {
        loseDeviceOnNextCommand = true
    }

    @MainActor
    private func updateStatus(_ update: (inout PlaybackStatus) -> Void) {
        update(&status)
    }

    @MainActor
    private func updateSession(_ update: (inout CastSessionInfo) -> Void) {
        update(&sessionInfo)
    }

    @MainActor
    private func startTicker() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }

            var nextStatus = self.status
            guard nextStatus.state == .playing else { return }

            nextStatus.position += 1

            if let duration = nextStatus.duration, nextStatus.position >= duration {
                nextStatus.position = duration
                nextStatus.state = .stopped
                self.timer?.invalidate()
                self.timer = nil
                self.sessionInfo.state = .stopped
                self.sessionInfo.message = "Reached end"
            }

            self.status = nextStatus
        }
    }

    @MainActor
    private func stopTicker() {
        timer?.invalidate()
        timer = nil
    }

    private func checkSimulatedFailure(command: String) async throws {
        if loseDeviceOnNextCommand {
            loseDeviceOnNextCommand = false
            let error = CastError.deviceUnavailable("Mock device was lost before \(command)")
            await failSession(error, state: .deviceLost)
            throw error
        }

        let shouldFailRandomly = configuration.networkFailureRate > 0 && Double.random(in: 0...1) < configuration.networkFailureRate
        if failNextNetworkCommand || shouldFailRandomly {
            failNextNetworkCommand = false
            let error = CastError.networkFailure("Mock network failure while running \(command)")
            await failSession(error)
            throw error
        }
    }

    private func failSession(_ error: CastError, state: CastSessionState = .failed) async {
        logger.log(.error, category: "CastTransport", "\(error.userMessage) (\(error.technicalDetails))")
        await stopTicker()
        await updateStatus {
            $0.state = .failed
            $0.message = error.userMessage
        }
        await updateSession {
            $0.state = state
            $0.connectionState = .failed
            $0.lastCommand = "error"
            $0.message = error.userMessage
        }
    }

    private func sleep(seconds: TimeInterval) async throws {
        let nanoseconds = UInt64(max(seconds, 0) * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoseconds)
    }
}
