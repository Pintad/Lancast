import SwiftUI

@main
struct OpenFlowCastApp: App {
    @StateObject private var viewModel = AppContainer.makeMainViewModel()

    var body: some Scene {
        WindowGroup {
            MainView(viewModel: viewModel)
                .frame(minWidth: 1280, minHeight: 820)
        }
        .windowStyle(.titleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add videos") {
                    viewModel.openFile()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }
        }
    }
}
