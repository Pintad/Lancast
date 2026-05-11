import AVKit
import SwiftUI

struct MainView: View {
    @ObservedObject private var viewModel: MainViewModel

    init(viewModel: MainViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        VStack(spacing: 0) {
            ToolbarView(viewModel: viewModel)

            Divider()

            HSplitView {
                sidebarColumn
                    .frame(minWidth: 320, idealWidth: 360, maxWidth: 420)

                mainColumn
                    .frame(minWidth: 720)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
    }

    private var sidebarColumn: some View {
        ScrollView {
            VStack(spacing: 16) {
                DropZoneView(viewModel: viewModel)
                QueuePanel(
                    items: viewModel.queueItems,
                    currentItemID: viewModel.currentQueueItem?.id,
                    autoplayNext: $viewModel.autoplayNext,
                    onRemove: viewModel.removeQueueItem,
                    onClear: viewModel.clearQueue,
                    onNext: viewModel.playNextInQueue,
                    onMoveUp: viewModel.moveQueueItemUp,
                    onMoveDown: viewModel.moveQueueItemDown
                )
                LibraryPanel(
                    mediaFile: viewModel.mediaFile,
                    metadata: viewModel.metadata
                )
                AudioTrackPanel(
                    audioTracks: viewModel.audioTracks,
                    selectedAudioTrackID: $viewModel.selectedAudioTrackID
                )
                SubtitlePanel(
                    subtitleTracks: viewModel.subtitleTracks,
                    selectedSubtitleTrackID: $viewModel.selectedSubtitleTrackID
                )
                Spacer(minLength: 0)
            }
            .padding(16)
        }
    }

    private var mainColumn: some View {
        ScrollView {
            VStack(spacing: 16) {
                OverviewPanel(
                    currentVideoSummary: viewModel.currentVideoSummary,
                    selectedDeviceSummary: viewModel.selectedDeviceSummary,
                    preparationTitle: viewModel.preparationTitle,
                    preparationDetail: viewModel.preparationDetail,
                    castingTitle: viewModel.diffusionTitle,
                    castingDetail: viewModel.diffusionDetail,
                    sleepPreventionStatusText: viewModel.sleepPreventionStatusText,
                    canCast: viewModel.canCast,
                    canDisconnect: viewModel.canDisconnectCast,
                    onCast: viewModel.cast,
                    onDisconnect: viewModel.disconnectCast
                )

                DevicePanel(
                    devices: viewModel.visibleDevices,
                    discoveryStatusText: viewModel.discoveryStatusText,
                    discoveryHelpText: viewModel.discoveryHelpText,
                    isScanning: viewModel.isScanningDevices,
                    selectedDeviceID: $viewModel.selectedDeviceID,
                    showMockReceiver: $viewModel.showMockReceiver,
                    onRefresh: viewModel.refreshDevices
                )

                LocalPreviewPanel(
                    player: viewModel.localPlayer,
                    sourceDescription: viewModel.localPreviewSourceDescription,
                    errorMessage: viewModel.localPreviewErrorMessage,
                    statusMessage: viewModel.localPreviewStatusMessage,
                    stateLabel: viewModel.localPreviewStateLabel,
                    isEnabled: $viewModel.isLocalPreviewEnabled,
                    pauseWhileCasting: $viewModel.pauseLocalPreviewWhileCasting,
                    canControl: viewModel.canControlLocalPreview,
                    onPlay: viewModel.playLocal,
                    onPause: viewModel.pauseLocal
                )

                PlaybackControlsView(viewModel: viewModel)

                DiagnosticsPanel(
                    dependencyStatus: viewModel.dependencyStatus,
                    metadata: viewModel.metadata,
                    report: viewModel.compatibilityReport,
                    preparedStream: viewModel.preparedStream,
                    transcodingJob: viewModel.transcodingJob,
                    castSessionInfo: viewModel.castSessionInfo,
                    entries: viewModel.filteredLogs,
                    isExpanded: $viewModel.diagnosticsExpanded,
                    selectedLogLevel: $viewModel.selectedLogLevelFilter,
                    logFilePath: viewModel.diagnosticLogFilePath,
                    onCopy: viewModel.copyLogs,
                    onExport: viewModel.exportLogs,
                    onClear: viewModel.clearLogs
                )

                Spacer(minLength: 0)
            }
            .padding(16)
        }
    }
}

private struct ToolbarView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        HStack(spacing: 12) {
            Button(action: viewModel.openFile) {
                Label("Add videos", systemImage: "plus.square.on.square")
            }
            .buttonStyle(.borderedProminent)

            SessionStateBadge(state: viewModel.sessionState)

            Spacer()

            Text(viewModel.mediaFile?.displayName ?? "OpenFlowCast")
                .lineLimit(1)
                .truncationMode(.middle)
                .font(.headline)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

private struct SessionStateBadge: View {
    let state: AppSessionState

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)

            Text(state.title)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.thinMaterial, in: Capsule())
        .help(state.detail ?? state.title)
    }

    private var color: Color {
        switch state {
        case .idle:
            return .secondary
        case .preparing:
            return .orange
        case .ready:
            return .blue
        case .casting:
            return .green
        case .paused:
            return .yellow
        case .stopped:
            return .secondary
        case .failed:
            return .red
        }
    }
}

private struct DropZoneView: View {
    @ObservedObject var viewModel: MainViewModel
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 42, weight: .regular))
                .foregroundStyle(isTargeted ? .blue : .secondary)

            Text("Add your videos")
                .font(.title3.weight(.semibold))

            Text("Drag and drop multiple files or use the add button.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 170)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isTargeted ? Color.blue.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isTargeted ? Color.blue : Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [8, 5]))
        )
        .dropDestination(for: URL.self) { urls, _ in
            Task {
                await viewModel.enqueueMedia(urls)
            }
            return !urls.isEmpty
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

private struct LibraryPanel: View {
    let mediaFile: MediaFile?
    let metadata: MediaMetadata?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Video", systemImage: "film")
                .font(.headline)

            if let mediaFile {
                Text(mediaFile.displayName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)

                InfoGrid(rows: [
                    ("Duration", metadata?.durationDescription ?? "Unknown"),
                    ("Resolution", metadata?.resolutionDescription ?? "Unknown"),
                    ("Subtitles", metadata?.hasSubtitles == true ? "Detected" : "None")
                ])
            } else {
                EmptyPanelText("No video selected")
            }
        }
        .panelStyle()
    }
}

private struct AudioTrackPanel: View {
    let audioTracks: [AudioTrackSelection]
    @Binding var selectedAudioTrackID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Audio", systemImage: "waveform")
                .font(.headline)

            if audioTracks.isEmpty {
                EmptyPanelText("No audio tracks detected")
            } else {
                Picker("Audio track", selection: $selectedAudioTrackID) {
                    ForEach(audioTracks) { track in
                        Text(track.displayName).tag(Optional(track.id))
                    }
                }
                .labelsHidden()
            }
        }
        .panelStyle()
    }
}

private struct SubtitlePanel: View {
    let subtitleTracks: [SubtitleTrackSelection]
    @Binding var selectedSubtitleTrackID: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Subtitles", systemImage: "captions.bubble")
                .font(.headline)

            Picker("Subtitles", selection: $selectedSubtitleTrackID) {
                ForEach(subtitleTracks.isEmpty ? [.none] : subtitleTracks) { track in
                    Text(track.displayName).tag(track.id)
                }
            }
            .labelsHidden()

            if let selected = subtitleTracks.first(where: { $0.id == selectedSubtitleTrackID }),
               !selected.isPipelineSupported {
                Text("Subtitles were detected but are not yet supported in the casting pipeline.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .panelStyle()
    }
}

private struct QueuePanel: View {
    let items: [QueueItem]
    let currentItemID: QueueItem.ID?
    @Binding var autoplayNext: Bool
    let onRemove: (QueueItem.ID) -> Void
    let onClear: () -> Void
    let onNext: () -> Void
    let onMoveUp: (QueueItem.ID) -> Void
    let onMoveDown: (QueueItem.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Queue", systemImage: "list.bullet")
                    .font(.headline)

                Spacer()

                Button(action: onNext) {
                    Label("Next", systemImage: "forward.end.fill")
                }
                .buttonStyle(.bordered)
                .disabled(items.count < 2)

                Button(action: onClear) {
                    Image(systemName: "trash")
                }
                .help("Clear queue")
                .disabled(items.isEmpty)
            }

            Toggle("Autoplay next", isOn: $autoplayNext)

            if items.isEmpty {
                EmptyPanelText("No videos in the queue")
            } else {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        QueueRow(
                            item: item,
                            isCurrent: item.id == currentItemID,
                            isFirst: items.first?.id == item.id,
                            isLast: items.last?.id == item.id,
                            onRemove: { onRemove(item.id) },
                            onMoveUp: { onMoveUp(item.id) },
                            onMoveDown: { onMoveDown(item.id) }
                        )
                    }
                }
            }
        }
        .panelStyle()
    }
}

private struct QueueRow: View {
    let item: QueueItem
    let isCurrent: Bool
    let isFirst: Bool
    let isLast: Bool
    let onRemove: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isCurrent ? "play.circle.fill" : "film")
                .foregroundStyle(isCurrent ? .green : .secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayName)
                    .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                    .lineLimit(1)

                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text(item.status.displayTitle)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(statusColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(statusColor)

                HStack(spacing: 6) {
                    Button(action: onMoveUp) {
                        Image(systemName: "arrow.up")
                    }
                    .buttonStyle(.plain)
                    .disabled(isFirst)

                    Button(action: onMoveDown) {
                        Image(systemName: "arrow.down")
                    }
                    .buttonStyle(.plain)
                    .disabled(isLast)

                    Button(action: onRemove) {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private var detailText: String {
        [
            item.duration.map(Formatting.duration) ?? "Unknown duration",
            item.errorMessage
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    private var statusColor: Color {
        switch item.status {
        case .pending:
            return .secondary
        case .preparing:
            return .orange
        case .playing:
            return .green
        case .done:
            return .blue
        case .failed:
            return .red
        }
    }
}

private struct OverviewPanel: View {
    let currentVideoSummary: String
    let selectedDeviceSummary: String
    let preparationTitle: String
    let preparationDetail: String
    let castingTitle: String
    let castingDetail: String
    let sleepPreventionStatusText: String?
    let canCast: Bool
    let canDisconnect: Bool
    let onCast: () -> Void
    let onDisconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Casting", systemImage: "airplayvideo")
                .font(.headline)

            HStack(alignment: .top, spacing: 12) {
                SummaryTile(title: "Video", value: currentVideoSummary, systemImage: "film")
                SummaryTile(title: "Device", value: selectedDeviceSummary, systemImage: "tv")
                SummaryTile(title: "Status", value: castingTitle, systemImage: "dot.radiowaves.left.and.right")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(preparationTitle)
                    .font(.title3.weight(.semibold))

                Text(preparationDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                Text(castingDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let sleepPreventionStatusText {
                    Label(sleepPreventionStatusText, systemImage: "moon.zzz.slash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                }
            }

            HStack(spacing: 10) {
                Button(action: onCast) {
                    Label("Cast to selected device", systemImage: "airplayvideo")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canCast)

                Button(action: onDisconnect) {
                    Label("Stop casting", systemImage: "stop.circle")
                }
                .buttonStyle(.bordered)
                .disabled(!canDisconnect)

                Spacer()
            }
        }
        .panelStyle()
    }
}

private struct SummaryTile: View {
    let title: String
    let value: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct DevicePanel: View {
    let devices: [PlaybackDevice]
    let discoveryStatusText: String
    let discoveryHelpText: String?
    let isScanning: Bool
    @Binding var selectedDeviceID: String?
    @Binding var showMockReceiver: Bool
    let onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("Devices", systemImage: "tv")
                    .font(.headline)

                Spacer()

                Button(action: onRefresh) {
                    Label("Refresh devices", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isScanning)
            }

            Text(discoveryStatusText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if let discoveryHelpText {
                Text(discoveryHelpText)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if devices.isEmpty {
                EmptyPanelText(showMockReceiver ? "No devices available" : "No devices found")
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                List(selection: $selectedDeviceID) {
                    if !realDevices.isEmpty {
                        Section("Chromecast") {
                            ForEach(realDevices) { device in
                                DeviceRow(device: device, isSelected: selectedDeviceID == device.id)
                                    .tag(Optional(device.id))
                            }
                        }
                    }

                    if !mockDevices.isEmpty {
                        Section("Development") {
                            ForEach(mockDevices) { device in
                                DeviceRow(device: device, isSelected: selectedDeviceID == device.id)
                                    .tag(Optional(device.id))
                            }
                        }
                    }
                }
                .frame(minHeight: 180)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Spacer()

                Toggle("Developer mode", isOn: $showMockReceiver)
                    .toggleStyle(.switch)
                    .frame(maxWidth: 180)
            }
        }
        .panelStyle()
    }

    private var realDevices: [PlaybackDevice] {
        devices.filter { !$0.isMock }
    }

    private var mockDevices: [PlaybackDevice] {
        devices.filter(\.isMock)
    }
}

private struct DeviceRow: View {
    let device: PlaybackDevice
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.type == .developmentMock ? "hammer" : iconName)
                .font(.title3)
                .foregroundStyle(device.type == .developmentMock ? .orange : stateColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(device.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text(device.discoveryState.displayTitle)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(stateColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(stateColor)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
        }
        .padding(.vertical, 5)
    }

    private var detailText: String {
        [
            device.type.displayTitle,
            device.modelName,
            device.endpointDescription == "No endpoint" ? nil : device.endpointDescription,
            device.lastSeen.map { "Seen \($0.formatted(date: .omitted, time: .standard))" },
            device.lastError
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    private var iconName: String {
        switch device.discoveryState {
        case .detected:
            return "dot.scope"
        case .reachable:
            return "dot.radiowaves.left.and.right"
        case .ready:
            return "checkmark.circle"
        case .unavailable:
            return "clock.badge.exclamationmark"
        case .failed:
            return "exclamationmark.triangle"
        }
    }

    private var stateColor: Color {
        switch device.discoveryState {
        case .detected:
            return .secondary
        case .reachable:
            return .blue
        case .ready:
            return .green
        case .unavailable:
            return .yellow
        case .failed:
            return .red
        }
    }
}

private struct LocalPreviewPanel: View {
    let player: AVPlayer?
    let sourceDescription: String?
    let errorMessage: String?
    let statusMessage: String?
    let stateLabel: String
    @Binding var isEnabled: Bool
    @Binding var pauseWhileCasting: Bool
    let canControl: Bool
    let onPlay: () -> Void
    let onPause: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Label("Local preview", systemImage: "play.rectangle")
                    .font(.headline)

                Spacer()

                Text(stateLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Toggle("Enable local preview", isOn: $isEnabled)

            Toggle("Pause while casting", isOn: $pauseWhileCasting)
                .disabled(!isEnabled)

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let player {
                if let sourceDescription {
                    Text(sourceDescription)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                VideoPlayer(player: player)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    Button(action: onPlay) {
                        Image(systemName: "play.fill")
                            .frame(width: 22, height: 22)
                    }
                    .help("Play locally")
                    .disabled(!canControl)

                    Button(action: onPause) {
                        Image(systemName: "pause.fill")
                            .frame(width: 22, height: 22)
                    }
                    .help("Pause local preview")
                    .disabled(!canControl)

                    Spacer()
                }
            } else {
                EmptyPanelText(errorMessage ?? statusMessage ?? "Waiting for a prepared stream")
            }
        }
        .panelStyle()
    }
}

private struct PlaybackControlsView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Playback", systemImage: "slider.horizontal.3")
                .font(.headline)

            HStack(spacing: 8) {
                Button(action: viewModel.play) {
                    Image(systemName: "play.fill")
                        .frame(width: 22, height: 22)
                }
                .help("Play")

                Button(action: viewModel.pause) {
                    Image(systemName: "pause.fill")
                        .frame(width: 22, height: 22)
                }
                .help("Pause")

                Button(action: viewModel.stopPlayback) {
                    Image(systemName: "stop.fill")
                        .frame(width: 22, height: 22)
                }
                .help("Stop")

                Spacer()

                Text(viewModel.playbackStatus.state.userFacingTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .disabled(!viewModel.canControlPlayback)

            VStack(alignment: .leading, spacing: 6) {
                Slider(
                    value: $viewModel.seekPosition,
                    in: 0...(max(viewModel.playbackStatus.duration ?? 1, 1)),
                    onEditingChanged: { editing in
                        if !editing {
                            viewModel.seek()
                        }
                    }
                )

                HStack {
                    Text(timeText(viewModel.seekPosition))
                    Spacer()
                    Text(timeText(viewModel.playbackStatus.duration ?? 0))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2")
                    .frame(width: 20)

                Slider(
                    value: Binding(
                        get: { viewModel.volume },
                        set: { viewModel.setVolume($0) }
                    ),
                    in: 0...1
                )

                Text(Formatting.percent(viewModel.volume))
                    .font(.caption.monospacedDigit())
                    .frame(width: 42, alignment: .trailing)
            }
        }
        .panelStyle()
    }

    private func timeText(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

private struct DiagnosticsPanel: View {
    let dependencyStatus: ExternalDependencyStatus
    let metadata: MediaMetadata?
    let report: PlaybackCompatibilityReport?
    let preparedStream: PreparedStream?
    let transcodingJob: TranscodingJob?
    let castSessionInfo: CastSessionInfo
    let entries: [LogEntry]
    @Binding var isExpanded: Bool
    @Binding var selectedLogLevel: LogLevel
    let logFilePath: String
    let onCopy: () -> Void
    let onExport: () -> Void
    let onClear: () -> Void

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 16) {
                DiagnosticSection("Dependencies") {
                    InfoGrid(rows: [
                        ("ffprobe", dependencyStatus.ffprobe.displayText),
                        ("ffmpeg", dependencyStatus.ffmpeg.displayText)
                    ])

                    ForEach(dependencyStatus.warnings, id: \.self) { warning in
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                DiagnosticSection("Media") {
                    if let metadata {
                        InfoGrid(rows: [
                            ("Container", metadata.container.userFacingContainerName),
                            ("Video", metadata.videoStream?.codecDescription.userFacingCodecName ?? "Unknown"),
                            ("Audio", metadata.audioStreams.map { $0.codecDescription.userFacingCodecName }.joined(separator: ", ").nilIfEmpty ?? "None"),
                            ("Duration", metadata.durationDescription),
                            ("Resolution", metadata.resolutionDescription),
                            ("Bitrate", metadata.bitrateDescription),
                            ("Embedded subtitles", metadata.hasSubtitles ? "Yes" : "No"),
                            ("Tracks", "\(metadata.streams.count)")
                        ])

                        if let report {
                            CompatibilityReportView(report: report)
                                .padding(.top, 8)
                        }
                    } else {
                        EmptyPanelText("No video selected")
                    }
                }

                DiagnosticSection("Playback stream") {
                    if let preparedStream {
                        InfoGrid(rows: [
                            ("Mode", preparedStream.mode.userFacingTitle),
                            ("URL", preparedStream.mediaURL.absoluteString),
                            ("Subtitle", preparedStream.subtitleURL?.lastPathComponent ?? "None")
                        ])
                    } else {
                        EmptyPanelText("No prepared stream")
                    }
                }

                DiagnosticSection("Preparing video") {
                    if let job = transcodingJob {
                        InfoGrid(rows: [
                            ("State", job.state.userFacingTitle),
                            ("Playlist", job.isPlaylistReady ? "Ready" : "Waiting"),
                            ("Speed", job.progress.speed ?? "Unknown"),
                            ("Message", job.progress.message ?? "None")
                        ])

                        if let fraction = job.progress.fractionComplete {
                            ProgressView(value: fraction)
                            Text(Formatting.percent(fraction))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else if job.state == .starting || job.state == .transcoding {
                            ProgressView()
                                .controlSize(.small)
                        }
                    } else {
                        EmptyPanelText("No active preparation")
                    }
                }

                DiagnosticSection("Advanced casting") {
                    InfoGrid(rows: [
                        ("State", castSessionInfo.state.userFacingTitle),
                        ("Transport", castSessionInfo.transportKind?.rawValue ?? "None"),
                        ("Connection", castSessionInfo.connectionState.userFacingTitle),
                        ("Device", castSessionInfo.device?.name ?? "None"),
                        ("Capabilities", capabilitiesText),
                        ("Mode", castSessionInfo.streamMode?.userFacingTitle ?? "None"),
                        ("Command", castSessionInfo.lastCommand ?? "None"),
                        ("Message", castSessionInfo.message ?? "None")
                    ])
                }

                DiagnosticSection("Logs") {
                    HStack(spacing: 12) {
                        Picker("Log level", selection: $selectedLogLevel) {
                            ForEach(LogLevel.allCases, id: \.self) { level in
                                Text(level.filterLabel).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)

                        Spacer()

                        Button(action: onCopy) {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.bordered)

                        Button(action: onExport) {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.bordered)

                        Button(action: onClear) {
                            Image(systemName: "trash")
                        }
                        .help("Clear logs")
                    }

                    Text(logFilePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(entries) { entry in
                                    LogRow(entry: entry)
                                        .id(entry.id)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                        }
                        .frame(minHeight: 220, maxHeight: 320)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                        .onChange(of: entries.last?.id) { _, id in
                            guard let id else { return }
                            proxy.scrollTo(id, anchor: .bottom)
                        }
                    }
                }
            }
        } label: {
            HStack {
                Label("Diagnostics", systemImage: "stethoscope")
                    .font(.headline)

                Spacer()

                Text("\(entries.count) visible lines")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .panelStyle()
    }

    private var capabilitiesText: String {
        guard let capabilities = castSessionInfo.capabilities else {
            return "Unknown"
        }

        var values: [String] = []
        if capabilities.supportsH264 { values.append("H.264") }
        if capabilities.supportsAAC { values.append("AAC") }
        if capabilities.supportsHLS { values.append("HLS") }
        if capabilities.supportsSubtitles { values.append("Subtitles") }
        if let maxResolution = capabilities.maxResolution { values.append(maxResolution) }
        return values.joined(separator: ", ")
    }
}

private struct DiagnosticSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))

            content
        }
    }
}

private struct CompatibilityReportView: View {
    let report: PlaybackCompatibilityReport

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: reportIcon)
                Text(report.mode.userFacingTitle)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(reportColor)

            ForEach(report.reasons) { reason in
                Text(reason.message)
                    .font(.caption)
                    .foregroundStyle(reason.severity == .blocking ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(report.details.filter { detail in
                !report.reasons.contains { $0.id == detail.id }
            }) { detail in
                Text("\(detail.component): \(detail.message)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private var reportIcon: String {
        switch report.mode {
        case .directPlay:
            return "checkmark.circle"
        case .remux, .transcodeVideo, .transcodeAudio, .transcodeAudioVideo:
            return "arrow.triangle.2.circlepath"
        case .unsupported:
            return "xmark.octagon"
        }
    }

    private var reportColor: Color {
        switch report.mode {
        case .directPlay:
            return .green
        case .remux, .transcodeVideo, .transcodeAudio, .transcodeAudioVideo:
            return .orange
        case .unsupported:
            return .red
        }
    }
}

private struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        Text("\(entry.formattedTimestamp) [\(entry.level.rawValue)] \(entry.category): \(entry.message)")
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(color)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var color: Color {
        switch entry.level {
        case .debug:
            return .secondary
        case .info:
            return .primary
        case .warning:
            return .orange
        case .error:
            return .red
        }
    }
}

private struct InfoGrid: View {
    let rows: [(String, String)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            ForEach(rows, id: \.0) { title, value in
                GridRow {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 132, alignment: .leading)

                    Text(value)
                        .font(.caption)
                        .lineLimit(3)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

private struct EmptyPanelText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    func panelStyle() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }

    var userFacingContainerName: String {
        switch lowercased() {
        case "matroska,webm", "matroska":
            return "MKV"
        case "mov,mp4,m4a,3gp,3g2,mj2", "mp4":
            return "MP4"
        case "quicktime / mov", "mov":
            return "MOV"
        default:
            return uppercased()
        }
    }

    var userFacingCodecName: String {
        switch lowercased() {
        case "hevc", "h265":
            return "HEVC / H.265"
        case "h264", "avc1":
            return "H.264"
        case "aac", "mp4a":
            return "AAC"
        case "ac3":
            return "AC-3"
        case "eac3":
            return "E-AC-3"
        default:
            return uppercased()
        }
    }
}

private extension PreparedStreamMode {
    var userFacingTitle: String {
        switch self {
        case .directPlay:
            return "Direct stream"
        case .transcoded:
            return "Prepared video"
        }
    }
}

private extension PlaybackMode {
    var userFacingTitle: String {
        switch self {
        case .directPlay:
            return "Direct play"
        case .remux:
            return "Preparing container"
        case .transcodeVideo:
            return "Preparing video"
        case .transcodeAudio:
            return "Preparing audio"
        case .transcodeAudioVideo:
            return "Preparing video and audio"
        case .unsupported:
            return "Unsupported"
        }
    }
}

private extension PlaybackTransportState {
    var userFacingTitle: String {
        switch self {
        case .idle:
            return "Idle"
        case .connecting:
            return "Connecting"
        case .buffering:
            return "Buffering"
        case .playing:
            return "Playing"
        case .paused:
            return "Paused"
        case .stopped:
            return "Stopped"
        case .failed:
            return "Failed"
        }
    }
}

private extension CastSessionState {
    var userFacingTitle: String {
        switch self {
        case .disconnected:
            return "Disconnected"
        case .connecting:
            return "Connecting"
        case .connected:
            return "Connected"
        case .loading:
            return "Loading"
        case .buffering:
            return "Buffering"
        case .playing:
            return "Playing"
        case .paused:
            return "Paused"
        case .stopped:
            return "Stopped"
        case .failed:
            return "Failed"
        case .deviceLost:
            return "Device lost"
        }
    }
}

private extension CastConnectionState {
    var userFacingTitle: String {
        switch self {
        case .disconnected:
            return "Disconnected"
        case .connecting:
            return "Connecting"
        case .connected:
            return "Connected"
        case .failed:
            return "Failed"
        }
    }
}

private extension TranscodingState {
    var userFacingTitle: String {
        switch self {
        case .idle:
            return "Idle"
        case .starting:
            return "Starting"
        case .transcoding:
            return "Preparing"
        case .finished:
            return "Finished"
        case .failed:
            return "Failed"
        case .cancelled:
            return "Cancelled"
        }
    }
}

struct MainView_Previews: PreviewProvider {
    static var previews: some View {
        MainView(viewModel: PreviewData.makeMainViewModel())
            .frame(width: 1280, height: 820)
    }
}
