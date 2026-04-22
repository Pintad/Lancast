import Foundation

final class PlaybackControlService: PlaybackControlServiceProtocol {
    private let transport: CastTransportProtocol
    private(set) var currentState = PlaybackState(isPlaying: false, position: 0, duration: nil, volume: 0.8)

    init(transport: CastTransportProtocol) {
        self.transport = transport
        self.transport.onPlaybackStateChanged = { [weak self] state in
            self?.currentState = state
        }
    }

    func play() async throws { try await transport.play() }
    func pause() async throws { try await transport.pause() }
    func stop() async throws { try await transport.stop() }
    func seek(to seconds: TimeInterval) async throws { try await transport.seek(to: seconds) }
    func setVolume(_ value: Float) async throws { try await transport.setVolume(value) }
}
