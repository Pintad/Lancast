import Foundation

enum PlaybackDeviceType: String, Equatable {
    case chromecast = "Chromecast"
    case googleCast = "Google Cast"
    case developmentMock = "Mock"
    case unknown = "Unknown"

    var displayTitle: String {
        switch self {
        case .chromecast, .googleCast:
            return "Chromecast"
        case .developmentMock:
            return "Mock Receiver"
        case .unknown:
            return "Device"
        }
    }
}

enum PlaybackDeviceDiscoveryState: String, Equatable {
    case detected = "Detected"
    case reachable = "Reachable"
    case ready = "Ready"
    case unavailable = "Unavailable"
    case failed = "Failed"

    var displayTitle: String {
        switch self {
        case .detected:
            return "Detected"
        case .reachable:
            return "Reachable"
        case .ready:
            return "Ready"
        case .unavailable:
            return "Unavailable"
        case .failed:
            return "Failed"
        }
    }
}

struct PlaybackDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let bonjourName: String?
    let host: String?
    let port: Int?
    let modelName: String?
    let type: PlaybackDeviceType
    let isAvailable: Bool
    let discoveryState: PlaybackDeviceDiscoveryState
    let lastSeen: Date?
    let lastError: String?

    var endpointDescription: String {
        if let host, let port {
            return "\(host):\(port)"
        }

        if let host {
            return host
        }

        if let port {
            return "Port \(port)"
        }

        return "No endpoint"
    }

    var isMock: Bool {
        type == .developmentMock
    }

    var isCastReady: Bool {
        discoveryState == .ready
    }

    var isReachableForValidation: Bool {
        discoveryState == .reachable || discoveryState == .ready
    }
}
