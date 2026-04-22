import SwiftUI

@main
struct OpenFlowCastApp: App {
    @State private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            MainView(viewModel: MainViewModel(container: container))
        }
        .windowStyle(.titleBar)
    }
}
