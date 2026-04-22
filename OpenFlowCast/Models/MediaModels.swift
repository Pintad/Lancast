import Foundation

struct MediaFile: Sendable {
    let url: URL
    let container: String?
    let duration: Double?
    let overallBitrate: Int?
    let videoTracks: [VideoTrack]
    let audioTracks: [AudioTrack]
    let subtitleTracks: [SubtitleTrack]

    var primaryVideoTrack: VideoTrack? { videoTracks.first }
    var primaryAudioTrack: AudioTrack? { audioTracks.first }
}

struct VideoTrack: Sendable, Identifiable {
    let id: String
    let codec: String?
    let width: Int?
    let height: Int?
    let bitrate: Int?
    let frameRate: Double?
}

struct AudioTrack: Sendable, Identifiable {
    let id: String
    let codec: String?
    let channels: Int?
    let sampleRate: Int?
    let bitrate: Int?
    let language: String?
}

struct SubtitleTrack: Sendable, Identifiable {
    let id: String
    let codec: String?
    let language: String?
    let title: String?
}
