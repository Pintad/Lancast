import Foundation

protocol CastTransportFactoryProtocol {
    func makeTransport(for device: PlaybackDevice) -> CastTransportProtocol
    func kind(for device: PlaybackDevice) -> CastTransportKind
}

final class CastTransportFactory: CastTransportFactoryProtocol {
    private let logger: LoggingServiceProtocol

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    func makeTransport(for device: PlaybackDevice) -> CastTransportProtocol {
        switch kind(for: device) {
        case .mock:
            return MockCastTransport(logger: logger)
        case .chromecastV2:
            return ChromecastTransport(logger: logger)
        }
    }

    func kind(for device: PlaybackDevice) -> CastTransportKind {
        device.type == .developmentMock ? .mock : .chromecastV2
    }
}
