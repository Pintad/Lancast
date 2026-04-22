#if canImport(SwiftUI)
import SwiftUI
import OpenFlowCastCore

struct SessionStatusView: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct LogConsoleView: View {
    let logs: [LogEntry]

    var body: some View {
        List(logs, id: \.timestamp) { entry in
            VStack(alignment: .leading, spacing: 2) {
                Text("[\(entry.level.rawValue.uppercased())] \(entry.category)").font(.caption).foregroundStyle(.secondary)
                Text(entry.message).font(.body)
            }
        }
    }
}
#endif
