import Foundation
import Network

protocol LocalStreamingServerProtocol: AnyObject {
    var streamURL: URL? { get }
    func startServing(fileURL: URL) throws
    func stop()
}

enum LocalStreamingServerError: LocalizedError {
    case failedToStart
    case invalidRequest

    var errorDescription: String? {
        switch self {
        case .failedToStart:
            return "Impossible de démarrer le serveur local."
        case .invalidRequest:
            return "Requête HTTP invalide."
        }
    }
}

final class LocalStreamingServer: LocalStreamingServerProtocol {
    private let logger: LoggingServiceProtocol
    private var listener: NWListener?
    private var currentFileURL: URL?

    private(set) var streamURL: URL?

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func startServing(fileURL: URL) throws {
        stop()
        currentFileURL = fileURL

        let parameters = NWParameters.tcp
        let listener = try NWListener(using: parameters, on: .any)

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection: connection)
        }

        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if let port = listener.port {
                    self.streamURL = URL(string: "http://127.0.0.1:\(port)/video")
                    self.logger.info("HTTP server prêt: \(self.streamURL?.absoluteString ?? "-")")
                }
            case .failed(let error):
                self.logger.error("HTTP server erreur: \(error.localizedDescription)")
            default:
                break
            }
        }

        listener.start(queue: .global(qos: .utility))
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        streamURL = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: .global(qos: .utility))

        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, _, _ in
            guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            guard request.contains("GET /video") else {
                self.sendNotFound(connection: connection)
                return
            }

            guard let fileURL = self.currentFileURL else {
                self.sendServerError(connection: connection)
                return
            }

            self.sendVideo(connection: connection, fileURL: fileURL)
        }
    }

    private func sendVideo(connection: NWConnection, fileURL: URL) {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            sendServerError(connection: connection)
            return
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.intValue ?? 0

        let header = """
        HTTP/1.1 200 OK\r
        Content-Type: video/mp4\r
        Content-Length: \(fileSize)\r
        Accept-Ranges: bytes\r
        Connection: close\r
        \r
        """

        connection.send(content: header.data(using: .utf8), completion: .contentProcessed { [weak self] error in
            if let error {
                self?.logger.error("HTTP send header error: \(error.localizedDescription)")
                connection.cancel()
                return
            }
            self?.streamFile(connection: connection, handle: handle)
        })
    }

    private func streamFile(connection: NWConnection, handle: FileHandle) {
        let chunkSize = 64 * 1024

        func sendNextChunk() {
            autoreleasepool {
                do {
                    let data = try handle.read(upToCount: chunkSize) ?? Data()
                    if data.isEmpty {
                        try? handle.close()
                        connection.cancel()
                        return
                    }
                    connection.send(content: data, completion: .contentProcessed { error in
                        if error != nil {
                            try? handle.close()
                            connection.cancel()
                            return
                        }
                        sendNextChunk()
                    })
                } catch {
                    try? handle.close()
                    connection.cancel()
                }
            }
        }

        sendNextChunk()
    }

    private func sendNotFound(connection: NWConnection) {
        let response = "HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n"
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sendServerError(connection: NWConnection) {
        let response = "HTTP/1.1 500 Internal Server Error\r\nConnection: close\r\n\r\n"
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
