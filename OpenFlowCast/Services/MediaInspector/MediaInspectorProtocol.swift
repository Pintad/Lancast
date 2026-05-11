import Foundation

protocol MediaInspectorProtocol {
    func inspect(url: URL) async throws -> MediaMetadata
}

