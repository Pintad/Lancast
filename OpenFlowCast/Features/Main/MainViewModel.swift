import Combine
import AppKit
import AVKit
import Foundation

@MainActor
final class MainViewModel: ObservableObject {
    @Published var mediaFile: MediaFile?
    @Published var metadata: MediaMetadata?
    @Published var audioTracks: [AudioTrackSelection] = []
    @Published var selectedAudioTrackID: String? {
        didSet {
            guard !isApplyingSession else { return }
            sessionManager.selectAudioTrack(id: selectedAudioTrackID)
        }
    }
    @Published var subtitleTracks: [SubtitleTrackSelection] = []
    @Published var selectedSubtitleTrackID: String = SubtitleTrackSelection.none.id {
        didSet {
            guard !isApplyingSession else { return }
            sessionManager.selectSubtitleTrack(id: selectedSubtitleTrackID)
        }
    }
    @Published var subtitles: [SubtitleTrack] = []
    @Published var selectedSubtitleID: UUID? {
        didSet {
            guard !isApplyingSession else { return }
            sessionManager.selectSubtitle(id: selectedSubtitleID)
        }
    }
    @Published var devices: [PlaybackDevice] = []
    @Published var showMockReceiver = false {
        didSet {
            guard oldValue != showMockReceiver else { return }
            updateSelectedDeviceForVisibilityChange()
        }
    }
    @Published var discoveryStatus: DeviceDiscoveryStatus = .idle
    @Published var selectedDeviceID: String? {
        didSet {
            if let selected = devices.first(where: { $0.id == selectedDeviceID }) {
                lastSelectedDeviceName = selected.name
            }

            if !isApplyingDeviceSelection {
                hasUserSelectedDevice = true
            }
        }
    }
    @Published var decision: PlaybackDecision?
    @Published var compatibilityReport: PlaybackCompatibilityReport?
    @Published var preparedStream: PreparedStream?
    @Published var transcodingJob: TranscodingJob?
    @Published var playbackStatus: PlaybackStatus = .idle
    @Published var castSessionInfo: CastSessionInfo = .disconnected
    @Published var localPlayer: AVPlayer?
    @Published var localPreviewSourceDescription: String?
    @Published var localPreviewErrorMessage: String?
    @Published var localPreviewStatusMessage: String?
    @Published var isLocalPreviewEnabled = true {
        didSet { updateLocalPreviewForCurrentState() }
    }
    @Published var pauseLocalPreviewWhileCasting = true {
        didSet { updateLocalPreviewForCurrentState() }
    }
    @Published var logs: [LogEntry] = []
    @Published var diagnosticsExpanded = false
    @Published var selectedLogLevelFilter: LogLevel = .info
    @Published var queueItems: [QueueItem] = []
    @Published var autoplayNext = true
    @Published var sessionState: AppSessionState = .idle
    @Published var dependencyStatus: ExternalDependencyStatus = .current()
    @Published var lastErrorMessage: String?
    @Published var seekPosition: Double = 0
    @Published var volume: Double = 0.8
    @Published var isPreventingSleepWhileCasting = false

    private let sessionManager: PlaybackSessionManaging
    private let deviceDiscoveryService: DeviceDiscoveryServiceProtocol
    private let playbackControlService: PlaybackControlServiceProtocol
    private let sleepPreventer: SleepPreventing
    private let logger: LoggingServiceProtocol
    private var cancellables = Set<AnyCancellable>()
    private var isApplyingSession = false
    private var isApplyingDeviceSelection = false
    private var hasUserSelectedDevice = false
    private var localPreviewURL: URL?
    private var localPlayerItemStatusCancellable: AnyCancellable?
    private var lastSelectedDeviceName: String?
    private var readyDeviceIDs = Set<String>()
    private var currentQueueItemID: QueueItem.ID?
    private var isUserInitiatedStop = false

    init(
        sessionManager: PlaybackSessionManaging,
        deviceDiscoveryService: DeviceDiscoveryServiceProtocol,
        playbackControlService: PlaybackControlServiceProtocol,
        sleepPreventer: SleepPreventing,
        logger: LoggingServiceProtocol
    ) {
        self.sessionManager = sessionManager
        self.deviceDiscoveryService = deviceDiscoveryService
        self.playbackControlService = playbackControlService
        self.sleepPreventer = sleepPreventer
        self.logger = logger

        bindServices()
    }

    var selectedDevice: PlaybackDevice? {
        devices.first { $0.id == selectedDeviceID }
    }

    var visibleDevices: [PlaybackDevice] {
        devices.filter { showMockReceiver || !$0.isMock }
    }

    var realCastDevices: [PlaybackDevice] {
        devices.filter { $0.type != .developmentMock }
    }

    var mockDevices: [PlaybackDevice] {
        devices.filter(\.isMock)
    }

    var discoveryStatusText: String {
        switch discoveryStatus {
        case .idle:
            return realCastDevices.isEmpty ? "No devices found" : deviceCountText(realCastDevices.count)
        case .discovering:
            return "Scanning..."
        case .noCastDevicesFound:
            return "No devices found"
        case let .devicesFound(count):
            return deviceCountText(count)
        case let .failed(message):
            return message
        }
    }

    var discoveryHelpText: String? {
        if let selectedDeviceWarningText {
            return selectedDeviceWarningText
        }

        switch discoveryStatus {
        case .noCastDevicesFound:
            return "Make sure the Chromecast is powered on, on the same Wi-Fi network, and that OpenFlowCast has Local Network access in System Settings."
        case let .failed(message):
            return "Device discovery failed: \(message). Check Local Network permission and Bonjour visibility on this network."
        default:
            return nil
        }
    }

    var isScanningDevices: Bool {
        discoveryStatus == .discovering
    }

    var selectedDeviceWarningText: String? {
        guard let selectedDeviceID, discoveryStatus != .discovering else {
            return nil
        }

        if let selectedDevice, !selectedDevice.isReachableForValidation {
            if selectedDevice.discoveryState == .detected {
                return "Chromecast detected but not ready. Turn on the device or TV and try again."
            }

            return "\(selectedDevice.name) is currently \(selectedDevice.discoveryState.displayTitle.lowercased())."
        }

        if selectedDevice == nil {
            return "\(lastSelectedDeviceName ?? selectedDeviceID) is no longer available."
        }

        return nil
    }

    var selectedSubtitle: SubtitleTrack? {
        subtitles.first { $0.id == selectedSubtitleID }
    }

    var canCast: Bool {
        guard mediaFile != nil,
              metadata != nil,
              preparedStream != nil,
              selectedDevice != nil,
              sessionState != .preparing,
              sessionState != .casting,
              sessionState != .paused else {
            return false
        }

        if case .unsupported = decision {
            return false
        }

        if case .needsTranscoding = decision, !dependencyStatus.ffmpeg.isAvailable {
            return false
        }

        guard let selectedDevice,
              selectedDevice.isReachableForValidation else {
            return false
        }

        return true
    }

    var canDisconnectCast: Bool {
        castSessionInfo.connectionState != .disconnected || castSessionInfo.transportKind != nil
    }

    var isCastActive: Bool {
        switch castSessionInfo.state {
        case .connecting, .connected, .loading, .buffering, .playing, .paused:
            return true
        case .disconnected, .stopped, .failed, .deviceLost:
            return false
        }
    }

    var isLocalPreviewPausedWhileCasting: Bool {
        isLocalPreviewEnabled && pauseLocalPreviewWhileCasting && isCastActive
    }

    var localPreviewStateLabel: String {
        if !isLocalPreviewEnabled {
            return "Disabled"
        }

        if isLocalPreviewPausedWhileCasting {
            return "Paused while casting"
        }

        return "Enabled"
    }

    var canControlLocalPreview: Bool {
        localPlayer != nil && !isLocalPreviewPausedWhileCasting && isLocalPreviewEnabled
    }

    var filteredLogs: [LogEntry] {
        logs.filter { $0.level.severity >= selectedLogLevelFilter.severity }
    }

    var diagnosticLogFilePath: String {
        logger.logFileURL?.path ?? "Log file unavailable"
    }

    var selectedDeviceSummary: String {
        guard let selectedDevice else {
            return "No device selected"
        }

        return "\(selectedDevice.name) · \(effectiveDeviceState(for: selectedDevice).displayTitle)"
    }

    var currentVideoSummary: String {
        if let currentQueueItem {
            return currentQueueItem.displayName
        }

        if let mediaFile {
            return mediaFile.displayName
        }

        return "Add a video to get started"
    }

    var preparationTitle: String {
        if case .failed = sessionState {
            return "Playback error"
        }

        if sessionState == .preparing {
            return "Preparing video..."
        }

        if preparedStream != nil {
            return "Ready to cast"
        }

        if mediaFile != nil {
            return "Video selected"
        }

        return "No video selected"
    }

    var preparationDetail: String {
        if let message = lastErrorMessage, !message.isEmpty {
            return message
        }

        if let report = compatibilityReport {
            return report.userFacingSummary
        }

        if preparedStream != nil {
            return "Your video is ready to cast."
        }

        return "Add a video, then choose a device."
    }

    var diffusionTitle: String {
        switch castSessionInfo.state {
        case .disconnected:
            return "Not casting"
        case .connecting:
            return "Connecting to Chromecast..."
        case .connected, .loading, .buffering:
            return "Preparing cast..."
        case .playing:
            return "Casting in progress"
        case .paused:
            return "Casting paused"
        case .stopped:
            return "Casting stopped"
        case .failed:
            return "Chromecast unavailable"
        case .deviceLost:
            return "Device unavailable"
        }
    }

    var diffusionDetail: String {
        if let message = castSessionInfo.message, !message.isEmpty {
            return message
        }

        if let device = castSessionInfo.device?.name {
            return "Active device: \(device)"
        }

        if let selectedDevice {
            return "Selected device: \(selectedDevice.name)"
        }

        return "Choose a device to start casting."
    }

    var sleepPreventionStatusText: String? {
        isPreventingSleepWhileCasting ? "Preventing sleep while casting" : nil
    }

    var currentQueueItem: QueueItem? {
        guard let currentQueueItemID else { return nil }
        return queueItems.first { $0.id == currentQueueItemID }
    }

    var canControlPlayback: Bool {
        switch playbackStatus.state {
        case .playing, .paused, .buffering:
            return true
        default:
            return false
        }
    }

    func start() {
        sessionManager.refreshDependencies()
        deviceDiscoveryService.start()
    }

    func stop() {
        deviceDiscoveryService.stop()
        localPlayer?.pause()
        sessionManager.stop()
        Task {
            await playbackControlService.disconnect()
        }
    }

    func openFile() {
        let urls = AppKitFilePicker.selectVideoFiles()
        guard !urls.isEmpty else {
            return
        }

        Task {
            await enqueueMedia(urls)
        }
    }

    func selectMedia(_ url: URL) async {
        currentQueueItemID = queueItems.first(where: { $0.url == url })?.id
        await sessionManager.selectMedia(url)
    }

    func enqueueMedia(_ urls: [URL]) async {
        let newItems = urls
            .filter { url in !queueItems.contains(where: { $0.url == url }) }
            .map { QueueItem(url: $0) }

        guard !newItems.isEmpty else { return }

        queueItems.append(contentsOf: newItems)
        logger.log(.info, category: "Queue", "Added \(newItems.count) item(s) to queue")

        if currentQueueItemID == nil, let first = queueItems.first {
            await loadQueueItem(first.id)
        }
    }

    func cast() {
        guard let selectedDevice else {
            logger.log(.error, category: "Cast", "No Cast device selected")
            lastErrorMessage = "No Cast device selected"
            return
        }

        Task {
            do {
                let isReady = await playbackControlService.validateDevice(selectedDevice)
                guard isReady else {
                    logger.log(.warning, category: "Cast", "Cast refused: device unavailable")
                    lastErrorMessage = "Chromecast detected but not ready. Turn on the device or TV and try again."
                    markDeviceState(selectedDevice.id, state: .unavailable, isAvailable: false, error: lastErrorMessage)
                    return
                }

                markDeviceState(selectedDevice.id, state: .ready, isAvailable: true, error: nil)
                logger.log(.info, category: "Cast", "Selected device \(selectedDevice.name) at \(selectedDevice.endpointDescription)")
                logger.log(.info, category: "Cast", "Starting cast workflow")
                let prepared = try await sessionManager.prepareForCasting(to: selectedDevice)
                try await playbackControlService.connectAndLoad(device: selectedDevice, stream: prepared)
            } catch {
                fail(error)
            }
        }
    }

    func disconnectCast() {
        logger.log(.info, category: "Cast", "Disconnect requested by user")
        isUserInitiatedStop = true
        Task {
            await playbackControlService.disconnect()
            if preparedStream != nil {
                sessionState = .ready
            } else {
                sessionState = .idle
            }
        }
    }

    func play() {
        Task {
            do {
                try await playbackControlService.play()
            } catch {
                fail(error)
            }
        }
    }

    func pause() {
        Task {
            do {
                try await playbackControlService.pause()
            } catch {
                fail(error)
            }
        }
    }

    func stopPlayback() {
        isUserInitiatedStop = true
        Task {
            do {
                try await playbackControlService.stop()
                localPlayer?.pause()
                sessionManager.stop()
            } catch {
                fail(error)
            }
        }
    }

    func playLocal() {
        logger.log(.info, category: "LocalPreview", "playback started")
        localPlayer?.play()
    }

    func pauseLocal() {
        logger.log(.info, category: "LocalPreview", "playback paused")
        localPlayer?.pause()
    }

    func seek() {
        Task {
            do {
                try await playbackControlService.seek(to: seekPosition)
            } catch {
                fail(error)
            }
        }
    }

    func setVolume(_ value: Double) {
        volume = value
        Task {
            do {
                try await playbackControlService.setVolume(value)
            } catch {
                fail(error)
            }
        }
    }

    func clearLogs() {
        logger.clear()
    }

    func copyLogs() {
        let text = logger.formattedEntries(minimumLevel: selectedLogLevelFilter)
        guard !text.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        logger.log(.info, category: "Diagnostics", "Copied logs to clipboard")
    }

    func exportLogs() {
        guard let destination = AppKitFilePicker.selectLogExportDestination() else {
            return
        }

        do {
            try logger.exportEntries(to: destination, minimumLevel: selectedLogLevelFilter)
            logger.log(.info, category: "Diagnostics", "Exported logs to \(destination.path)")
        } catch {
            fail(error)
        }
    }

    func refreshDevices() {
        logger.log(.info, category: "DeviceDiscovery", "Manual device scan requested")
        readyDeviceIDs.removeAll()
        deviceDiscoveryService.refresh()
    }

    func removeQueueItem(_ id: QueueItem.ID) {
        let removedCurrent = id == currentQueueItemID
        queueItems.removeAll { $0.id == id }

        if removedCurrent {
            currentQueueItemID = nil
            if let next = queueItems.first {
                Task { await loadQueueItem(next.id) }
            } else {
                lastErrorMessage = nil
            }
        }
    }

    func clearQueue() {
        queueItems.removeAll()
        currentQueueItemID = nil
        isUserInitiatedStop = true
        Task {
            await playbackControlService.disconnect()
        }
        sessionManager.stop()
        logger.log(.info, category: "Queue", "Queue cleared")
    }

    func playNextInQueue() {
        isUserInitiatedStop = true
        Task {
            await playbackControlService.disconnect()
            await advanceQueue(markCurrentDone: true, autoCast: true)
        }
    }

    func moveQueueItemUp(_ id: QueueItem.ID) {
        guard let index = queueItems.firstIndex(where: { $0.id == id }), index > 0 else { return }
        queueItems.swapAt(index, index - 1)
    }

    func moveQueueItemDown(_ id: QueueItem.ID) {
        guard let index = queueItems.firstIndex(where: { $0.id == id }), index < queueItems.count - 1 else { return }
        queueItems.swapAt(index, index + 1)
    }

    private func bindServices() {
        deviceDiscoveryService.devicesPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] devices in
                guard let self else { return }
                self.readyDeviceIDs = self.readyDeviceIDs.intersection(Set(devices.map(\.id)))
                self.devices = devices.map { device in
                    if self.readyDeviceIDs.contains(device.id), !device.isMock, device.isReachableForValidation {
                        return PlaybackDevice(
                            id: device.id,
                            name: device.name,
                            bonjourName: device.bonjourName,
                            host: device.host,
                            port: device.port,
                            modelName: device.modelName,
                            type: device.type,
                            isAvailable: true,
                            discoveryState: .ready,
                            lastSeen: device.lastSeen,
                            lastError: nil
                        )
                    }

                    return device
                }

                if let selected = self.devices.first(where: { $0.id == self.selectedDeviceID }) {
                    self.lastSelectedDeviceName = selected.name
                }

                let preferredRealDeviceID = self.devices.first(where: { !$0.isMock && $0.isReachableForValidation })?.id

                if !self.hasUserSelectedDevice {
                    if self.selectedDeviceID == nil {
                        self.applyDeviceSelection(preferredRealDeviceID ?? (self.showMockReceiver ? self.devices.first?.id : nil))
                    } else if let selected = self.devices.first(where: { $0.id == self.selectedDeviceID }),
                              selected.isMock,
                              let preferredRealDeviceID,
                              preferredRealDeviceID != selected.id {
                        self.logger.log(.info, category: "Cast", "Auto-selecting real Cast device \(preferredRealDeviceID)")
                        self.applyDeviceSelection(preferredRealDeviceID)
                    }
                } else if self.selectedDeviceID == nil {
                    self.applyDeviceSelection(preferredRealDeviceID ?? (self.showMockReceiver ? self.devices.first?.id : nil))
                } else if self.devices.first(where: { $0.id == self.selectedDeviceID }) == nil {
                    self.applyDeviceSelection(preferredRealDeviceID ?? (self.showMockReceiver ? self.devices.first?.id : nil))
                    if let selected = self.devices.first(where: { $0.id == self.selectedDeviceID }) {
                        self.lastSelectedDeviceName = selected.name
                    }
                }
            }
            .store(in: &cancellables)

        deviceDiscoveryService.statusPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.discoveryStatus = status
            }
            .store(in: &cancellables)

        sessionManager.sessionPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] session in
                self?.apply(session)
            }
            .store(in: &cancellables)

        playbackControlService.statusPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.playbackStatus = status
                self.seekPosition = status.position
                self.volume = status.volume
                self.sessionManager.applyPlaybackStatus(status)

                switch status.state {
                case .playing:
                    self.sessionState = .casting
                    self.markCurrentQueueItemStatus(.playing)
                case .paused:
                    self.sessionState = .paused
                case .stopped:
                    self.sessionState = .stopped
                    let shouldAdvance = self.autoplayNext && !self.isUserInitiatedStop
                    self.markCurrentQueueItemStatus(.done)
                    self.isUserInitiatedStop = false
                    if shouldAdvance {
                        Task { await self.advanceQueue(markCurrentDone: false, autoCast: true) }
                    }
                case .failed:
                    self.sessionState = .failed(status.message ?? "Playback failed")
                    self.markCurrentQueueItemStatus(.failed, errorMessage: status.message)
                    self.isUserInitiatedStop = false
                default:
                    self.isUserInitiatedStop = false
                    break
                }
            }
            .store(in: &cancellables)

        playbackControlService.castSessionInfoPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] info in
                self?.castSessionInfo = info
                if let device = info.device, info.connectionState == .connected {
                    self?.readyDeviceIDs.insert(device.id)
                    self?.markDeviceState(device.id, state: .ready, isAvailable: true, error: nil)
                }
                self?.updateLocalPreviewForCurrentState()
            }
            .store(in: &cancellables)

        logger.entriesPublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$logs)

        sleepPreventer.isPreventingSleepPublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$isPreventingSleepWhileCasting)
    }

    private func fail(_ error: Error) {
        let message = error.userFacingMessage
        logger.log(.error, category: error.appLogCategory, "\(message) (\(error.technicalLogMessage))")
        sessionState = .failed(message)
        lastErrorMessage = message
        markCurrentQueueItemStatus(.failed, errorMessage: message)
    }

    private func apply(_ session: PlaybackSession) {
        isApplyingSession = true
        mediaFile = session.mediaFile
        metadata = session.metadata
        audioTracks = session.audioTracks
        selectedAudioTrackID = session.selectedAudioTrackID
        subtitleTracks = session.subtitleTracks
        selectedSubtitleTrackID = session.selectedSubtitleTrackID
        subtitles = session.subtitles
        selectedSubtitleID = session.selectedSubtitleID
        compatibilityReport = session.compatibilityReport
        decision = session.decision
        preparedStream = session.preparedStream
        transcodingJob = session.transcodingJob
        sessionState = session.state
        dependencyStatus = session.dependencies
        lastErrorMessage = session.lastErrorMessage

        if let currentQueueItemID,
           let index = queueItems.firstIndex(where: { $0.id == currentQueueItemID }) {
            queueItems[index].duration = session.metadata?.duration
            queueItems[index].status = session.state == .preparing ? .preparing : queueItems[index].status
        }

        updateLocalPreviewForCurrentState()

        if let duration = session.metadata?.duration {
            playbackStatus.duration = duration
        }

        isApplyingSession = false
    }

    private func prepareLocalPreviewIfNeeded(source: LocalPreviewSource) {
        let url = source.url
        guard localPreviewURL != url else {
            localPreviewSourceDescription = source.title
            localPreviewStatusMessage = source.title
            return
        }

        logger.log(.info, category: "LocalPreview", "preparing player with URL \(url.absoluteString)")
        localPreviewErrorMessage = nil
        localPreviewSourceDescription = source.title
        localPreviewStatusMessage = source.title
        localPreviewURL = url

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)

        if let localPlayer {
            localPlayer.pause()
            localPlayer.replaceCurrentItem(with: item)
        } else {
            localPlayer = AVPlayer(playerItem: item)
        }

        observeLocalPlayerItem(item)
    }

    private func observeLocalPlayerItem(_ item: AVPlayerItem) {
        localPlayerItemStatusCancellable = item.publisher(for: \.status, options: [.initial, .new])
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                guard let self else { return }

                switch status {
                case .readyToPlay:
                    self.localPreviewErrorMessage = nil
                    self.localPreviewStatusMessage = self.localPreviewSourceDescription ?? "Local preview is active"
                    self.logger.log(.info, category: "LocalPreview", "player item ready")
                    self.localPlayer?.play()
                    self.logger.log(.info, category: "LocalPreview", "playback started")
                case .failed:
                    let message = item?.error?.localizedDescription ?? "Unknown AVPlayerItem failure"
                    self.localPreviewErrorMessage = message
                    self.localPreviewStatusMessage = "Playback failed"
                    self.logger.log(.error, category: "LocalPreview", "playback failed \(message)")
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
    }

    private func clearLocalPreview() {
        localPlayerItemStatusCancellable = nil
        localPlayer?.pause()
        localPlayer = nil
        localPreviewURL = nil
        localPreviewSourceDescription = nil
        localPreviewErrorMessage = nil
    }

    private func updateLocalPreviewForCurrentState() {
        if !isLocalPreviewEnabled {
            suspendLocalPreview(statusMessage: "Disabled")
            return
        }

        if isLocalPreviewPausedWhileCasting {
            suspendLocalPreview(statusMessage: "Paused while casting")
            return
        }

        guard let source = currentLocalPreviewSource() else {
            suspendLocalPreview(statusMessage: "Waiting for a prepared stream")
            return
        }

        prepareLocalPreviewIfNeeded(source: source)
    }

    private func currentLocalPreviewSource() -> LocalPreviewSource? {
        if let preparedStream {
            switch preparedStream.mode {
            case .directPlay:
                return .directStream(preparedStream.mediaURL)
            case .transcoded:
                return .hlsStream(preparedStream.mediaURL)
            }
        }

        return mediaFile.map { .localFile($0.url) }
    }

    private func suspendLocalPreview(statusMessage: String) {
        let hadPreview = localPlayer != nil || localPreviewURL != nil
        clearLocalPreview()
        localPreviewStatusMessage = statusMessage

        if hadPreview {
            logger.log(.info, category: "LocalPreview", statusMessage)
        }
    }

    private func updateSelectedDeviceForVisibilityChange() {
        guard !showMockReceiver, let selectedDevice, selectedDevice.isMock else { return }
        applyDeviceSelection(devices.first(where: { !$0.isMock && $0.isReachableForValidation })?.id)
    }

    private func effectiveDeviceState(for device: PlaybackDevice) -> PlaybackDeviceDiscoveryState {
        if readyDeviceIDs.contains(device.id), !device.isMock, device.isReachableForValidation {
            return .ready
        }

        return device.discoveryState
    }

    private func markDeviceState(_ deviceID: String, state: PlaybackDeviceDiscoveryState, isAvailable: Bool, error: String?) {
        guard let index = devices.firstIndex(where: { $0.id == deviceID }) else { return }
        let device = devices[index]
        devices[index] = PlaybackDevice(
            id: device.id,
            name: device.name,
            bonjourName: device.bonjourName,
            host: device.host,
            port: device.port,
            modelName: device.modelName,
            type: device.type,
            isAvailable: isAvailable,
            discoveryState: state,
            lastSeen: device.lastSeen ?? Date(),
            lastError: error
        )
    }

    private func markCurrentQueueItemStatus(_ status: QueueItemStatus, errorMessage: String? = nil) {
        guard let currentQueueItemID,
              let index = queueItems.firstIndex(where: { $0.id == currentQueueItemID }) else { return }

        queueItems[index].status = status
        queueItems[index].errorMessage = errorMessage
    }

    private func loadQueueItem(_ id: QueueItem.ID) async {
        guard let item = queueItems.first(where: { $0.id == id }) else { return }
        currentQueueItemID = id
        if let index = queueItems.firstIndex(where: { $0.id == id }) {
            queueItems[index].status = .preparing
            queueItems[index].errorMessage = nil
        }
        await selectMedia(item.url)
    }

    private func advanceQueue(markCurrentDone: Bool, autoCast: Bool) async {
        guard let currentQueueItemID,
              let currentIndex = queueItems.firstIndex(where: { $0.id == currentQueueItemID }) else {
            return
        }

        if markCurrentDone {
            queueItems[currentIndex].status = .done
        }

        let nextIndex = queueItems.index(after: currentIndex)
        guard queueItems.indices.contains(nextIndex) else { return }

        await loadQueueItem(queueItems[nextIndex].id)

        if autoCast, canCast {
            cast()
        }
    }

    private func deviceCountText(_ count: Int) -> String {
        count == 1 ? "1 device found" : "\(count) devices found"
    }

    private func applyDeviceSelection(_ deviceID: String?) {
        isApplyingDeviceSelection = true
        selectedDeviceID = deviceID
        isApplyingDeviceSelection = false
    }
}
