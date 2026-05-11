import Foundation

enum AppSessionState: Equatable {
    case idle
    case preparing
    case ready
    case casting
    case paused
    case stopped
    case failed(String)

    var title: String {
        switch self {
        case .idle:
            return "No video selected"
        case .preparing:
            return "Preparing video..."
        case .ready:
            return "Ready to cast"
        case .casting:
            return "Casting in progress"
        case .paused:
            return "Casting paused"
        case .stopped:
            return "Casting stopped"
        case .failed:
            return "Playback error"
        }
    }

    var detail: String? {
        if case let .failed(message) = self {
            return message
        }

        return nil
    }
}
