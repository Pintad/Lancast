import Foundation

struct MediaSelection: Equatable, Hashable {
    let url: URL
}

struct StreamInfo: Codable, Equatable, Hashable {
    let index: Int
    let codecType: String?
    let codecName: String?
    let width: Int?
    let height: Int?
    let channels: Int?
    let sampleRate: String?
    let language: String?

    var isVideo: Bool { codecType == "video" }
    var isAudio: Bool { codecType == "audio" }
    var isSubtitle: Bool { codecType == "subtitle" }
}

struct FormatInfo: Codable, Equatable, Hashable {
    let formatName: String?
    let duration: String?
    let bitRate: String?

    enum CodingKeys: String, CodingKey {
        case formatName = "format_name"
        case duration
        case bitRate = "bit_rate"
    }
}

struct FFProbeOutput: Codable {
    let streams: [StreamInfo]
    let format: FormatInfo
}

struct MediaInfo: Equatable, Hashable {
    let container: String
    let videoCodec: String?
    let audioCodec: String?
    let durationSeconds: Double?
    let bitrate: Int?
    let width: Int?
    let height: Int?
    let hasSubtitles: Bool
    let tracks: [StreamInfo]
}

struct SubtitleFile: Equatable, Hashable {
    let url: URL
    let languageHint: String?
}
