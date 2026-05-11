import Foundation

enum MediaInspectionError: LocalizedError {
    case ffprobeNotFound
    case processFailed(String)
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .ffprobeNotFound: return "ffprobe introuvable dans PATH."
        case let .processFailed(message): return "Échec ffprobe: \(message)"
        case .invalidJSON: return "Réponse ffprobe invalide."
        }
    }
}

enum StreamPreparationError: LocalizedError {
    case listenerFailed
    case unsupportedInput

    var errorDescription: String? {
        switch self {
        case .listenerFailed: return "Impossible de démarrer le serveur HTTP local."
        case .unsupportedInput: return "Entrée non supportée pour streaming local."
        }
    }
}

enum CastTransportError: LocalizedError {
    case notConnected
    case unsupported
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "Aucun appareil connecté."
        case .unsupported: return "Opération Cast non supportée par le transport actif."
        case let .operationFailed(message): return "Échec transport Cast: \(message)"
        }
    }
}
