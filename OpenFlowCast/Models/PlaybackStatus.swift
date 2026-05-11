import Foundation

enum PlaybackTransportState: String, Equatable {
    case idle
    case connecting
    case buffering
    case playing
    case paused
    case stopped
    case failed
}

struct PlaybackStatus: Equatable {
    var state: PlaybackTransportState
    var position: TimeInterval
    var duration: TimeInterval?
    var volume: Double
    var device: PlaybackDevice?
    var message: String?

    static let idle = PlaybackStatus(
        state: .idle,
        position: 0,
        duration: nil,
        volume: 0.8,
        device: nil,
        message: nil
    )
}

enum QueueItemStatus: String, Equatable {
    case pending = "Pending"
    case preparing = "Preparing"
    case playing = "Playing"
    case done = "Done"
    case failed = "Failed"

    var displayTitle: String {
        switch self {
        case .pending:
            return "Pending"
        case .preparing:
            return "Preparing"
        case .playing:
            return "Playing"
        case .done:
            return "Done"
        case .failed:
            return "Failed"
        }
    }
}

struct QueueItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    var duration: TimeInterval?
    var status: QueueItemStatus
    var errorMessage: String?

    init(
        id: UUID = UUID(),
        url: URL,
        duration: TimeInterval? = nil,
        status: QueueItemStatus = .pending,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.url = url
        self.duration = duration
        self.status = status
        self.errorMessage = errorMessage
    }

    var displayName: String {
        url.lastPathComponent
    }
}
