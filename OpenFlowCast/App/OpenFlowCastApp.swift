import SwiftUI

@main
struct OpenFlowCastApp: App {
    @StateObject private var state: AppState

    init() {
        let logger = LoggingService.shared
        let mediaInspector = MediaInspectorService(logger: logger)
        let decision = PlaybackDecisionService(logger: logger)
        let transcoding = TranscodingService(logger: logger)
        let server = LocalStreamingServer(logger: logger)
        let cast = MockCastTransport(logger: logger)

        _state = StateObject(
            wrappedValue: AppState(
                mediaInspector: mediaInspector,
                decisionService: decision,
                transcodingService: transcoding,
                streamingServer: server,
                castTransport: cast,
                logger: logger
            )
        )
    }

    var body: some Scene {
        WindowGroup {
            MainView(state: state, viewModel: MainViewModel(state: state))
        }
    }
}
