import Combine
import Foundation

enum CastTransportKind: String, Equatable {
    case mock = "Mock"
    case chromecastV2 = "Chromecast V2"
}

enum CastConnectionState: String, Equatable {
    case disconnected
    case connecting
    case connected
    case failed
}

struct CastMediaStatus: Equatable {
    var mediaSessionID: Int?
    var playerState: String?
    var currentTime: TimeInterval?
    var idleReason: String?
}

enum CastSessionState: String, Equatable {
    case disconnected
    case connecting
    case connected
    case loading
    case buffering
    case playing
    case paused
    case stopped
    case failed
    case deviceLost
}

typealias CastTransportState = CastSessionState

struct CastDeviceCapabilities: Equatable {
    var supportsH264: Bool
    var supportsAAC: Bool
    var supportsHLS: Bool
    var supportsSubtitles: Bool
    var maxResolution: String?

    static let developmentDefault = CastDeviceCapabilities(
        supportsH264: true,
        supportsAAC: true,
        supportsHLS: true,
        supportsSubtitles: false,
        maxResolution: "1080p"
    )
}

struct CastMediaMetadata: Equatable {
    var title: String
    var contentType: String
    var duration: TimeInterval?
    var streamMode: PreparedStreamMode
    var subtitleURL: URL?
}

struct CastSessionInfo: Equatable {
    var state: CastSessionState
    var transportKind: CastTransportKind?
    var connectionState: CastConnectionState
    var device: PlaybackDevice?
    var capabilities: CastDeviceCapabilities?
    var loadedURL: URL?
    var mediaMetadata: CastMediaMetadata?
    var mediaStatus: CastMediaStatus?
    var streamMode: PreparedStreamMode?
    var lastCommand: String?
    var message: String?

    static let disconnected = CastSessionInfo(
        state: .disconnected,
        transportKind: nil,
        connectionState: .disconnected,
        device: nil,
        capabilities: nil,
        loadedURL: nil,
        mediaMetadata: nil,
        mediaStatus: nil,
        streamMode: nil,
        lastCommand: nil,
        message: nil
    )
}

struct CastCommandResult: Equatable {
    let command: String
    let succeeded: Bool
    let message: String?
}

protocol CastTransportProtocol: AnyObject {
    var statusPublisher: AnyPublisher<PlaybackStatus, Never> { get }
    var sessionInfoPublisher: AnyPublisher<CastSessionInfo, Never> { get }

    func connect(to device: PlaybackDevice) async throws
    func disconnect() async
    func load(stream: PreparedStream) async throws
    func play() async throws
    func pause() async throws
    func stop() async throws
    func seek(to position: TimeInterval) async throws
    func setVolume(_ volume: Double) async throws
}
