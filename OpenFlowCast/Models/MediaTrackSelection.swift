import Foundation

struct AudioTrackSelection: Identifiable, Equatable {
    let stream: MediaStream

    var id: String {
        stream.id
    }

    var streamIndex: Int {
        stream.index
    }

    var displayName: String {
        stream.displayTitle
    }
}

enum SubtitleTrackSelectionKind: Equatable {
    case none
    case externalSRT(SubtitleTrack)
    case embedded(MediaStream)
}

struct SubtitleTrackSelection: Identifiable, Equatable {
    let id: String
    let kind: SubtitleTrackSelectionKind

    var displayName: String {
        switch kind {
        case .none:
            return "None"
        case let .externalSRT(track):
            return track.displayName
        case let .embedded(stream):
            return "\(stream.displayTitle) · Detected, not yet supported"
        }
    }

    var isPipelineSupported: Bool {
        switch kind {
        case .none, .externalSRT:
            return true
        case .embedded:
            return false
        }
    }

    var externalSubtitle: SubtitleTrack? {
        if case let .externalSRT(track) = kind {
            return track
        }

        return nil
    }

    static let none = SubtitleTrackSelection(id: "none", kind: .none)
}
