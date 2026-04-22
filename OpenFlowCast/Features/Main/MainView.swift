import SwiftUI

struct MainView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(spacing: 12) {
            dropZone
            controlsRow
            mediaPanel
            devicePanel
            playbackPanel
            logsPanel
        }
        .padding()
        .frame(minWidth: 900, minHeight: 700)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
            .frame(height: 120)
            .overlay(
                VStack {
                    Text(viewModel.selectedFileURL?.lastPathComponent ?? "Drag & Drop une vidéo ici")
                    Text("ou utilisez Open File")
                        .foregroundStyle(.secondary)
                }
            )
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                guard let provider = providers.first else { return false }
                provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { data, _ in
                    guard let data = data as? Data,
                          let str = String(data: data, encoding: .utf8),
                          let url = URL(string: str) else { return }
                    Task { await viewModel.selectMedia(url: url) }
                }
                return true
            }
    }

    private var controlsRow: some View {
        HStack {
            Button("Open File") { viewModel.openFilePanel() }
            Button("Open Subtitle (.srt)") { viewModel.openSubtitlePanel() }
            Spacer()
            Text("Session: \(viewModel.sessionState.rawValue)")
                .font(.headline)
            if viewModel.isBusy { ProgressView() }
        }
    }

    private var mediaPanel: some View {
        GroupBox("Media Info") {
            let m = viewModel.mediaInfo
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                row("Container", m?.container ?? "n/a")
                row("Video Codec", m?.videoCodec ?? "n/a")
                row("Audio Codec", m?.audioCodec ?? "n/a")
                row("Duration", AppFormatters.duration(m?.durationSeconds))
                row("Bitrate", AppFormatters.bitrate(m?.bitrate))
                row("Resolution", "\(m?.width ?? 0)x\(m?.height ?? 0)")
                row("Subtitles", (m?.hasSubtitles ?? false) ? "embedded" : "none")
                row("External Subtitle", viewModel.selectedSubtitleURL?.lastPathComponent ?? "none")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var devicePanel: some View {
        GroupBox("Detected Devices") {
            HStack {
                Picker("Target", selection: $viewModel.selectedDeviceID) {
                    Text("Select a device").tag(CastDevice.ID?.none)
                    ForEach(viewModel.devices) { device in
                        Text("\(device.name) (\(device.host))").tag(Optional(device.id))
                    }
                }
                .frame(maxWidth: 460)
                Button("Cast") {
                    Task { await viewModel.cast() }
                }
                .disabled(viewModel.selectedDeviceID == nil || viewModel.selectedFileURL == nil)
            }
        }
    }

    private var playbackPanel: some View {
        GroupBox("Playback Controls") {
            HStack {
                Button("Play") { Task { await viewModel.play() } }
                Button("Pause") { Task { await viewModel.pause() } }
                Button("Stop") { Task { await viewModel.stop() } }
                Slider(value: $viewModel.volume, in: 0...1)
                    .frame(maxWidth: 220)
                Button("Set Volume") { Task { await viewModel.applyVolume() } }
            }
        }
    }

    private var logsPanel: some View {
        GroupBox("Logs") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(viewModel.logger.entries) { entry in
                        Text("[\(entry.level.rawValue)] \(entry.date.formatted(date: .omitted, time: .standard)) - \(entry.message)")
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 170)
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).bold()
            Text(value)
        }
    }
}

#Preview {
    MainView(viewModel: .preview)
}
