import Foundation

enum ExternalToolAvailability: Equatable {
    case available(ResolvedBinary)
    case missing

    var isAvailable: Bool {
        if case .available = self {
            return true
        }

        return false
    }

    var displayText: String {
        switch self {
        case let .available(binary):
            return "\(binary.source.displayName) \(binary.name)\n\(binary.url.path)"
        case .missing:
            return "Missing"
        }
    }

    var sourceText: String {
        switch self {
        case let .available(binary):
            return "\(binary.source.displayName) \(binary.name)"
        case .missing:
            return "Missing"
        }
    }
}

struct ExternalDependencyStatus: Equatable {
    var ffprobe: ExternalToolAvailability
    var ffmpeg: ExternalToolAvailability

    static func current() -> ExternalDependencyStatus {
        ExternalDependencyStatus(
            ffprobe: BinaryLocator.resolve("ffprobe").map(ExternalToolAvailability.available) ?? .missing,
            ffmpeg: BinaryLocator.resolve("ffmpeg").map(ExternalToolAvailability.available) ?? .missing
        )
    }

    var warnings: [String] {
        var messages: [String] = []

        if !ffprobe.isAvailable {
            messages.append("ffprobe is missing: media inspection will use limited AVFoundation metadata. Add a bundled ffprobe or keep the Homebrew/system fallback available.")
        }

        if !ffmpeg.isAvailable {
            messages.append("ffmpeg is missing: video preparation cannot start. Add a bundled ffmpeg or keep the Homebrew/system fallback available.")
        }

        return messages
    }
}

enum LocalPreviewSource: Equatable {
    case localFile(URL)
    case directStream(URL)
    case hlsStream(URL)

    var url: URL {
        switch self {
        case let .localFile(url), let .directStream(url), let .hlsStream(url):
            return url
        }
    }

    var title: String {
        switch self {
        case .localFile:
            return "Local file"
        case .directStream:
            return "Direct playback stream"
        case .hlsStream:
            return "Prepared playback stream"
        }
    }
}

struct PlaybackSession: Equatable {
    var mediaFile: MediaFile?
    var metadata: MediaMetadata?
    var audioTracks: [AudioTrackSelection]
    var selectedAudioTrackID: String?
    var subtitleTracks: [SubtitleTrackSelection]
    var selectedSubtitleTrackID: String
    var subtitles: [SubtitleTrack]
    var selectedSubtitleID: UUID?
    var subtitlePreparation: SubtitlePreparationResult
    var compatibilityReport: PlaybackCompatibilityReport?
    var preparedStream: PreparedStream?
    var transcodingJob: TranscodingJob?
    var state: AppSessionState
    var dependencies: ExternalDependencyStatus
    var lastErrorMessage: String?
    var updatedAt: Date

    init(
        mediaFile: MediaFile? = nil,
        metadata: MediaMetadata? = nil,
        audioTracks: [AudioTrackSelection] = [],
        selectedAudioTrackID: String? = nil,
        subtitleTracks: [SubtitleTrackSelection] = [.none],
        selectedSubtitleTrackID: String = SubtitleTrackSelection.none.id,
        subtitles: [SubtitleTrack] = [],
        selectedSubtitleID: UUID? = nil,
        subtitlePreparation: SubtitlePreparationResult = .empty,
        compatibilityReport: PlaybackCompatibilityReport? = nil,
        preparedStream: PreparedStream? = nil,
        transcodingJob: TranscodingJob? = nil,
        state: AppSessionState = .idle,
        dependencies: ExternalDependencyStatus = .current(),
        lastErrorMessage: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.mediaFile = mediaFile
        self.metadata = metadata
        self.audioTracks = audioTracks
        self.selectedAudioTrackID = selectedAudioTrackID
        self.subtitleTracks = subtitleTracks
        self.selectedSubtitleTrackID = selectedSubtitleTrackID
        self.subtitles = subtitles
        self.selectedSubtitleID = selectedSubtitleID
        self.subtitlePreparation = subtitlePreparation
        self.compatibilityReport = compatibilityReport
        self.preparedStream = preparedStream
        self.transcodingJob = transcodingJob
        self.state = state
        self.dependencies = dependencies
        self.lastErrorMessage = lastErrorMessage
        self.updatedAt = updatedAt
    }

    var selectedSubtitle: SubtitleTrack? {
        selectedSubtitleTrack?.externalSubtitle ?? subtitles.first { $0.id == selectedSubtitleID }
    }

    var selectedAudioTrack: AudioTrackSelection? {
        audioTracks.first { $0.id == selectedAudioTrackID }
    }

    var selectedSubtitleTrack: SubtitleTrackSelection? {
        subtitleTracks.first { $0.id == selectedSubtitleTrackID }
    }

    var decision: PlaybackDecision? {
        compatibilityReport?.decision
    }

    var localPreviewSource: LocalPreviewSource? {
        if let preparedStream {
            switch preparedStream.mode {
            case .directPlay:
                return .directStream(preparedStream.mediaURL)
            case .transcoded:
                return .hlsStream(preparedStream.mediaURL)
            }
        }

        return mediaFile.map { .localFile($0.url) }
    }
}
