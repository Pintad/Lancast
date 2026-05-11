import Combine
import Foundation

protocol SleepPreventing: AnyObject {
    var isPreventingSleep: Bool { get }
    var isPreventingSleepPublisher: AnyPublisher<Bool, Never> { get }

    func start()
    func stop()
}

final class SleepPreventer: SleepPreventing {
    private let logger: LoggingServiceProtocol?
    private let subject = CurrentValueSubject<Bool, Never>(false)
    private var activityToken: NSObjectProtocol?

    init(logger: LoggingServiceProtocol? = nil) {
        self.logger = logger
    }

    deinit {
        stop()
    }

    var isPreventingSleep: Bool {
        subject.value
    }

    var isPreventingSleepPublisher: AnyPublisher<Bool, Never> {
        subject.eraseToAnyPublisher()
    }

    func start() {
        guard activityToken == nil else { return }

        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated],
            reason: "OpenFlowCast active casting session"
        )
        subject.send(true)
        logger?.log(.info, category: "Power", "Preventing sleep while casting")
    }

    func stop() {
        guard let activityToken else { return }

        ProcessInfo.processInfo.endActivity(activityToken)
        self.activityToken = nil
        subject.send(false)
        logger?.log(.info, category: "Power", "Sleep prevention released")
    }
}
