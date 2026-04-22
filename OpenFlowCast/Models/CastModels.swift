import Foundation

enum SessionState: String, CaseIterable {
    case idle
    case preparing
    case ready
    case casting
    case paused
    case stopped
    case failed
}

struct CastDevice: Identifiable, Equatable, Hashable {
    let id: UUID
    let name: String
    let host: String
    let port: Int

    init(id: UUID = UUID(), name: String, host: String, port: Int) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
    }
}

struct PlaybackState: Equatable {
    var isPlaying: Bool
    var position: TimeInterval
    var duration: TimeInterval?
    var volume: Float
}

enum StreamDecision: Equatable {
    case directPlay(reason: String)
    case needsTranscoding(reason: String)
}
