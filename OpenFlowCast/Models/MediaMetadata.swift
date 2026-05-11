import Foundation

struct MediaMetadata: Equatable {
    let fileURL: URL
    let container: String
    let duration: TimeInterval?
    let bitrate: Int?
    let streams: [MediaStream]

    var videoStream: MediaStream? {
        streams.first { $0.type == .video }
    }

    var audioStreams: [MediaStream] {
        streams.filter { $0.type == .audio }
    }

    var subtitleStreams: [MediaStream] {
        streams.filter { $0.type == .subtitle }
    }

    var hasSubtitles: Bool {
        !subtitleStreams.isEmpty
    }

    var resolutionDescription: String {
        guard let width = videoStream?.width, let height = videoStream?.height else {
            return "Unknown"
        }
        return "\(width)x\(height)"
    }

    var durationDescription: String {
        guard let duration else { return "Unknown" }
        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%d:%02d", minutes, seconds)
    }

    var bitrateDescription: String {
        guard let bitrate, bitrate > 0 else { return "Unknown" }
        return ByteCountFormatter.string(fromByteCount: Int64(bitrate / 8), countStyle: .binary) + "/s"
    }
}

enum MediaStreamType: String, Equatable {
    case video
    case audio
    case subtitle
    case data
    case unknown
}

struct MediaStream: Identifiable, Equatable {
    let id: String
    let index: Int
    let type: MediaStreamType
    let codecName: String?
    let codecLongName: String?
    let profile: String?
    let language: String?
    let title: String?
    let bitrate: Int?
    let width: Int?
    let height: Int?
    let channels: Int?
    let sampleRate: Int?
    let duration: TimeInterval?

    init(
        index: Int,
        type: MediaStreamType,
        codecName: String?,
        codecLongName: String?,
        profile: String? = nil,
        language: String?,
        title: String? = nil,
        bitrate: Int?,
        width: Int?,
        height: Int?,
        channels: Int?,
        sampleRate: Int?,
        duration: TimeInterval?
    ) {
        self.id = "\(type.rawValue)-\(index)"
        self.index = index
        self.type = type
        self.codecName = codecName
        self.codecLongName = codecLongName
        self.profile = profile
        self.language = language
        self.title = title
        self.bitrate = bitrate
        self.width = width
        self.height = height
        self.channels = channels
        self.sampleRate = sampleRate
        self.duration = duration
    }

    var codecDescription: String {
        codecName ?? "Unknown"
    }

    var displayTitle: String {
        var parts = ["#\(index)"]

        if let language, !language.isEmpty {
            parts.append(language)
        }

        parts.append(codecDescription)

        if let channels, type == .audio {
            parts.append("\(channels)ch")
        }

        if let title, !title.isEmpty {
            parts.append(title)
        }

        return parts.joined(separator: " · ")
    }
}
