import Foundation

struct CastDevice: Identifiable, Hashable {
    let id: UUID
    let name: String
}

enum CastState: String {
    case idle
    case connected
    case casting
    case paused
}

protocol CastTransportProtocol: AnyObject {
    var state: CastState { get }
    var devices: [CastDevice] { get }

    func connect(to device: CastDevice) async throws
    func load(mediaURL: URL) async throws
    func play() async
    func pause() async
    func seek(seconds: Double) async
    func disconnect() async
}

enum CastTransportError: LocalizedError {
    case notConnected
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Aucun device connecté."
        case .invalidURL:
            return "URL média invalide pour le cast mock."
        }
    }
}

final class MockCastTransport: CastTransportProtocol {
    private(set) var state: CastState = .idle
    private(set) var devices: [CastDevice] = [
        CastDevice(id: UUID(), name: "Living Room TV"),
        CastDevice(id: UUID(), name: "Office Display")
    ]

    private var currentDevice: CastDevice?
    private var mediaURL: URL?
    private var positionSeconds: Double = 0

    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func connect(to device: CastDevice) async throws {
        try await Task.sleep(nanoseconds: 600_000_000)
        currentDevice = device
        state = .connected
        logger.info("MockCast: connecté à \(device.name)")
    }

    func load(mediaURL: URL) async throws {
        guard state == .connected || state == .paused || state == .casting else {
            throw CastTransportError.notConnected
        }
        guard mediaURL.absoluteString.hasPrefix("http://127.0.0.1") || mediaURL.absoluteString.hasPrefix("http://localhost") else {
            throw CastTransportError.invalidURL
        }

        try await Task.sleep(nanoseconds: 400_000_000)
        self.mediaURL = mediaURL
        state = .casting
        positionSeconds = 0
        logger.info("MockCast: media chargé \(mediaURL.absoluteString)")
    }

    func play() async {
        guard mediaURL != nil else { return }
        state = .casting
        logger.info("MockCast: play")
    }

    func pause() async {
        guard mediaURL != nil else { return }
        state = .paused
        logger.info("MockCast: pause")
    }

    func seek(seconds: Double) async {
        guard mediaURL != nil else { return }
        positionSeconds = max(0, seconds)
        logger.info("MockCast: seek -> \(Int(positionSeconds))s")
    }

    func disconnect() async {
        currentDevice = nil
        mediaURL = nil
        state = .idle
        logger.info("MockCast: déconnecté")
    }
}
