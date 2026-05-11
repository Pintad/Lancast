import Foundation

protocol AppError: LocalizedError {
    var userMessage: String { get }
    var technicalDetails: String { get }
    var logCategory: String { get }
}

extension AppError {
    var errorDescription: String? {
        userMessage
    }
}

enum MediaError: AppError, Equatable {
    case fileNotReadable(URL)
    case inspectionFailed(String)
    case invalidMetadata(String)
    case unsupported([String])

    var userMessage: String {
        switch self {
        case .fileNotReadable:
            return "This media file cannot be read."
        case .inspectionFailed:
            return "Media inspection failed."
        case .invalidMetadata:
            return "The media metadata is incomplete."
        case let .unsupported(reasons):
            return "This media is not supported: \(reasons.joined(separator: ", "))"
        }
    }

    var technicalDetails: String {
        switch self {
        case let .fileNotReadable(url):
            return "File is not readable: \(url.path)"
        case let .inspectionFailed(message), let .invalidMetadata(message):
            return message
        case let .unsupported(reasons):
            return reasons.joined(separator: "; ")
        }
    }

    var logCategory: String {
        "Media"
    }
}

enum NetworkError: AppError, Equatable {
    case httpServerFailed(String)
    case portUnavailable(String)
    case noReachableLocalAddress
    case invalidRequest(String)

    var userMessage: String {
        switch self {
        case .noReachableLocalAddress:
            return "No reachable local network address is available for casting."
        case .portUnavailable:
            return "The local streaming server could not reserve a port."
        case .httpServerFailed:
            return "The local streaming server failed."
        case .invalidRequest:
            return "The streaming server received an invalid request."
        }
    }

    var technicalDetails: String {
        switch self {
        case let .httpServerFailed(message), let .portUnavailable(message), let .invalidRequest(message):
            return message
        case .noReachableLocalAddress:
            return "LocalIPAddress.primaryIPv4() returned nil."
        }
    }

    var logCategory: String {
        "Network"
    }
}

enum CastError: AppError, Equatable {
    case notConnected
    case noLoadedMedia
    case invalidMediaURL(URL)
    case networkFailure(String)
    case deviceUnavailable(String)
    case loadFailed(String)
    case disconnected(String)
    case unsupportedOperation(String)
    case commandFailed(String)

    var userMessage: String {
        switch self {
        case .notConnected:
            return "No Cast device is connected."
        case .noLoadedMedia:
            return "No media is loaded on the Cast session."
        case .invalidMediaURL:
            return "The prepared media URL is not valid for casting."
        case .networkFailure:
            return "The Cast session hit a simulated network failure."
        case .deviceUnavailable:
            return "The Cast device is unavailable."
        case .loadFailed:
            return "The Chromecast could not load the media."
        case .disconnected:
            return "The Chromecast disconnected."
        case .unsupportedOperation:
            return "This Cast operation is not supported yet."
        case .commandFailed:
            return "The Cast command failed."
        }
    }

    var technicalDetails: String {
        switch self {
        case .notConnected:
            return "Command requires an active Cast connection."
        case .noLoadedMedia:
            return "Command requires a loaded PreparedStream."
        case let .invalidMediaURL(url):
            return "Invalid media URL: \(url.absoluteString)"
        case let .networkFailure(message),
             let .deviceUnavailable(message),
             let .loadFailed(message),
             let .disconnected(message),
             let .unsupportedOperation(message),
             let .commandFailed(message):
            return message
        }
    }

    var logCategory: String {
        "Cast"
    }
}

enum TranscodingError: AppError, Equatable {
    case executableMissing
    case alreadyRunning(UUID)
    case processFailed(status: Int32, stderr: String)
    case cancelled
    case outputUnavailable(String)

    var userMessage: String {
        switch self {
        case .executableMissing:
            return "ffmpeg is missing, so transcoding cannot start."
        case .alreadyRunning:
            return "A transcoding job is already running for this file."
        case .processFailed:
            return "Transcoding failed."
        case .cancelled:
            return "Transcoding was cancelled."
        case .outputUnavailable:
            return "The transcoded output is not available yet."
        }
    }

    var technicalDetails: String {
        switch self {
        case .executableMissing:
            return "BinaryLocator could not find ffmpeg."
        case let .alreadyRunning(id):
            return "Running job id: \(id.uuidString)"
        case let .processFailed(status, stderr):
            return "ffmpeg exited with status \(status): \(stderr)"
        case .cancelled:
            return "The ffmpeg process was terminated by OpenFlowCast."
        case let .outputUnavailable(message):
            return message
        }
    }

    var logCategory: String {
        "Transcoding"
    }
}

enum SessionError: AppError, Equatable {
    case invalidTransition(from: AppSessionState, to: AppSessionState)
    case busy(AppSessionState)
    case notReady(String)
    case invalidPreparedURL(URL)

    var userMessage: String {
        switch self {
        case .invalidTransition:
            return "The playback session cannot move to that state."
        case .busy:
            return "The playback session is already busy."
        case .notReady:
            return "The playback session is not ready."
        case .invalidPreparedURL:
            return "The prepared media URL is not valid."
        }
    }

    var technicalDetails: String {
        switch self {
        case let .invalidTransition(from, to):
            return "Invalid transition from \(from.title) to \(to.title)."
        case let .busy(state):
            return "Session is busy in state \(state.title)."
        case let .notReady(message):
            return message
        case let .invalidPreparedURL(url):
            return "Invalid prepared URL: \(url.absoluteString)"
        }
    }

    var logCategory: String {
        "Session"
    }
}

enum OpenFlowCastError: AppError {
    case executableNotFound(String)
    case processFailed(executable: String, status: Int32, stderr: String)
    case invalidProcessOutput(String)
    case mediaInspectionFailed(String)
    case unsupportedMedia([String])
    case discoveryFailed(String)
    case streamPreparationFailed(String)
    case httpServerFailed(String)
    case castFailed(String)
    case subtitleFailed(String)

    var userMessage: String {
        switch self {
        case let .executableNotFound(name):
            return "\(name) was not found. Install it with Homebrew or add it to PATH."
        case let .processFailed(executable, status, stderr):
            return "\(executable) failed with status \(status): \(stderr)"
        case let .invalidProcessOutput(message):
            return "Invalid process output: \(message)"
        case let .mediaInspectionFailed(message):
            return "Media inspection failed: \(message)"
        case let .unsupportedMedia(reasons):
            return "Unsupported media: \(reasons.joined(separator: ", "))"
        case let .discoveryFailed(message):
            return "Device discovery failed: \(message)"
        case let .streamPreparationFailed(message):
            return "Stream preparation failed: \(message)"
        case let .httpServerFailed(message):
            return "HTTP server failed: \(message)"
        case let .castFailed(message):
            return "Cast failed: \(message)"
        case let .subtitleFailed(message):
            return "Subtitle error: \(message)"
        }
    }

    var technicalDetails: String {
        userMessage
    }

    var logCategory: String {
        switch self {
        case .mediaInspectionFailed, .unsupportedMedia, .invalidProcessOutput:
            return "Media"
        case .discoveryFailed:
            return "Discovery"
        case .streamPreparationFailed:
            return "Session"
        case .httpServerFailed:
            return "Network"
        case .castFailed:
            return "Cast"
        case .subtitleFailed:
            return "Subtitle"
        case .executableNotFound, .processFailed:
            return "Process"
        }
    }
}

extension Error {
    var userFacingMessage: String {
        (self as? AppError)?.userMessage ?? localizedDescription
    }

    var technicalLogMessage: String {
        (self as? AppError)?.technicalDetails ?? localizedDescription
    }

    var appLogCategory: String {
        (self as? AppError)?.logCategory ?? "App"
    }
}
