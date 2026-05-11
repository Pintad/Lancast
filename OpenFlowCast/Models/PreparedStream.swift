import Foundation

enum PreparedStreamMode: String, Equatable {
    case directPlay = "Direct Play"
    case transcoded = "Transcoded"
}

struct PreparedStream: Identifiable, Equatable {
    let id: UUID
    let mode: PreparedStreamMode
    let mediaURL: URL
    let subtitleURL: URL?
    let metadata: MediaMetadata
    let decision: PlaybackDecision
    let transcodingJob: TranscodingJob?

    init(
        id: UUID = UUID(),
        mode: PreparedStreamMode,
        mediaURL: URL,
        subtitleURL: URL?,
        metadata: MediaMetadata,
        decision: PlaybackDecision,
        transcodingJob: TranscodingJob?
    ) {
        self.id = id
        self.mode = mode
        self.mediaURL = mediaURL
        self.subtitleURL = subtitleURL
        self.metadata = metadata
        self.decision = decision
        self.transcodingJob = transcodingJob
    }
}

