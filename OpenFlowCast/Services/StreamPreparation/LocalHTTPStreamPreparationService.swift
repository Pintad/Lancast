import Foundation
import Network

final class LocalHTTPStreamPreparationService: StreamPreparationServiceProtocol {
    private let transcoder: TranscodingServiceProtocol
    private let logger: LoggingServiceProtocol
    private var listener: NWListener?
    private var currentFileURL: URL?
    private var currentDecision: StreamDecision = .directPlay(reason: "")

    init(transcoder: TranscodingServiceProtocol, logger: LoggingServiceProtocol) {
        self.transcoder = transcoder
        self.logger = logger
    }

    func decide(mediaInfo: MediaInfo) -> StreamDecision {
        let containerSupported = ["mp4", "mov", "matroska,webm"].contains(mediaInfo.container)
        let videoSupported = ["h264", "hevc", "vp9"].contains(mediaInfo.videoCodec ?? "")
        if containerSupported && videoSupported {
            return .directPlay(reason: "Container/codec compatibles")
        }
        return .needsTranscoding(reason: "Container ou codec potentiellement incompatible")
    }

    func prepareStream(for mediaURL: URL, decision: StreamDecision) async throws -> URL {
        currentFileURL = mediaURL
        currentDecision = decision

        if case .needsTranscoding = decision {
            try transcoder.startTranscoding(inputURL: mediaURL)
        }

        let port = try startHTTPServerIfNeeded()
        logger.info("Serveur HTTP local prêt sur port \(port)")
        return URL(string: "http://127.0.0.1:\(port)/media")!
    }

    func stop() {
        listener?.cancel()
        listener = nil
        transcoder.stop()
    }

    private func startHTTPServerIfNeeded() throws -> UInt16 {
        if let port = listener?.port?.rawValue {
            return port
        }

        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection: connection)
        }
        listener.start(queue: .global())
        self.listener = listener

        guard let port = listener.port?.rawValue else { throw StreamPreparationError.listenerFailed }
        return port
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: .global())
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] _, _, _, _ in
            guard let self, let fileURL = self.currentFileURL else {
                connection.cancel()
                return
            }
            do {
                let data = try Data(contentsOf: fileURL)
                let header = "HTTP/1.1 200 OK\r\nContent-Length: \(data.count)\r\nContent-Type: video/mp4\r\nConnection: close\r\n\r\n"
                connection.send(content: header.data(using: .utf8)! + data, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            } catch {
                let header = "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n"
                connection.send(content: header.data(using: .utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }
}
