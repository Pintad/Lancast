import Combine
import Foundation

protocol PlaybackControlServiceProtocol {
    var statusPublisher: AnyPublisher<PlaybackStatus, Never> { get }
    var castSessionInfoPublisher: AnyPublisher<CastSessionInfo, Never> { get }

    func validateDevice(_ device: PlaybackDevice) async -> Bool
    func connectAndLoad(device: PlaybackDevice, stream: PreparedStream) async throws
    func disconnect() async
    func play() async throws
    func pause() async throws
    func stop() async throws
    func seek(to position: TimeInterval) async throws
    func setVolume(_ volume: Double) async throws
}

final class PlaybackControlService: PlaybackControlServiceProtocol {
    private let factory: CastTransportFactoryProtocol
    private let logger: LoggingServiceProtocol?
    private let sleepPreventer: SleepPreventing?
    private var activeTransport: CastTransportProtocol?
    private var cancellables = Set<AnyCancellable>()
    private let statusSubject = CurrentValueSubject<PlaybackStatus, Never>(.idle)
    private let sessionInfoSubject = CurrentValueSubject<CastSessionInfo, Never>(.disconnected)

    init(castTransport: CastTransportProtocol) {
        self.factory = FixedCastTransportFactory(transport: castTransport)
        self.logger = nil
        self.sleepPreventer = nil
        setActiveTransport(castTransport)
    }

    init(
        factory: CastTransportFactoryProtocol,
        logger: LoggingServiceProtocol,
        sleepPreventer: SleepPreventing? = nil
    ) {
        self.factory = factory
        self.logger = logger
        self.sleepPreventer = sleepPreventer
    }

    var statusPublisher: AnyPublisher<PlaybackStatus, Never> {
        statusSubject.eraseToAnyPublisher()
    }

    var castSessionInfoPublisher: AnyPublisher<CastSessionInfo, Never> {
        sessionInfoSubject.eraseToAnyPublisher()
    }

    func validateDevice(_ device: PlaybackDevice) async -> Bool {
        let kind = factory.kind(for: device)
        logger?.log(.info, category: "Cast", "Validating device \(device.name) with transport \(kind.rawValue)")

        if device.isMock {
            return true
        }

        let transport = factory.makeTransport(for: device)

        do {
            try await transport.connect(to: device)
            await transport.disconnect()
            logger?.log(.info, category: "Cast", "Device ready for casting: \(device.name)")
            return true
        } catch {
            await transport.disconnect()
            logger?.log(.warning, category: "Cast", "Device not ready for casting: \(device.name) (\(error.localizedDescription))")
            return false
        }
    }

    func connectAndLoad(device: PlaybackDevice, stream: PreparedStream) async throws {
        let kind = factory.kind(for: device)
        logger?.log(.info, category: "Cast", "Selected device \(device.name) at \(device.endpointDescription)")
        logger?.log(.info, category: "Cast", "Selected transport \(kind.rawValue)")
        logger?.log(.info, category: "Cast", "Starting cast workflow")

        if activeTransport != nil {
            logger?.log(.debug, category: "Cast", "Disconnecting previous transport before starting a new cast session")
            await activeTransport?.disconnect()
        }

        let transport = factory.makeTransport(for: device)
        setActiveTransport(transport)
        publishSessionInfo(CastSessionInfo(
            state: .connecting,
            transportKind: kind,
            connectionState: .connecting,
            device: device,
            capabilities: nil,
            loadedURL: nil,
            mediaMetadata: nil,
            mediaStatus: nil,
            streamMode: stream.mode,
            lastCommand: "connect",
            message: "Starting cast workflow"
        ))

        do {
            logger?.log(.info, category: "Cast", "Connecting")
            logger?.log(.info, category: "Cast", "Attempting connection to \(device.name)")
            try await transport.connect(to: device)
            logger?.log(.info, category: "Cast", "Connection succeeded for \(device.name)")

            publishSessionInfo(CastSessionInfo(
                state: .loading,
                transportKind: kind,
                connectionState: .connected,
                device: device,
                capabilities: nil,
                loadedURL: stream.mediaURL,
                mediaMetadata: nil,
                mediaStatus: nil,
                streamMode: stream.mode,
                lastCommand: "load",
                message: "Launching receiver and loading media"
            ))

            logger?.log(.info, category: "Cast", "Launching receiver")
            logger?.log(.info, category: "Cast", "Loading media URL \(stream.mediaURL.absoluteString)")
            try await transport.load(stream: stream)
            logger?.log(.info, category: "Cast", "Media load request sent successfully")
        } catch {
            logger?.log(.error, category: "Cast", "Cast workflow failed (\(error.localizedDescription))")
            publishSessionInfo(CastSessionInfo(
                state: .failed,
                transportKind: kind,
                connectionState: .failed,
                device: device,
                capabilities: nil,
                loadedURL: stream.mediaURL,
                mediaMetadata: nil,
                mediaStatus: nil,
                streamMode: stream.mode,
                lastCommand: "error",
                message: error.localizedDescription
            ))
            throw error
        }
    }

    func disconnect() async {
        await activeTransport?.disconnect()
        activeTransport = nil
        cancellables.removeAll()
        statusSubject.send(.idle)
        publishSessionInfo(.disconnected)
    }

    func play() async throws {
        try await requireActiveTransport().play()
    }

    func pause() async throws {
        try await requireActiveTransport().pause()
    }

    func stop() async throws {
        try await requireActiveTransport().stop()
    }

    func seek(to position: TimeInterval) async throws {
        try await requireActiveTransport().seek(to: position)
    }

    func setVolume(_ volume: Double) async throws {
        try await requireActiveTransport().setVolume(volume)
    }

    private func setActiveTransport(_ transport: CastTransportProtocol) {
        cancellables.removeAll()
        activeTransport = transport

        transport.statusPublisher
            .sink { [weak self] status in
                self?.statusSubject.send(status)
            }
            .store(in: &cancellables)

        transport.sessionInfoPublisher
            .sink { [weak self] info in
                self?.publishSessionInfo(info)
            }
            .store(in: &cancellables)
    }

    private func publishSessionInfo(_ info: CastSessionInfo) {
        sessionInfoSubject.send(info)
        updateSleepPrevention(for: info.state)
    }

    private func updateSleepPrevention(for state: CastSessionState) {
        switch state {
        case .connecting, .connected, .loading, .buffering, .playing, .paused:
            sleepPreventer?.start()
        case .disconnected, .stopped, .failed, .deviceLost:
            sleepPreventer?.stop()
        }
    }

    private func requireActiveTransport() throws -> CastTransportProtocol {
        guard let activeTransport else {
            throw CastError.notConnected
        }

        return activeTransport
    }
}

private final class FixedCastTransportFactory: CastTransportFactoryProtocol {
    private let transport: CastTransportProtocol

    init(transport: CastTransportProtocol) {
        self.transport = transport
    }

    func makeTransport(for device: PlaybackDevice) -> CastTransportProtocol {
        transport
    }

    func kind(for device: PlaybackDevice) -> CastTransportKind {
        .mock
    }
}
