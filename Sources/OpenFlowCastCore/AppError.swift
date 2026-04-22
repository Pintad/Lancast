import Foundation

public enum AppErrorCategory: String {
    case fileAccess
    case mediaParsing
    case transcoding
    case network
    case cast
    case dependency
    case configuration
}

public struct AppError: Error {
    public let category: AppErrorCategory
    public let technicalMessage: String
    public let underlyingError: Error?

    public init(category: AppErrorCategory, technicalMessage: String, underlyingError: Error? = nil) {
        self.category = category
        self.technicalMessage = technicalMessage
        self.underlyingError = underlyingError
    }
}

public struct UserPresentableError: Equatable {
    public let title: String
    public let message: String
    public let recoverySuggestion: String

    public init(title: String, message: String, recoverySuggestion: String) {
        self.title = title
        self.message = message
        self.recoverySuggestion = recoverySuggestion
    }
}

public struct ErrorPresenter {
    public init() {}

    public func present(_ error: AppError) -> UserPresentableError {
        switch error.category {
        case .fileAccess:
            return .init(title: "File Access Error", message: "The selected file could not be opened.", recoverySuggestion: "Check file permissions and try again.")
        case .mediaParsing:
            return .init(title: "Unsupported Media", message: "The media metadata could not be read.", recoverySuggestion: "Try another file or install a newer ffprobe.")
        case .transcoding:
            return .init(title: "Transcoding Failed", message: "The media could not be converted for playback.", recoverySuggestion: "Switch preset to speed or verify ffmpeg path.")
        case .network:
            return .init(title: "Network Problem", message: "The local stream is unavailable.", recoverySuggestion: "Check firewall and retry.")
        case .cast:
            return .init(title: "Cast Session Error", message: "Playback on the target device failed.", recoverySuggestion: "Reconnect the device and relaunch playback.")
        case .dependency:
            return .init(title: "Missing Dependency", message: "ffmpeg or ffprobe is unavailable.", recoverySuggestion: "Set valid binary paths in Preferences.")
        case .configuration:
            return .init(title: "Configuration Error", message: "The current app settings are invalid.", recoverySuggestion: "Review Preferences and apply defaults.")
        }
    }
}
