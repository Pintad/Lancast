import Foundation

final class MockCastTransport: CastTransportProtocol {
    let name: String = "MockCastTransport"
    var onPlaybackStateChanged: ((PlaybackState) -> Void)?

    private var connectedDevice: CastDevice?
    private var playback = PlaybackState(isPlaying: false, position: 0, duration: nil, volume: 0.8)

    func connect(to device: CastDevice) async throws {
        try await Task.sleep(for: .milliseconds(200))
        connectedDevice = device
    }

    func load(mediaURL: URL, subtitle: SubtitleFile?) async throws {
        guard connectedDevice != nil else { throw CastTransportError.notConnected }
        playback.position = 0
        playback.isPlaying = false
        onPlaybackStateChanged?(playback)
    }

    func play() async throws {
        guard connectedDevice != nil else { throw CastTransportError.notConnected }
        playback.isPlaying = true
        onPlaybackStateChanged?(playback)
    }

    func pause() async throws {
        guard connectedDevice != nil else { throw CastTransportError.notConnected }
        playback.isPlaying = false
        onPlaybackStateChanged?(playback)
    }

    func stop() async throws {
        guard connectedDevice != nil else { throw CastTransportError.notConnected }
        playback.isPlaying = false
        playback.position = 0
        onPlaybackStateChanged?(playback)
    }

    func seek(to seconds: TimeInterval) async throws {
        guard connectedDevice != nil else { throw CastTransportError.notConnected }
        playback.position = max(0, seconds)
        onPlaybackStateChanged?(playback)
    }

    func setVolume(_ value: Float) async throws {
        guard connectedDevice != nil else { throw CastTransportError.notConnected }
        playback.volume = min(max(value, 0), 1)
        onPlaybackStateChanged?(playback)
    }
}
