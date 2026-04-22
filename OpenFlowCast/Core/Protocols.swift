import Foundation

protocol MediaInspectorProtocol {
    func inspectMedia(at url: URL) async throws -> MediaInfo
}

protocol SubtitleServiceProtocol {
    func loadSubtitle(url: URL) throws -> SubtitleFile
}

protocol DeviceDiscoveryServiceProtocol: AnyObject {
    var onDevicesChanged: (([CastDevice]) -> Void)? { get set }
    func startBrowsing()
    func stopBrowsing()
}

protocol CastTransportProtocol: AnyObject {
    var name: String { get }
    var onPlaybackStateChanged: ((PlaybackState) -> Void)? { get set }

    func connect(to device: CastDevice) async throws
    func load(mediaURL: URL, subtitle: SubtitleFile?) async throws
    func play() async throws
    func pause() async throws
    func stop() async throws
    func seek(to seconds: TimeInterval) async throws
    func setVolume(_ value: Float) async throws
}

protocol StreamPreparationServiceProtocol {
    func decide(mediaInfo: MediaInfo) -> StreamDecision
    func prepareStream(for mediaURL: URL, decision: StreamDecision) async throws -> URL
    func stop()
}

protocol TranscodingServiceProtocol {
    func startTranscoding(inputURL: URL) throws
    func stop()
}

protocol PlaybackControlServiceProtocol {
    var currentState: PlaybackState { get }
    func play() async throws
    func pause() async throws
    func stop() async throws
    func seek(to seconds: TimeInterval) async throws
    func setVolume(_ value: Float) async throws
}

protocol LoggingServiceProtocol: AnyObject {
    var entries: [LogEntry] { get }
    func info(_ message: String)
    func warning(_ message: String)
    func error(_ message: String)
}
