import Foundation

enum TranscodingState: String, Equatable {
    case idle
    case starting
    case transcoding
    case finished
    case cancelled
    case failed
}

struct TranscodingProgress: Equatable {
    var state: TranscodingState
    var processedTime: TimeInterval?
    var totalDuration: TimeInterval?
    var speed: String?
    var message: String?
    var fractionComplete: Double? {
        guard let processedTime, let totalDuration, totalDuration > 0 else {
            return nil
        }

        return min(max(processedTime / totalDuration, 0), 1)
    }

    static let idle = TranscodingProgress(
        state: .idle,
        processedTime: nil,
        totalDuration: nil,
        speed: nil,
        message: nil
    )
}

struct TranscodingJob: Identifiable, Equatable {
    let id: UUID
    let inputURL: URL
    var processIdentifier: Int32
    let outputDirectory: URL
    let playlistFile: URL
    let logFile: URL
    let startedAt: Date
    var state: TranscodingState
    var progress: TranscodingProgress
    var isPlaylistReady: Bool
}
