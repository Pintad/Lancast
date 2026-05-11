import Foundation

struct SubtitleTrack: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let language: String?
    let format: String

    init(id: UUID = UUID(), url: URL, language: String? = nil, format: String) {
        self.id = id
        self.url = url
        self.language = language
        self.format = format
    }

    var displayName: String {
        if let language, !language.isEmpty {
            return "\(url.lastPathComponent) (\(language))"
        }

        return url.lastPathComponent
    }
}

enum SubtitleCompatibility: Equatable {
    case compatible(format: String)
    case needsConversion(sourceFormat: String, targetFormat: String)
    case embeddedUnsupported
    case unsupported(format: String)

    var message: String {
        switch self {
        case let .compatible(format):
            return "\(format.uppercased()) subtitles can be exposed by the MVP."
        case let .needsConversion(sourceFormat, targetFormat):
            return "\(sourceFormat.uppercased()) subtitles should be converted to \(targetFormat.uppercased()) for a real Cast adapter."
        case .embeddedUnsupported:
            return "Embedded subtitles are detected but are not extracted by the MVP."
        case let .unsupported(format):
            return "\(format.uppercased()) subtitles are not supported by the MVP."
        }
    }
}

struct SubtitlePreparationResult: Equatable {
    let externalTracks: [SubtitleTrack]
    let embeddedTrackCount: Int
    let compatibility: [SubtitleCompatibility]

    var hasCastReadyExternalSubtitle: Bool {
        compatibility.contains {
            if case .compatible = $0 {
                return true
            }

            return false
        }
    }

    static let empty = SubtitlePreparationResult(
        externalTracks: [],
        embeddedTrackCount: 0,
        compatibility: []
    )
}
