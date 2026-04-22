import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct MainView: View {
    @ObservedObject var state: AppState
    @StateObject var viewModel: MainViewModel
    @State private var seekValue: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("OpenFlowCast MVP")
                .font(.title2.bold())

            dropZone

            HStack {
                Button("Analyze") {
                    Task { await viewModel.analyze() }
                }
                .disabled(state.currentFile == nil)

                Button("Cast") {
                    Task { await viewModel.cast() }
                }
                .disabled(state.currentFile == nil || viewModel.selectedDevice == nil)

                Button("Play local") { viewModel.playLocal() }
                    .disabled(state.currentFile == nil)

                Button("Pause local") { viewModel.pauseLocal() }
            }

            devicePicker
            mediaInfoSection
            pipelineSection
            castControls
            localPlayerSection
            logsSection
        }
        .padding(16)
        .frame(minWidth: 900, minHeight: 680)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
            .overlay {
                VStack {
                    Text("Drag & Drop une vidéo")
                    Text(state.currentFile?.path ?? "Aucun fichier")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 100)
            .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                guard let item = providers.first else { return false }
                item.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                    guard let data = data as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else {
                        return
                    }
                    DispatchQueue.main.async {
                        viewModel.selectFile(url)
                    }
                }
                return true
            }
    }

    private var devicePicker: some View {
        HStack {
            Text("Mock devices")
            Picker("Devices", selection: $viewModel.selectedDevice) {
                Text("Sélectionner").tag(CastDevice?.none)
                ForEach(viewModel.devices, id: \.self) { device in
                    Text(device.name).tag(Optional(device))
                }
            }
            .frame(maxWidth: 280)
        }
    }

    private var mediaInfoSection: some View {
        GroupBox("Media Inspector") {
            if let media = state.mediaInfo {
                VStack(alignment: .leading) {
                    Text("Container: \(media.container ?? "-")")
                    Text("Durée: \(media.duration.map { String(format: "%.2f", $0) } ?? "-") s")
                    Text("Bitrate: \(media.overallBitrate.map(String.init) ?? "-")")
                    Text("Video: \(media.primaryVideoTrack?.codec ?? "-") \(media.primaryVideoTrack?.width ?? 0)x\(media.primaryVideoTrack?.height ?? 0)")
                    Text("Audio: \(media.primaryAudioTrack?.codec ?? "-")")
                    Text("Subs: \(media.subtitleTracks.count)")
                }
            } else {
                Text("Aucune analyse.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var pipelineSection: some View {
        GroupBox("Pipeline") {
            VStack(alignment: .leading) {
                Text("Mode: \(state.playbackMode?.rawValue ?? "-")")
                Text("Cast state: \(state.castState.rawValue)")
                Text("Status: \(state.pipelineStatus)")
                if let url = state.streamingServer.streamURL?.absoluteString {
                    Text("Stream URL: \(url)")
                        .font(.caption)
                }
            }
        }
    }

    private var castControls: some View {
        GroupBox("Mock Cast Controls") {
            HStack {
                Button("Play") { Task { await viewModel.mockPlay() } }
                Button("Pause") { Task { await viewModel.mockPause() } }
                Slider(value: $seekValue, in: 0...3600)
                Button("Seek") { Task { await viewModel.mockSeek(seconds: seekValue) } }
            }
        }
    }

    private var localPlayerSection: some View {
        GroupBox("Local Player Fallback") {
            VideoPlayer(player: state.localPlayer)
                .frame(height: 230)
        }
    }

    private var logsSection: some View {
        GroupBox("Logs") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(state.logs) { log in
                        Text("[\(log.level.rawValue.uppercased())] \(log.message)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(color(for: log.level))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 180)
        }
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info: return .primary
        case .warning: return .orange
        case .error: return .red
        }
    }
}
