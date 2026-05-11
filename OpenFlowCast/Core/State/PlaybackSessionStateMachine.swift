import Foundation

struct PlaybackSessionStateMachine {
    private(set) var state: AppSessionState

    init(state: AppSessionState = .idle) {
        self.state = state
    }

    mutating func transition(to nextState: AppSessionState) throws {
        guard Self.canTransition(from: state, to: nextState) else {
            throw SessionError.invalidTransition(from: state, to: nextState)
        }

        state = nextState
    }

    static func canTransition(from current: AppSessionState, to next: AppSessionState) -> Bool {
        if case .failed = next {
            return true
        }

        switch (current, next) {
        case (.idle, .preparing),
             (.idle, .stopped),
             (.preparing, .ready),
             (.preparing, .casting),
             (.preparing, .stopped),
             (.ready, .preparing),
             (.ready, .casting),
             (.ready, .stopped),
             (.casting, .paused),
             (.casting, .stopped),
             (.casting, .preparing),
             (.paused, .casting),
             (.paused, .stopped),
             (.paused, .preparing),
             (.stopped, .preparing),
             (.stopped, .ready),
             (.stopped, .idle):
            return true
        case (.idle, .idle),
             (.preparing, .preparing),
             (.ready, .ready),
             (.casting, .casting),
             (.paused, .paused),
             (.stopped, .stopped):
            return true
        case (.failed, .idle),
             (.failed, .preparing),
             (.failed, .stopped):
            return true
        default:
            return false
        }
    }
}
