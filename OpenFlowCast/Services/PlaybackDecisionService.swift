import Foundation

enum PlaybackMode: String {
    case directPlay
    case transcode
}

protocol PlaybackDecisionServiceProtocol {
    func decidePlayback(for media: MediaFile) -> PlaybackMode
}

final class PlaybackDecisionService: PlaybackDecisionServiceProtocol {
    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func decidePlayback(for media: MediaFile) -> PlaybackMode {
        let videoCodec = media.primaryVideoTrack?.codec?.lowercased() ?? ""
        let audioCodec = media.primaryAudioTrack?.codec?.lowercased() ?? ""

        if videoCodec == "hevc" || videoCodec == "h265" {
            logger.info("PlaybackDecision: HEVC détecté -> transcodage")
            return .transcode
        }

        let supportedVideo = ["h264", "avc1"]
        let supportedAudio = ["aac", "mp4a"]

        if supportedVideo.contains(videoCodec), supportedAudio.contains(audioCodec) {
            logger.info("PlaybackDecision: H264 + AAC -> direct play")
            return .directPlay
        }

        if !supportedAudio.contains(audioCodec) {
            logger.warning("PlaybackDecision: codec audio exotique (\(audioCodec)) -> transcodage")
            return .transcode
        }

        let hasNonSRTSubtitle = media.subtitleTracks.contains {
            guard let codec = $0.codec?.lowercased() else { return false }
            return codec != "srt" && codec != "subrip"
        }

        if hasNonSRTSubtitle {
            logger.warning("PlaybackDecision: sous-titres non-SRT détectés (fallback: ignore)")
        }

        logger.info("PlaybackDecision: fallback transcodage")
        return .transcode
    }
}
