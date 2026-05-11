import Combine
import Foundation
import Network

final class ChromecastTransport: CastTransportProtocol, @unchecked Sendable {
    private enum Namespace {
        static let connection = "urn:x-cast:com.google.cast.tp.connection"
        static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
        static let receiver = "urn:x-cast:com.google.cast.receiver"
        static let media = "urn:x-cast:com.google.cast.media"
    }

    private let logger: LoggingServiceProtocol
    private let queue = DispatchQueue(label: "OpenFlowCast.ChromecastTransport")
    private let sourceID = "sender-\(UUID().uuidString.prefix(8))"
    private var connection: NWConnection?
    private var requestID = 1
    private var receiverTransportID: String?
    private var receiverSessionID: String?
    private var mediaSessionID: Int?
    private var pendingRequests: [Int: CheckedContinuation<[String: Any], Error>] = [:]

    @Published private var status: PlaybackStatus = .idle
    @Published private var sessionInfo: CastSessionInfo = .disconnected

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    var statusPublisher: AnyPublisher<PlaybackStatus, Never> {
        $status.eraseToAnyPublisher()
    }

    var sessionInfoPublisher: AnyPublisher<CastSessionInfo, Never> {
        $sessionInfo.eraseToAnyPublisher()
    }

    func connect(to device: PlaybackDevice) async throws {
        guard let host = device.host, let port = device.port else {
            throw CastError.deviceUnavailable("Missing host or port for \(device.name)")
        }

        logger.log(.info, category: "CastTransport", "Chromecast V2 connect to \(device.name) at \(device.endpointDescription)")
        await updateStatus {
            $0.state = .connecting
            $0.device = device
            $0.message = "Connecting to Chromecast"
        }
        await updateSession {
            $0.state = .connecting
            $0.transportKind = .chromecastV2
            $0.connectionState = .connecting
            $0.device = device
            $0.capabilities = CastDeviceCapabilities(
                supportsH264: true,
                supportsAAC: true,
                supportsHLS: true,
                supportsSubtitles: false,
                maxResolution: nil
            )
            $0.lastCommand = "connect"
            $0.message = "Opening Cast V2 TLS connection"
        }

        let nwConnection = makeConnection(host: host, port: port)
        connection = nwConnection
        try await waitUntilReady(nwConnection)
        startReceiveLoop(on: nwConnection)

        try await sendJSON(
            namespace: Namespace.connection,
            destinationID: "receiver-0",
            payload: ["type": "CONNECT"],
            expectsResponse: false
        )

        let receiverStatus = try await sendJSONRequest(
            namespace: Namespace.receiver,
            destinationID: "receiver-0",
            type: "LAUNCH",
            payload: [
                "appId": "CC1AD845"
            ],
            timeoutSeconds: 8
        )

        try applyReceiverStatus(receiverStatus)

        guard let receiverTransportID else {
            throw CastError.commandFailed("Default Media Receiver launched without a transportId")
        }

        try await sendJSON(
            namespace: Namespace.connection,
            destinationID: receiverTransportID,
            payload: ["type": "CONNECT"],
            expectsResponse: false
        )

        await updateStatus {
            $0.state = .idle
            $0.message = "Connected to Chromecast"
        }
        await updateSession {
            $0.state = .connected
            $0.connectionState = .connected
            $0.message = "Connected to Default Media Receiver"
        }
    }

    func disconnect() async {
        logger.log(.info, category: "CastTransport", "Chromecast disconnect")
        connection?.cancel()
        connection = nil
        receiverTransportID = nil
        receiverSessionID = nil
        mediaSessionID = nil
        resumePendingRequests(with: CastError.disconnected("Transport disconnected"))

        await updateStatus { $0 = .idle }
        await updateSession { $0 = .disconnected }
    }

    func load(stream: PreparedStream) async throws {
        guard let receiverTransportID else {
            throw CastError.notConnected
        }

        guard let scheme = stream.mediaURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              stream.mediaURL.host != nil else {
            throw CastError.invalidMediaURL(stream.mediaURL)
        }

        let contentType = stream.mode == .transcoded ? "application/x-mpegURL" : "video/mp4"
        logger.log(.info, category: "CastTransport", "Chromecast load URL \(stream.mediaURL.absoluteString)")
        await updateStatus {
            $0.state = .buffering
            $0.position = 0
            $0.duration = stream.metadata.duration
            $0.message = "Loading Chromecast media"
        }
        await updateSession {
            $0.state = .loading
            $0.loadedURL = stream.mediaURL
            $0.streamMode = stream.mode
            $0.mediaMetadata = CastMediaMetadata(
                title: stream.metadata.fileURL.lastPathComponent,
                contentType: contentType,
                duration: stream.metadata.duration,
                streamMode: stream.mode,
                subtitleURL: stream.subtitleURL
            )
            $0.lastCommand = "load"
            $0.message = "Sending media URL"
        }

        var payload: [String: Any] = [
            "autoplay": true,
            "currentTime": 0,
            "media": [
                "contentId": stream.mediaURL.absoluteString,
                "streamType": "BUFFERED",
                "contentType": contentType,
                "metadata": [
                    "metadataType": 0,
                    "title": stream.metadata.fileURL.lastPathComponent
                ]
            ]
        ]

        if let receiverSessionID {
            payload["sessionId"] = receiverSessionID
        }

        let mediaStatus = try await sendJSONRequest(
            namespace: Namespace.media,
            destinationID: receiverTransportID,
            type: "LOAD",
            payload: payload,
            timeoutSeconds: 10
        )

        try applyMediaStatus(mediaStatus)
    }

    func play() async throws {
        try await sendMediaCommand(type: "PLAY")
    }

    func pause() async throws {
        try await sendMediaCommand(type: "PAUSE")
    }

    func stop() async throws {
        try await sendMediaCommand(type: "STOP")
    }

    func seek(to position: TimeInterval) async throws {
        try await sendMediaCommand(type: "SEEK", extra: ["currentTime": max(0, position)])
    }

    func setVolume(_ volume: Double) async throws {
        guard let connection else {
            throw CastError.notConnected
        }

        let clamped = min(max(volume, 0), 1)
        _ = connection
        _ = try await sendJSONRequest(
            namespace: Namespace.receiver,
            destinationID: "receiver-0",
            type: "SET_VOLUME",
            payload: ["volume": ["level": clamped]],
            timeoutSeconds: 5
        )

        await updateStatus { $0.volume = clamped }
    }

    private func sendMediaCommand(type: String, extra: [String: Any] = [:]) async throws {
        guard let receiverTransportID else {
            throw CastError.notConnected
        }

        guard let mediaSessionID else {
            throw CastError.noLoadedMedia
        }

        var payload = extra
        payload["mediaSessionId"] = mediaSessionID

        logger.log(.info, category: "CastTransport", "Chromecast command \(type)")
        let response = try await sendJSONRequest(
            namespace: Namespace.media,
            destinationID: receiverTransportID,
            type: type,
            payload: payload,
            timeoutSeconds: 6
        )
        try applyMediaStatus(response)
    }

    private func makeConnection(host: String, port: Int) -> NWConnection {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, completion in
            completion(true)
        }, queue)

        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        return NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(port)) ?? 8009, using: parameters)
    }

    private func waitUntilReady(_ connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let resumeGate = ResumeOnceGate()
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    resumeGate.resume {
                        continuation.resume()
                    }
                case let .failed(error):
                    resumeGate.resume {
                        continuation.resume(throwing: CastError.networkFailure(error.localizedDescription))
                        Task { await self?.markFailed("Connection failed: \(error.localizedDescription)") }
                    }
                case .cancelled:
                    resumeGate.resume {
                        continuation.resume(throwing: CastError.disconnected("Connection cancelled"))
                    }
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    private func startReceiveLoop(on connection: NWConnection) {
        receiveHeader(on: connection)
    }

    private func receiveHeader(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, _, error in
            guard let self else { return }

            if let error {
                self.handleReceiveFailure(error.localizedDescription)
                return
            }

            guard let data, data.count == 4 else {
                self.handleReceiveFailure("Cast frame header was incomplete")
                return
            }

            let length = data.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            self.receiveBody(on: connection, length: Int(length))
        }
    }

    private func receiveBody(on connection: NWConnection, length: Int) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
            guard let self else { return }

            if let error {
                self.handleReceiveFailure(error.localizedDescription)
                return
            }

            if let data, let message = CastV2Message(data: data) {
                self.handle(message)
            }

            self.receiveHeader(on: connection)
        }
    }

    private func handle(_ message: CastV2Message) {
        guard let payload = message.payloadUTF8,
              let json = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let type = object["type"] as? String else {
            return
        }

        if message.namespace == Namespace.heartbeat, type == "PING" {
            Task {
                try? await sendJSON(
                    namespace: Namespace.heartbeat,
                    destinationID: message.sourceID,
                    payload: ["type": "PONG"],
                    expectsResponse: false
                )
            }
            return
        }

        if type == "RECEIVER_STATUS" {
            try? applyReceiverStatus(object)
        }

        if type == "MEDIA_STATUS" {
            try? applyMediaStatus(object)
        }

        if type == "LOAD_FAILED" {
            resume(requestID: object["requestId"] as? Int, with: CastError.loadFailed(payload))
            Task { await markFailed("Load failed") }
            return
        }

        if let requestID = object["requestId"] as? Int {
            resume(requestID: requestID, with: object)
        }
    }

    private func sendJSONRequest(
        namespace: String,
        destinationID: String,
        type: String,
        payload: [String: Any],
        timeoutSeconds: TimeInterval
    ) async throws -> [String: Any] {
        try await withTimeout(seconds: timeoutSeconds) { [self] in
            try await withCheckedThrowingContinuation { continuation in
                let requestID = self.nextRequestID()
                var requestPayload = payload
                requestPayload["type"] = type
                requestPayload["requestId"] = requestID
                self.pendingRequests[requestID] = continuation

                Task {
                    do {
                        try await self.sendJSON(
                            namespace: namespace,
                            destinationID: destinationID,
                            payload: requestPayload,
                            expectsResponse: true
                        )
                    } catch {
                        self.resume(requestID: requestID, with: error)
                    }
                }
            }
        }
    }

    private func sendJSON(
        namespace: String,
        destinationID: String,
        payload: [String: Any],
        expectsResponse: Bool
    ) async throws {
        guard let connection else {
            throw CastError.notConnected
        }

        let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [])
        guard let payloadString = String(data: payloadData, encoding: .utf8) else {
            throw CastError.commandFailed("Could not encode Cast JSON payload")
        }

        let message = CastV2Message(
            sourceID: sourceID,
            destinationID: destinationID,
            namespace: namespace,
            payloadUTF8: payloadString
        )
        let data = message.framedData()

        if !expectsResponse {
            logger.log(.debug, category: "CastTransport", "Cast send \(namespace): \(payloadString)")
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: CastError.networkFailure(error.localizedDescription))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private func applyReceiverStatus(_ object: [String: Any]) throws {
        guard let status = object["status"] as? [String: Any],
              let applications = status["applications"] as? [[String: Any]],
              let app = applications.first else {
            return
        }

        receiverTransportID = app["transportId"] as? String
        receiverSessionID = app["sessionId"] as? String
        logger.log(.info, category: "CastTransport", "Receiver transportId: \(receiverTransportID ?? "missing")")
    }

    private func applyMediaStatus(_ object: [String: Any]) throws {
        guard let statuses = object["status"] as? [[String: Any]], let first = statuses.first else {
            return
        }

        let mediaSessionID = first["mediaSessionId"] as? Int
        let playerState = first["playerState"] as? String
        let currentTime = first["currentTime"] as? TimeInterval
        let idleReason = first["idleReason"] as? String
        self.mediaSessionID = mediaSessionID ?? self.mediaSessionID

        let transportState: PlaybackTransportState
        let sessionState: CastSessionState
        switch playerState {
        case "PLAYING":
            transportState = .playing
            sessionState = .playing
        case "PAUSED":
            transportState = .paused
            sessionState = .paused
        case "BUFFERING":
            transportState = .buffering
            sessionState = .buffering
        case "IDLE":
            transportState = .stopped
            sessionState = .stopped
        default:
            transportState = .buffering
            sessionState = .buffering
        }

        logger.log(.info, category: "CastTransport", "Media status: \(playerState ?? "unknown")")
        Task {
            await updateStatus {
                $0.state = transportState
                $0.position = currentTime ?? $0.position
                $0.message = idleReason ?? playerState
            }
            await updateSession {
                $0.state = sessionState
                $0.mediaStatus = CastMediaStatus(
                    mediaSessionID: self.mediaSessionID,
                    playerState: playerState,
                    currentTime: currentTime,
                    idleReason: idleReason
                )
                $0.message = idleReason ?? playerState
            }
        }
    }

    private func nextRequestID() -> Int {
        defer { requestID += 1 }
        return requestID
    }

    private func resume(requestID: Int?, with result: [String: Any]) {
        guard let requestID, let continuation = pendingRequests.removeValue(forKey: requestID) else {
            return
        }

        continuation.resume(returning: result)
    }

    private func resume(requestID: Int?, with error: Error) {
        guard let requestID, let continuation = pendingRequests.removeValue(forKey: requestID) else {
            return
        }

        continuation.resume(throwing: error)
    }

    private func resumePendingRequests(with error: Error) {
        let requests = pendingRequests
        pendingRequests.removeAll()
        for continuation in requests.values {
            continuation.resume(throwing: error)
        }
    }

    private func handleReceiveFailure(_ message: String) {
        logger.log(.error, category: "CastTransport", "Receive failed: \(message)")
        resumePendingRequests(with: CastError.disconnected(message))
        Task { await markFailed(message) }
    }

    @MainActor
    private func updateStatus(_ update: (inout PlaybackStatus) -> Void) {
        update(&status)
    }

    @MainActor
    private func updateSession(_ update: (inout CastSessionInfo) -> Void) {
        update(&sessionInfo)
    }

    @MainActor
    private func markFailed(_ message: String) {
        status.state = .failed
        status.message = message
        sessionInfo.state = .failed
        sessionInfo.connectionState = .failed
        sessionInfo.message = message
    }

    private func withTimeout<T>(
        seconds: TimeInterval,
        operation: @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw CastError.commandFailed("Timed out after \(Int(seconds))s")
            }

            guard let result = try await group.next() else {
                throw CastError.commandFailed("No Cast response")
            }

            group.cancelAll()
            return result
        }
    }
}

private final class ResumeOnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var didResume = false

    func resume(_ action: () -> Void) {
        lock.lock()
        guard !didResume else {
            lock.unlock()
            return
        }

        didResume = true
        lock.unlock()
        action()
    }
}

private struct CastV2Message {
    var sourceID: String
    var destinationID: String
    var namespace: String
    var payloadUTF8: String?

    init(sourceID: String, destinationID: String, namespace: String, payloadUTF8: String?) {
        self.sourceID = sourceID
        self.destinationID = destinationID
        self.namespace = namespace
        self.payloadUTF8 = payloadUTF8
    }

    init?(data: Data) {
        var cursor = data.startIndex
        var sourceID = ""
        var destinationID = ""
        var namespace = ""
        var payloadUTF8: String?

        while cursor < data.endIndex {
            guard let key = data.readVarint(cursor: &cursor) else { return nil }
            let field = Int(key >> 3)
            let wireType = Int(key & 0x7)

            switch wireType {
            case 0:
                _ = data.readVarint(cursor: &cursor)
            case 2:
                guard let bytes = data.readLengthDelimited(cursor: &cursor) else { return nil }
                let string = String(data: bytes, encoding: .utf8)
                switch field {
                case 2:
                    sourceID = string ?? ""
                case 3:
                    destinationID = string ?? ""
                case 4:
                    namespace = string ?? ""
                case 6:
                    payloadUTF8 = string
                default:
                    break
                }
            default:
                return nil
            }
        }

        self.sourceID = sourceID
        self.destinationID = destinationID
        self.namespace = namespace
        self.payloadUTF8 = payloadUTF8
    }

    func framedData() -> Data {
        var body = Data()
        body.appendVarint(field: 1, value: 0)
        body.appendString(field: 2, value: sourceID)
        body.appendString(field: 3, value: destinationID)
        body.appendString(field: 4, value: namespace)
        body.appendVarint(field: 5, value: 0)
        if let payloadUTF8 {
            body.appendString(field: 6, value: payloadUTF8)
        }

        var frame = Data()
        let length = UInt32(body.count)
        frame.append(UInt8((length >> 24) & 0xff))
        frame.append(UInt8((length >> 16) & 0xff))
        frame.append(UInt8((length >> 8) & 0xff))
        frame.append(UInt8(length & 0xff))
        frame.append(body)
        return frame
    }
}

private extension Data {
    mutating func appendVarint(field: Int, value: UInt64) {
        appendRawVarint(UInt64(field << 3))
        appendRawVarint(value)
    }

    mutating func appendString(field: Int, value: String) {
        appendRawVarint(UInt64((field << 3) | 2))
        let data = Data(value.utf8)
        appendRawVarint(UInt64(data.count))
        append(data)
    }

    mutating func appendRawVarint(_ value: UInt64) {
        var value = value
        while value >= 0x80 {
            append(UInt8(value & 0x7f) | 0x80)
            value >>= 7
        }
        append(UInt8(value))
    }

    func readVarint(cursor: inout Index) -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0

        while cursor < endIndex {
            let byte = self[cursor]
            cursor = index(after: cursor)
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 {
                return result
            }
            shift += 7
            if shift > 63 {
                return nil
            }
        }

        return nil
    }

    func readLengthDelimited(cursor: inout Index) -> Data? {
        guard let length = readVarint(cursor: &cursor) else {
            return nil
        }

        let end = index(cursor, offsetBy: Int(length), limitedBy: endIndex)
        guard let end else { return nil }
        let slice = self[cursor..<end]
        cursor = end
        return Data(slice)
    }
}
