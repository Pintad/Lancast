import Foundation
import Network

protocol HTTPStreamingServerProtocol: AnyObject {
    func start() throws
    func registerFile(_ fileURL: URL, routePrefix: String, suggestedName: String) throws -> URL
    func registerDirectory(_ directoryURL: URL, routePrefix: String, routeName: String, indexFileName: String) throws -> URL
    func stop()
}

final class LocalHTTPStreamingServer: HTTPStreamingServerProtocol {
    private enum Route {
        case file(URL)
        case directory(URL)
    }

    private let logger: LoggingServiceProtocol
    private let queue = DispatchQueue(label: "OpenFlowCast.HTTPStreamingServer")
    private let routeLock = NSLock()
    private var listener: NWListener?
    private var routes: [String: Route] = [:]
    private var activeConnectionCount = 0
    private var publicHost: String?

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func start() throws {
        if listener != nil {
            logger.log(.debug, category: "HTTPServer", "Start requested while already running")
            return
        }

        let readySemaphore = DispatchSemaphore(value: 0)
        var startupError: NWError?
        guard let host = LocalIPAddress.primaryIPv4() else {
            throw NetworkError.noReachableLocalAddress
        }

        let listener: NWListener
        do {
            listener = try NWListener(using: .tcp, on: 0)
        } catch {
            throw NetworkError.portUnavailable(error.localizedDescription)
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection: connection)
        }
        listener.stateUpdateHandler = { [weak self] state in
            if case .ready = state {
                readySemaphore.signal()
            } else if case let .failed(error) = state {
                startupError = error
                readySemaphore.signal()
            }

            self?.handle(listenerState: state)
        }

        self.listener = listener
        self.publicHost = host
        listener.start(queue: queue)

        if readySemaphore.wait(timeout: .now() + 2) == .timedOut {
            logger.log(.warning, category: "HTTPServer", "Listener start timed out; continuing while Network framework finishes startup")
        }

        if let startupError {
            self.listener = nil
            self.publicHost = nil
            throw NetworkError.httpServerFailed(startupError.localizedDescription)
        }
    }

    func registerFile(_ fileURL: URL, routePrefix: String, suggestedName: String) throws -> URL {
        try ensureRunning()
        let route = "/\(routePrefix)/\(UUID().uuidString)/\(suggestedName.urlPathEscaped)"
        routeLock.withLock {
            routes[route] = .file(fileURL)
        }
        let url = try publicURL(path: route)
        logger.log(.info, category: "HTTPServer", "Registered file route \(url.absoluteString)")
        return url
    }

    func registerDirectory(_ directoryURL: URL, routePrefix: String, routeName: String, indexFileName: String) throws -> URL {
        try ensureRunning()
        let route = "/\(routePrefix)/\(routeName.urlPathEscaped)"
        routeLock.withLock {
            routes[route] = .directory(directoryURL)
        }
        let url = try publicURL(path: "\(route)/\(indexFileName.urlPathEscaped)")
        logger.log(.info, category: "HTTPServer", "Registered directory route \(url.absoluteString)")
        return url
    }

    func stop() {
        listener?.cancel()
        listener = nil
        publicHost = nil
        activeConnectionCount = 0
        routeLock.withLock {
            routes.removeAll()
        }
        logger.log(.info, category: "HTTPServer", "Stopped")
    }

    private func ensureRunning() throws {
        if listener == nil {
            try start()
        }
    }

    private func publicURL(path: String) throws -> URL {
        guard let listener, let port = listener.port else {
            throw NetworkError.portUnavailable("Server port is not available")
        }

        guard let host = publicHost else {
            throw NetworkError.noReachableLocalAddress
        }

        guard let url = URL(string: "http://\(host):\(port.rawValue)\(path)") else {
            throw NetworkError.httpServerFailed("Could not build local stream URL")
        }

        return url
    }

    private func handle(listenerState state: NWListener.State) {
        switch state {
        case .ready:
            if let port = listener?.port {
                let host = publicHost ?? LocalIPAddress.primaryIPv4() ?? "unavailable"
                logger.log(.info, category: "HTTPServer", "Listening on http://\(host):\(port.rawValue)")
            }
        case let .failed(error):
            logger.log(.error, category: "HTTPServer", "Listener failed: \(error)")
        case .cancelled:
            logger.log(.debug, category: "HTTPServer", "Listener cancelled")
        default:
            break
        }
    }

    private func handle(connection: NWConnection) {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }

            if case .ready = state {
                self.activeConnectionCount += 1
                self.logger.log(.debug, category: "HTTPServer", "Connection ready (\(self.activeConnectionCount) active)")
            }

            if case .cancelled = state {
                self.activeConnectionCount = max(0, self.activeConnectionCount - 1)
            }

            if case let .failed(error) = state {
                self.activeConnectionCount = max(0, self.activeConnectionCount - 1)
                self.logger.log(.warning, category: "HTTPServer", "Connection failed: \(error)")
            }
        }

        connection.start(queue: queue)
        receiveRequest(on: connection)
    }

    private func receiveRequest(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, error in
            guard let self else { return }

            if let error {
                self.logger.log(.warning, category: "HTTPServer", "Request read failed: \(error)")
                connection.cancel()
                return
            }

            guard let data, let request = HTTPRequest(data: data) else {
                self.logger.log(.warning, category: "HTTPServer", "Received invalid HTTP request")
                self.sendStatus(400, reason: "Bad Request", connection: connection)
                return
            }

            self.respond(to: request, connection: connection)
        }
    }

    private func respond(to request: HTTPRequest, connection: NWConnection) {
        guard request.method == "GET" || request.method == "HEAD" else {
            logger.log(.warning, category: "HTTPServer", "Rejected \(request.method) \(request.path)")
            sendStatus(405, reason: "Method Not Allowed", connection: connection)
            return
        }

        guard let fileURL = resolveFile(for: request.path) else {
            logger.log(.warning, category: "HTTPServer", "Route not found: \(request.path)")
            sendStatus(404, reason: "Not Found", connection: connection)
            return
        }

        if let rangeHeader = request.rangeHeader {
            logger.log(.debug, category: "HTTPServer", "\(request.method) \(request.path) Range: \(rangeHeader)")
        } else {
            logger.log(.debug, category: "HTTPServer", "\(request.method) \(request.path)")
        }

        do {
            try sendFile(fileURL, request: request, connection: connection)
        } catch {
            logger.log(.error, category: "HTTPServer", "Could not serve \(fileURL.lastPathComponent): \(error.localizedDescription)")
            sendStatus(500, reason: "Internal Server Error", connection: connection)
        }
    }

    private func resolveFile(for path: String) -> URL? {
        routeLock.lock()
        let snapshot = routes
        routeLock.unlock()

        if case let .file(url) = snapshot[path] {
            return url
        }

        for (route, destination) in snapshot {
            guard case let .directory(directoryURL) = destination else { continue }
            guard path == route || path.hasPrefix(route + "/") else { continue }

            let relativePath = path == route ? "" : String(path.dropFirst(route.count + 1))
            guard !relativePath.contains("..") else { return nil }
            return directoryURL.appendingPathComponent(relativePath.removingPercentEncoding ?? relativePath)
        }

        return nil
    }

    private func sendFile(_ fileURL: URL, request: HTTPRequest, connection: NWConnection) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let fileSize = attributes[.size] as? UInt64 ?? 0
        let range = request.rangeHeader.flatMap { HTTPByteRange(header: $0, fileSize: fileSize) }

        if request.rangeHeader != nil, range == nil {
            sendRangeNotSatisfiable(fileSize: fileSize, connection: connection)
            return
        }

        let statusCode = range == nil ? 200 : 206
        let reason = range == nil ? "OK" : "Partial Content"
        let start = range?.start ?? 0
        let end = range?.end ?? (fileSize == 0 ? 0 : fileSize - 1)
        let contentLength = end >= start ? end - start + 1 : 0

        var headers = [
            "HTTP/1.1 \(statusCode) \(reason)",
            "Content-Type: \(MIMEType.forPathExtension(fileURL.pathExtension))",
            "Content-Length: \(contentLength)",
            "Accept-Ranges: bytes",
            "Cache-Control: no-cache",
            "Access-Control-Allow-Origin: *",
            "Connection: close"
        ]

        if let range {
            headers.append("Content-Range: bytes \(range.start)-\(range.end)/\(fileSize)")
        }

        headers.append("")
        headers.append("")

        let headerData = Data(headers.joined(separator: "\r\n").utf8)

        connection.send(content: headerData, completion: .contentProcessed { [weak self] error in
            guard let self else { return }

            if let error {
                self.logger.log(.warning, category: "HTTPServer", "Header send failed: \(error)")
                connection.cancel()
                return
            }

            if request.method == "HEAD" {
                connection.cancel()
                return
            }

            guard contentLength > 0 else {
                connection.cancel()
                return
            }

            self.sendBytes(fileURL: fileURL, start: start, remaining: contentLength, connection: connection)
        })
    }

    private func sendBytes(fileURL: URL, start: UInt64, remaining: UInt64, connection: NWConnection) {
        guard remaining > 0 else {
            connection.cancel()
            return
        }

        do {
            let handle = try FileHandle(forReadingFrom: fileURL)
            try handle.seek(toOffset: start)
            sendChunk(handle: handle, remaining: remaining, connection: connection)
        } catch {
            logger.log(.error, category: "HTTPServer", "File read failed: \(error.localizedDescription)")
            connection.cancel()
        }
    }

    private func sendChunk(handle: FileHandle, remaining: UInt64, connection: NWConnection) {
        guard remaining > 0 else {
            try? handle.close()
            connection.cancel()
            return
        }

        let chunkSize = Int(min(remaining, 64 * 1024))
        let data = handle.readData(ofLength: chunkSize)

        guard !data.isEmpty else {
            try? handle.close()
            connection.cancel()
            return
        }

        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self else { return }

            if let error {
                self.logger.log(.warning, category: "HTTPServer", "Chunk send failed: \(error)")
                try? handle.close()
                connection.cancel()
                return
            }

            self.sendChunk(handle: handle, remaining: remaining - UInt64(data.count), connection: connection)
        })
    }

    private func sendStatus(_ code: Int, reason: String, connection: NWConnection) {
        let body = "\(code) \(reason)\n"
        let response = [
            "HTTP/1.1 \(code) \(reason)",
            "Content-Type: text/plain; charset=utf-8",
            "Content-Length: \(body.utf8.count)",
            "Cache-Control: no-cache",
            "Access-Control-Allow-Origin: *",
            "Connection: close",
            "",
            body
        ].joined(separator: "\r\n")

        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sendRangeNotSatisfiable(fileSize: UInt64, connection: NWConnection) {
        let response = [
            "HTTP/1.1 416 Range Not Satisfiable",
            "Content-Range: bytes */\(fileSize)",
            "Content-Length: 0",
            "Accept-Ranges: bytes",
            "Cache-Control: no-cache",
            "Access-Control-Allow-Origin: *",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")

        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]

    init?(data: Data) {
        guard let text = String(data: data, encoding: .utf8) else {
            return nil
        }

        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            return nil
        }

        let requestParts = requestLine.split(separator: " ")
        guard requestParts.count >= 2 else {
            return nil
        }

        method = String(requestParts[0])
        path = String(requestParts[1]).removingPercentEncoding ?? String(requestParts[1])

        var parsedHeaders: [String: String] = [:]
        for line in lines.dropFirst() where line.contains(":") {
            let parts = line.split(separator: ":", maxSplits: 1)
            let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            parsedHeaders[key] = value
        }
        headers = parsedHeaders
    }

    var rangeHeader: String? {
        headers["range"]
    }
}

private struct HTTPByteRange {
    let start: UInt64
    let end: UInt64

    init?(header: String, fileSize: UInt64) {
        guard fileSize > 0 else { return nil }
        guard header.hasPrefix("bytes=") else { return nil }
        let rangeText = header.dropFirst("bytes=".count)
        let bounds = rangeText.split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }

        if bounds[0].isEmpty, let suffixLength = UInt64(bounds[1]), suffixLength > 0 {
            start = fileSize > suffixLength ? fileSize - suffixLength : 0
            end = max(fileSize, 1) - 1
            return
        }

        guard let parsedStart = UInt64(bounds[0]), parsedStart < fileSize else { return nil }
        start = parsedStart

        if bounds[1].isEmpty {
            end = max(fileSize, 1) - 1
        } else if let parsedEnd = UInt64(bounds[1]) {
            end = min(parsedEnd, max(fileSize, 1) - 1)
        } else {
            return nil
        }

        guard end >= start else { return nil }
    }
}

private enum MIMEType {
    static func forPathExtension(_ pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "mp4", "m4v":
            return "video/mp4"
        case "mov":
            return "video/quicktime"
        case "webm":
            return "video/webm"
        case "mkv":
            return "video/x-matroska"
        case "m3u8":
            return "application/vnd.apple.mpegurl"
        case "ts":
            return "video/mp2t"
        case "srt":
            return "application/x-subrip; charset=utf-8"
        default:
            return "application/octet-stream"
        }
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}

private extension String {
    var urlPathEscaped: String {
        addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? self
    }
}
