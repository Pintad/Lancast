import Foundation

enum PlaybackMode: String, Equatable {
    case directPlay = "Direct Play"
    case remux = "Remux"
    case transcodeVideo = "Transcode Video"
    case transcodeAudio = "Transcode Audio"
    case transcodeAudioVideo = "Transcode Audio + Video"
    case unsupported = "Unsupported"

    var requiresTranscoding: Bool {
        switch self {
        case .directPlay, .unsupported:
            return false
        case .remux, .transcodeVideo, .transcodeAudio, .transcodeAudioVideo:
            return true
        }
    }
}

enum CompatibilitySeverity: String, Equatable {
    case info
    case warning
    case blocking
}

struct CompatibilityReason: Identifiable, Equatable {
    let id: String
    let severity: CompatibilitySeverity
    let message: String

    init(id: String, severity: CompatibilitySeverity, message: String) {
        self.id = id
        self.severity = severity
        self.message = message
    }
}

enum CompatibilityDecisionKind: String, Equatable {
    case directPlay
    case remuxContainer
    case transcodeVideo
    case transcodeAudio
    case subtitleFallback
    case incompatible
}

struct CompatibilityDecisionDetail: Identifiable, Equatable {
    let id: String
    let kind: CompatibilityDecisionKind
    let severity: CompatibilitySeverity
    let component: String
    let value: String?
    let message: String
}

struct PlaybackCompatibilityReport: Equatable {
    let mode: PlaybackMode
    let reasons: [CompatibilityReason]
    let details: [CompatibilityDecisionDetail]

    init(
        mode: PlaybackMode,
        reasons: [CompatibilityReason],
        details: [CompatibilityDecisionDetail] = []
    ) {
        self.mode = mode
        self.reasons = reasons
        self.details = details
    }

    var decision: PlaybackDecision {
        switch mode {
        case .directPlay:
            return .directPlay
        case .remux, .transcodeVideo, .transcodeAudio, .transcodeAudioVideo:
            return .needsTranscoding(reasons.map(\.message))
        case .unsupported:
            return .unsupported(reasons.map(\.message))
        }
    }

    var summary: String {
        if reasons.isEmpty {
            return mode.rawValue
        }

        return "\(mode.rawValue): \(reasons.map(\.message).joined(separator: "; "))"
    }

    var userFacingSummary: String {
        switch mode {
        case .directPlay:
            return "This video can be played directly."
        case .remux:
            return "The playback stream needs light preparation."
        case .transcodeVideo:
            return "This video needs preparation before casting."
        case .transcodeAudio:
            return "This audio track needs preparation before casting."
        case .transcodeAudioVideo:
            return "This video and audio need preparation before casting."
        case .unsupported:
            return reasons.first?.message ?? "Format not supported"
        }
    }
}

enum PlaybackDecision: Equatable {
    case directPlay
    case needsTranscoding([String])
    case unsupported([String])

    var title: String {
        switch self {
        case .directPlay:
            return "Direct Play"
        case .needsTranscoding:
            return "Needs Transcoding"
        case .unsupported:
            return "Unsupported"
        }
    }

    var reasons: [String] {
        switch self {
        case .directPlay:
            return []
        case let .needsTranscoding(reasons), let .unsupported(reasons):
            return reasons
        }
    }
}

protocol PlaybackCompatibilityAnalyzing {
    func evaluate(metadata: MediaMetadata, externalSubtitles: [SubtitleTrack]) -> PlaybackCompatibilityReport
}

struct PlaybackCompatibilityRules {
    var directPlayContainers: Set<String> = [
        "mov", "mp4", "m4v", "m4a", "3gp", "3g2", "mj2"
    ]

    var directPlayVideoCodecs: Set<String> = [
        "h264", "avc1"
    ]

    var directPlayAudioCodecs: Set<String> = [
        "aac", "mp4a"
    ]

    var forceTranscodeVideoCodecs: Set<String> = [
        "hevc", "h265"
    ]

    var compatibleExternalSubtitleFormats: Set<String> = [
        "srt"
    ]
}

final class PlaybackCompatibilityAnalyzer: PlaybackCompatibilityAnalyzing {
    private let rules: PlaybackCompatibilityRules
    private let logger: LoggingServiceProtocol

    init(rules: PlaybackCompatibilityRules = PlaybackCompatibilityRules(), logger: LoggingServiceProtocol) {
        self.rules = rules
        self.logger = logger
    }

    func evaluate(metadata: MediaMetadata, externalSubtitles: [SubtitleTrack] = []) -> PlaybackCompatibilityReport {
        guard let videoStream = metadata.videoStream else {
            let detail = CompatibilityDecisionDetail(
                id: "missing-video",
                kind: .incompatible,
                severity: .blocking,
                component: "video",
                value: nil,
                message: "No video stream found"
            )
            let report = PlaybackCompatibilityReport(
                mode: .unsupported,
                reasons: [
                    CompatibilityReason(
                        id: "missing-video",
                        severity: .blocking,
                        message: detail.message
                    )
                ],
                details: [detail]
            )
            logger.log(.error, category: "Compatibility", report.summary)
            return report
        }

        var transcodeReasons: [CompatibilityReason] = []
        var warnings: [CompatibilityReason] = []
        var details: [CompatibilityDecisionDetail] = []
        var needsVideoTranscode = false
        var needsAudioTranscode = false
        var needsContainerRemux = false
        let containerTokens = Set(
            metadata.container
                .lowercased()
                .split(separator: ",")
                .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        )

        if rules.directPlayContainers.isDisjoint(with: containerTokens) {
            needsContainerRemux = true
            let detail = CompatibilityDecisionDetail(
                id: "container-\(metadata.container)",
                kind: .remuxContainer,
                severity: .warning,
                component: "container",
                value: metadata.container,
                message: "Container \(metadata.container) requires remuxing for Cast-oriented playback"
            )
            details.append(detail)
            transcodeReasons.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
        }

        if let videoCodec = videoStream.codecName?.lowercased(), !videoCodec.isEmpty {
            if rules.forceTranscodeVideoCodecs.contains(videoCodec) {
                needsVideoTranscode = true
                let detail = CompatibilityDecisionDetail(
                    id: "video-\(videoCodec)",
                    kind: .transcodeVideo,
                    severity: .warning,
                    component: "video codec",
                    value: videoCodec,
                    message: "Video codec \(videoCodec.uppercased()) is transcoded in the MVP"
                )
                details.append(detail)
                transcodeReasons.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
            } else if !rules.directPlayVideoCodecs.contains(videoCodec) {
                needsVideoTranscode = true
                let detail = CompatibilityDecisionDetail(
                    id: "video-\(videoCodec)",
                    kind: .transcodeVideo,
                    severity: .warning,
                    component: "video codec",
                    value: videoCodec,
                    message: "Video codec \(videoCodec) is not direct-play compatible"
                )
                details.append(detail)
                transcodeReasons.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
            }
        } else {
            needsVideoTranscode = true
            let detail = CompatibilityDecisionDetail(
                id: "video-unknown",
                kind: .transcodeVideo,
                severity: .warning,
                component: "video codec",
                value: nil,
                message: "Video codec is unknown"
            )
            details.append(detail)
            transcodeReasons.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
        }

        if let profile = videoStream.profile?.lowercased(), profile.contains("high 4:4:4") || profile.contains("high 4:2:2") {
            needsVideoTranscode = true
            let detail = CompatibilityDecisionDetail(
                id: "video-profile-\(profile)",
                kind: .transcodeVideo,
                severity: .warning,
                component: "video profile",
                value: profile,
                message: "Video profile \(profile) is not considered direct-play safe"
            )
            details.append(detail)
            transcodeReasons.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
        }

        let unsupportedAudioCodecs = metadata.audioStreams
            .compactMap { $0.codecName?.lowercased() }
            .filter { !rules.directPlayAudioCodecs.contains($0) }

        if !unsupportedAudioCodecs.isEmpty {
            needsAudioTranscode = true
            let detail = CompatibilityDecisionDetail(
                id: "audio-\(unsupportedAudioCodecs.joined(separator: "-"))",
                kind: .transcodeAudio,
                severity: .warning,
                component: "audio codec",
                value: unsupportedAudioCodecs.joined(separator: ", "),
                message: "Audio codec(s) \(unsupportedAudioCodecs.joined(separator: ", ")) require conversion to AAC"
            )
            details.append(detail)
            transcodeReasons.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
        }

        if metadata.audioStreams.isEmpty {
            warnings.append(
                CompatibilityReason(
                    id: "audio-missing",
                    severity: .info,
                    message: "No audio stream found"
                )
            )
        }

        if metadata.hasSubtitles {
            let detail = CompatibilityDecisionDetail(
                id: "embedded-subtitles",
                kind: .subtitleFallback,
                severity: .info,
                component: "subtitles",
                value: "embedded",
                message: "Embedded subtitles are detected but ignored by the MVP; use sidecar .srt when possible"
            )
            details.append(detail)
            warnings.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
        }

        for subtitle in externalSubtitles where !rules.compatibleExternalSubtitleFormats.contains(subtitle.format.lowercased()) {
            let detail = CompatibilityDecisionDetail(
                id: "subtitle-\(subtitle.format)",
                kind: .subtitleFallback,
                severity: .info,
                component: "subtitles",
                value: subtitle.format,
                message: "Subtitle format \(subtitle.format) is not loadable by the MVP and will be ignored"
            )
            details.append(detail)
            warnings.append(CompatibilityReason(id: detail.id, severity: detail.severity, message: detail.message))
        }

        if transcodeReasons.isEmpty {
            let report = PlaybackCompatibilityReport(mode: .directPlay, reasons: warnings, details: details)
            logger.log(.info, category: "Compatibility", "Direct Play selected")
            for warning in warnings {
                logger.log(.warning, category: "Compatibility", warning.message)
            }
            return report
        }

        let mode: PlaybackMode
        if needsVideoTranscode && needsAudioTranscode {
            mode = .transcodeAudioVideo
        } else if needsVideoTranscode {
            mode = .transcodeVideo
        } else if needsAudioTranscode {
            mode = .transcodeAudio
        } else if needsContainerRemux {
            mode = .remux
        } else {
            mode = .transcodeVideo
        }

        let report = PlaybackCompatibilityReport(mode: mode, reasons: transcodeReasons + warnings, details: details)
        logger.log(.info, category: "Compatibility", report.summary)
        return report
    }
}
