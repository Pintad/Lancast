import AVFoundation
import CoreMedia
import Foundation

final class FFprobeMediaInspector: MediaInspectorProtocol {
    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func inspect(url: URL) async throws -> MediaMetadata {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw OpenFlowCastError.mediaInspectionFailed("File is not readable: \(url.path)")
        }

        guard let ffprobe = BinaryLocator.resolve("ffprobe") else {
            logger.log(.warning, category: "MediaInspector", "ffprobe is missing; using limited AVFoundation metadata")
            return await fallbackMetadata(url: url)
        }

        logger.log(.info, category: "MediaInspector", "Inspecting \(url.lastPathComponent) with \(ffprobe.source.displayName.lowercased()) ffprobe")

        let arguments = [
            "-v", "error",
            "-show_format",
            "-show_streams",
            "-print_format", "json",
            url.path
        ]

        let result = try await ProcessRunner.run(executableURL: ffprobe.url, arguments: arguments)
        guard result.status == 0 else {
            throw OpenFlowCastError.processFailed(
                executable: "ffprobe",
                status: result.status,
                stderr: result.standardErrorText
            )
        }

        guard !result.standardOutput.isEmpty else {
            throw OpenFlowCastError.invalidProcessOutput("ffprobe returned no JSON output")
        }

        let decoder = JSONDecoder()
        let output: FFprobeOutput

        do {
            output = try decoder.decode(FFprobeOutput.self, from: result.standardOutput)
        } catch {
            throw OpenFlowCastError.invalidProcessOutput(error.localizedDescription)
        }

        let assetDuration = await loadAVFoundationDuration(url: url)
        let format = output.format
        let streams = (output.streams ?? []).map(MediaStream.init(ffprobeStream:))

        let metadata = MediaMetadata(
            fileURL: url,
            container: format?.formatName?.nilIfBlank ?? url.pathExtension.lowercased(),
            duration: format?.durationSeconds ?? assetDuration,
            bitrate: format?.bitrateValue,
            streams: streams
        )

        if streams.isEmpty {
            logger.log(.warning, category: "MediaInspector", "ffprobe returned no streams for \(url.lastPathComponent)")
        }

        logger.log(.info, category: "MediaInspector", "Inspection complete: \(metadata.container), \(streams.count) stream(s), duration \(metadata.durationDescription)")
        return metadata
    }

    private func loadAVFoundationDuration(url: URL) async -> TimeInterval? {
        let asset = AVURLAsset(url: url)

        do {
            let duration = try await asset.load(.duration)
            guard duration.isNumeric else { return nil }
            return duration.seconds
        } catch {
            return nil
        }
    }

    private func fallbackMetadata(url: URL) async -> MediaMetadata {
        let asset = AVURLAsset(url: url)
        let duration = await loadAVFoundationDuration(url: url)
        let tracks = (try? await asset.load(.tracks)) ?? []
        var streams: [MediaStream] = []

        for (index, track) in tracks.enumerated() {
            let codecName = await codecName(for: track)

            switch track.mediaType {
            case .video:
                let naturalSize = (try? await track.load(.naturalSize)) ?? .zero
                let bitrate = Int((try? await track.load(.estimatedDataRate)) ?? 0)
                streams.append(
                    MediaStream(
                        index: index,
                        type: .video,
                        codecName: codecName,
                        codecLongName: nil,
                        profile: nil,
                        language: nil,
                        title: nil,
                        bitrate: bitrate > 0 ? bitrate : nil,
                        width: Int(abs(naturalSize.width)),
                        height: Int(abs(naturalSize.height)),
                        channels: nil,
                        sampleRate: nil,
                        duration: duration
                    )
                )

            case .audio:
                let bitrate = Int((try? await track.load(.estimatedDataRate)) ?? 0)
                streams.append(
                    MediaStream(
                        index: index,
                        type: .audio,
                        codecName: codecName,
                        codecLongName: nil,
                        profile: nil,
                        language: nil,
                        title: nil,
                        bitrate: bitrate > 0 ? bitrate : nil,
                        width: nil,
                        height: nil,
                        channels: nil,
                        sampleRate: nil,
                        duration: duration
                    )
                )

            case .subtitle, .closedCaption, .text:
                streams.append(
                    MediaStream(
                        index: index,
                        type: .subtitle,
                        codecName: codecName,
                        codecLongName: nil,
                        profile: nil,
                        language: nil,
                        title: nil,
                        bitrate: nil,
                        width: nil,
                        height: nil,
                        channels: nil,
                        sampleRate: nil,
                        duration: duration
                    )
                )

            default:
                break
            }
        }

        let metadata = MediaMetadata(
            fileURL: url,
            container: url.pathExtension.lowercased().nilIfBlank ?? "unknown",
            duration: duration,
            bitrate: nil,
            streams: streams
        )

        logger.log(.info, category: "MediaInspector", "Fallback inspection complete: \(streams.count) stream(s)")
        return metadata
    }

    private func codecName(for track: AVAssetTrack) async -> String? {
        guard let descriptions = try? await track.load(.formatDescriptions),
              let first = descriptions.first else {
            return nil
        }

        return fourCharacterCode(CMFormatDescriptionGetMediaSubType(first))
    }

    private func fourCharacterCode(_ code: FourCharCode) -> String {
        let bytes = [
            UInt8((code >> 24) & 0xff),
            UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff),
            UInt8(code & 0xff)
        ]

        return String(bytes: bytes, encoding: .ascii)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? "\(code)"
    }
}

private struct FFprobeOutput: Decodable {
    let streams: [FFprobeStream]?
    let format: FFprobeFormat?
}

private struct FFprobeFormat: Decodable {
    let formatName: String?
    let duration: String?
    let bitRate: String?

    enum CodingKeys: String, CodingKey {
        case formatName = "format_name"
        case duration
        case bitRate = "bit_rate"
    }

    var durationSeconds: TimeInterval? {
        guard let duration else { return nil }
        return TimeInterval(duration.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var bitrateValue: Int? {
        guard let bitRate else { return nil }
        return Int(bitRate.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct FFprobeStream: Decodable {
    let index: Int
    let codecName: String?
    let codecLongName: String?
    let codecType: String?
    let profile: String?
    let width: Int?
    let height: Int?
    let channels: Int?
    let sampleRate: String?
    let bitRate: String?
    let duration: String?
    let tags: [String: String]?

    enum CodingKeys: String, CodingKey {
        case index
        case codecName = "codec_name"
        case codecLongName = "codec_long_name"
        case codecType = "codec_type"
        case profile
        case width
        case height
        case channels
        case sampleRate = "sample_rate"
        case bitRate = "bit_rate"
        case duration
        case tags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        index = (try? container.decode(Int.self, forKey: .index)) ?? 0
        codecName = try container.decodeStringIfPresent(forKey: .codecName)
        codecLongName = try container.decodeStringIfPresent(forKey: .codecLongName)
        codecType = try container.decodeStringIfPresent(forKey: .codecType)
        profile = try container.decodeStringIfPresent(forKey: .profile)
        width = try container.decodeIntIfPresent(forKey: .width)
        height = try container.decodeIntIfPresent(forKey: .height)
        channels = try container.decodeIntIfPresent(forKey: .channels)
        sampleRate = try container.decodeStringIfPresent(forKey: .sampleRate)
        bitRate = try container.decodeStringIfPresent(forKey: .bitRate)
        duration = try container.decodeStringIfPresent(forKey: .duration)
        tags = try? container.decode([String: String].self, forKey: .tags)
    }
}

private extension MediaStream {
    init(ffprobeStream stream: FFprobeStream) {
        self.init(
            index: stream.index,
            type: MediaStreamType(ffprobeType: stream.codecType),
            codecName: stream.codecName?.nilIfBlank,
            codecLongName: stream.codecLongName,
            profile: stream.profile?.nilIfBlank,
            language: stream.tags?["language"],
            title: stream.tags?["title"],
            bitrate: stream.bitRate.flatMap(Int.init),
            width: stream.width,
            height: stream.height,
            channels: stream.channels,
            sampleRate: stream.sampleRate.flatMap(Int.init),
            duration: stream.duration.flatMap(TimeInterval.init)
        )
    }
}

private extension MediaStreamType {
    init(ffprobeType: String?) {
        switch ffprobeType {
        case "video":
            self = .video
        case "audio":
            self = .audio
        case "subtitle":
            self = .subtitle
        case "data":
            self = .data
        default:
            self = .unknown
        }
    }
}

private extension KeyedDecodingContainer {
    func decodeStringIfPresent(forKey key: Key) throws -> String? {
        if let value = try? decode(String.self, forKey: key) {
            return value.nilIfBlank
        }

        if let intValue = try? decode(Int.self, forKey: key) {
            return String(intValue)
        }

        if let doubleValue = try? decode(Double.self, forKey: key) {
            return String(doubleValue)
        }

        return nil
    }

    func decodeIntIfPresent(forKey key: Key) throws -> Int? {
        if let value = try? decode(Int.self, forKey: key) {
            return value
        }

        if let stringValue = try? decode(String.self, forKey: key) {
            return Int(stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return nil
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "N/A" ? nil : trimmed
    }
}
