import Combine
import Foundation

@MainActor
protocol PlaybackSessionManaging: AnyObject {
    var sessionPublisher: AnyPublisher<PlaybackSession, Never> { get }
    var currentSession: PlaybackSession { get }

    func refreshDependencies()
    func selectMedia(_ url: URL) async
    func selectAudioTrack(id: String?)
    func selectSubtitle(id: UUID?)
    func selectSubtitleTrack(id: String)
    func prepareForCasting(to device: PlaybackDevice) async throws -> PreparedStream
    func applyPlaybackStatus(_ status: PlaybackStatus)
    func stop()
}

@MainActor
final class PlaybackSessionManager: PlaybackSessionManaging {
    @Published private var session = PlaybackSession()

    private let mediaInspector: MediaInspectorProtocol
    private let subtitleService: SubtitleServiceProtocol
    private let compatibilityAnalyzer: PlaybackCompatibilityAnalyzing
    private let streamPreparationService: StreamPreparationServiceProtocol
    private let logger: LoggingServiceProtocol
    private var stateMachine = PlaybackSessionStateMachine()
    private var cancellables = Set<AnyCancellable>()
    private var activeMediaSelectionID: UUID?
    private var isPreparingStream = false

    init(
        mediaInspector: MediaInspectorProtocol,
        subtitleService: SubtitleServiceProtocol,
        compatibilityAnalyzer: PlaybackCompatibilityAnalyzing,
        streamPreparationService: StreamPreparationServiceProtocol,
        logger: LoggingServiceProtocol
    ) {
        self.mediaInspector = mediaInspector
        self.subtitleService = subtitleService
        self.compatibilityAnalyzer = compatibilityAnalyzer
        self.streamPreparationService = streamPreparationService
        self.logger = logger

        bindTranscodingProgress()
    }

    var sessionPublisher: AnyPublisher<PlaybackSession, Never> {
        $session.eraseToAnyPublisher()
    }

    var currentSession: PlaybackSession {
        session
    }

    func refreshDependencies() {
        session.dependencies = .current()
        session.updatedAt = Date()

        for warning in session.dependencies.warnings {
            logger.log(.warning, category: "Dependencies", warning)
        }
    }

    func selectMedia(_ url: URL) async {
        guard !isPreparingStream else {
            logger.log(.warning, category: "Session", "Ignoring media selection while stream preparation is running")
            return
        }

        if session.state == .preparing {
            logger.log(.warning, category: "Session", "Ignoring media selection while another media file is being inspected")
            return
        }

        let selectionID = UUID()
        activeMediaSelectionID = selectionID
        logger.log(.info, category: "Session", "Selecting \(url.lastPathComponent)")

        streamPreparationService.stop()
        stateMachine = PlaybackSessionStateMachine(state: .idle)

        session = PlaybackSession(
            mediaFile: MediaFile(url: url),
            state: .preparing,
            dependencies: .current()
        )
        stateMachine = PlaybackSessionStateMachine(state: .preparing)

        do {
            let inspectedMetadata = try await mediaInspector.inspect(url: url)
            let discoveredSubtitles = try await subtitleService.discoverExternalSubtitles(for: url)
            guard activeMediaSelectionID == selectionID else {
                logger.log(.debug, category: "Session", "Discarded stale inspection result for \(url.lastPathComponent)")
                return
            }

            let subtitlePreparation = makeSubtitlePreparation(
                metadata: inspectedMetadata,
                externalSubtitles: discoveredSubtitles
            )
            let audioTracks = inspectedMetadata.audioStreams.map(AudioTrackSelection.init(stream:))
            let subtitleTracks = makeSubtitleTracks(
                metadata: inspectedMetadata,
                externalSubtitles: discoveredSubtitles
            )
            let report = compatibilityAnalyzer.evaluate(
                metadata: inspectedMetadata,
                externalSubtitles: discoveredSubtitles
            )

            session.metadata = inspectedMetadata
            session.audioTracks = audioTracks
            session.selectedAudioTrackID = audioTracks.first?.id
            session.subtitleTracks = subtitleTracks
            session.selectedSubtitleTrackID = SubtitleTrackSelection.none.id
            session.subtitles = discoveredSubtitles
            session.selectedSubtitleID = nil
            session.subtitlePreparation = subtitlePreparation
            session.compatibilityReport = report
            session.preparedStream = nil
            session.transcodingJob = nil
            session.lastErrorMessage = nil
            session.updatedAt = Date()

            logger.log(.info, category: "Session", "Pipeline decision: \(report.mode.rawValue)")
            if let selectedAudioTrack = session.selectedAudioTrack {
                logger.log(.info, category: "Session", "Selected audio track: \(selectedAudioTrack.displayName)")
            } else {
                logger.log(.warning, category: "Session", "Selected audio track: none")
            }

            logger.log(.info, category: "Session", "Selected subtitle track: None")
            for embeddedSubtitle in inspectedMetadata.subtitleStreams {
                logger.log(.info, category: "Session", "Embedded subtitle detected but not yet supported: \(embeddedSubtitle.displayTitle)")
            }

            for reason in report.reasons {
                logger.log(reason.severity == .blocking ? .error : .info, category: "Session", reason.message)
            }

            try await prepareStreamForCurrentSession(selectionID: selectionID, report: report)
        } catch {
            fail(error)
        }
    }

    func selectAudioTrack(id: String?) {
        guard session.selectedAudioTrackID != id else { return }

        session.selectedAudioTrackID = id
        session.preparedStream = nil
        session.transcodingJob = nil
        session.updatedAt = Date()

        if let selectedAudioTrack = session.selectedAudioTrack {
            logger.log(.info, category: "Session", "Selected audio track: \(selectedAudioTrack.displayName)")
        } else {
            logger.log(.warning, category: "Session", "Selected audio track: none")
        }

        Task {
            await restartPipelineAfterTrackChange()
        }
    }

    func selectSubtitle(id: UUID?) {
        if let id,
           let track = session.subtitleTracks.first(where: { $0.externalSubtitle?.id == id }) {
            selectSubtitleTrack(id: track.id)
        } else {
            selectSubtitleTrack(id: SubtitleTrackSelection.none.id)
        }
    }

    func selectSubtitleTrack(id: String) {
        guard session.selectedSubtitleTrackID != id else { return }

        session.selectedSubtitleTrackID = id
        session.selectedSubtitleID = session.selectedSubtitleTrack?.externalSubtitle?.id
        session.preparedStream = nil
        session.transcodingJob = nil
        session.updatedAt = Date()

        if let selectedSubtitleTrack = session.selectedSubtitleTrack {
            logger.log(.info, category: "Session", "Selected subtitle track: \(selectedSubtitleTrack.displayName)")
            switch selectedSubtitleTrack.kind {
            case .externalSRT:
                logger.log(.info, category: "Subtitle", "Using external SRT subtitle")
            case .embedded:
                logger.log(.warning, category: "Subtitle", "Embedded subtitle detected but not yet supported")
            case .none:
                break
            }
        }

        guard let metadata = session.metadata else {
            return
        }

        session.compatibilityReport = compatibilityAnalyzer.evaluate(
            metadata: metadata,
            externalSubtitles: session.selectedSubtitle.map { [$0] } ?? []
        )
        session.subtitlePreparation = makeSubtitlePreparation(
            metadata: metadata,
            externalSubtitles: session.selectedSubtitle.map { [$0] } ?? []
        )

        Task {
            await restartPipelineAfterTrackChange()
        }
    }

    func prepareForCasting(to device: PlaybackDevice) async throws -> PreparedStream {
        guard !isPreparingStream else {
            throw SessionError.busy(session.state)
        }

        if let preparedStream = session.preparedStream {
            logger.log(.info, category: "Session", "Using prepared stream for \(device.name): \(preparedStream.mediaURL.absoluteString)")
            return preparedStream
        }

        guard let mediaFile = session.mediaFile,
              let metadata = session.metadata,
              let report = session.compatibilityReport else {
            throw SessionError.notReady("No media session is ready.")
        }

        guard session.state == .ready || session.state == .stopped || session.preparedStream != nil else {
            throw SessionError.notReady("Session state \(session.state.title) cannot prepare Cast.")
        }

        logger.log(.info, category: "Session", "Preparing stream for \(device.name)")
        isPreparingStream = true
        try transition(to: .preparing)
        session.updatedAt = Date()

        do {
            let prepared = try await streamPreparationService.prepare(
                media: mediaFile,
                metadata: metadata,
                audioTrack: session.selectedAudioTrack,
                subtitle: session.selectedSubtitle,
                decision: report.decision
            )

            try validatePreparedURL(prepared.mediaURL)
            session.preparedStream = prepared
            session.transcodingJob = prepared.transcodingJob
            try transition(to: .ready)
            session.lastErrorMessage = nil
            session.updatedAt = Date()
            isPreparingStream = false
            return prepared
        } catch {
            isPreparingStream = false
            fail(error)
            throw error
        }
    }

    func applyPlaybackStatus(_ status: PlaybackStatus) {
        switch status.state {
        case .playing:
            try? transition(to: .casting)
        case .paused:
            try? transition(to: .paused)
        case .stopped:
            try? transition(to: .stopped)
        case .failed:
            try? transition(to: .failed(status.message ?? "Playback failed"))
            session.lastErrorMessage = status.message
        case .connecting, .buffering:
            try? transition(to: .preparing)
        case .idle:
            if session.mediaFile == nil {
                try? transition(to: .idle)
            }
        }

        session.updatedAt = Date()
    }

    func stop() {
        isPreparingStream = false
        activeMediaSelectionID = nil
        streamPreparationService.stop()
        try? transition(to: .stopped)
        session.updatedAt = Date()
    }

    private func fail(_ error: Error) {
        let message = error.userFacingMessage
        logger.log(.error, category: error.appLogCategory, "\(message) (\(error.technicalLogMessage))")
        stateMachine = PlaybackSessionStateMachine(state: session.state)
        try? transition(to: .failed(message))
        session.lastErrorMessage = message
        session.updatedAt = Date()
    }

    private func bindTranscodingProgress() {
        streamPreparationService.transcodingProgressPublisher
            .sink { [weak self] job in
                Task { @MainActor in
                    self?.applyTranscoding(job)
                }
            }
            .store(in: &cancellables)
    }

    private func prepareStreamForCurrentSession(
        selectionID: UUID,
        report: PlaybackCompatibilityReport
    ) async throws {
        guard let mediaFile = session.mediaFile,
              let metadata = session.metadata else {
            throw SessionError.notReady("Cannot prepare stream without selected media and metadata.")
        }

        guard report.mode != .unsupported else {
            try transition(to: .ready)
            logger.log(.warning, category: "Session", "Pipeline not started because media is unsupported")
            return
        }

        guard !isPreparingStream else {
            throw SessionError.busy(session.state)
        }

        logger.log(.info, category: "Session", "Starting media pipeline")
        isPreparingStream = true
        try transition(to: .preparing)

        do {
            let prepared = try await streamPreparationService.prepare(
                media: mediaFile,
                metadata: metadata,
                audioTrack: session.selectedAudioTrack,
                subtitle: session.selectedSubtitle,
                decision: report.decision
            )

            guard activeMediaSelectionID == selectionID else {
                logger.log(.debug, category: "Session", "Discarded stale prepared stream for \(mediaFile.displayName)")
                streamPreparationService.stop()
                isPreparingStream = false
                return
            }

            try validatePreparedURL(prepared.mediaURL)
            session.preparedStream = prepared
            session.transcodingJob = prepared.transcodingJob
            try transition(to: .ready)
            session.lastErrorMessage = nil
            session.updatedAt = Date()
            isPreparingStream = false
            logger.log(.info, category: "Session", "Stream URL ready: \(prepared.mediaURL.absoluteString)")
        } catch {
            isPreparingStream = false
            throw error
        }
    }

    private func applyTranscoding(_ job: TranscodingJob) {
        session.transcodingJob = job
        if let preparedStream = session.preparedStream,
           preparedStream.transcodingJob?.id == job.id {
            session.preparedStream = PreparedStream(
                id: preparedStream.id,
                mode: preparedStream.mode,
                mediaURL: preparedStream.mediaURL,
                subtitleURL: preparedStream.subtitleURL,
                metadata: preparedStream.metadata,
                decision: preparedStream.decision,
                transcodingJob: job
            )
        }

        if job.state == .failed {
            fail(TranscodingError.processFailed(status: -1, stderr: job.progress.message ?? "ffmpeg failed"))
        }

        session.updatedAt = Date()
    }

    private func transition(to nextState: AppSessionState) throws {
        stateMachine = PlaybackSessionStateMachine(state: session.state)
        try stateMachine.transition(to: nextState)
        session.state = stateMachine.state
    }

    private func validatePreparedURL(_ url: URL) throws {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty,
              host != "localhost",
              host != "127.0.0.1" else {
            throw SessionError.invalidPreparedURL(url)
        }
    }

    private func makeSubtitlePreparation(
        metadata: MediaMetadata,
        externalSubtitles: [SubtitleTrack]
    ) -> SubtitlePreparationResult {
        var compatibility = externalSubtitles.map { subtitle in
            if subtitle.format.lowercased() == "srt" {
                return SubtitleCompatibility.needsConversion(sourceFormat: "srt", targetFormat: "vtt")
            }

            return SubtitleCompatibility.unsupported(format: subtitle.format)
        }

        if metadata.hasSubtitles {
            compatibility.append(.embeddedUnsupported)
        }

        return SubtitlePreparationResult(
            externalTracks: externalSubtitles,
            embeddedTrackCount: metadata.subtitleStreams.count,
            compatibility: compatibility
        )
    }

    private func makeSubtitleTracks(
        metadata: MediaMetadata,
        externalSubtitles: [SubtitleTrack]
    ) -> [SubtitleTrackSelection] {
        var tracks: [SubtitleTrackSelection] = [.none]

        tracks.append(
            contentsOf: externalSubtitles.map { track in
                SubtitleTrackSelection(id: "external-\(track.id.uuidString)", kind: .externalSRT(track))
            }
        )

        tracks.append(
            contentsOf: metadata.subtitleStreams.map { stream in
                SubtitleTrackSelection(id: "embedded-\(stream.index)", kind: .embedded(stream))
            }
        )

        return tracks
    }

    private func restartPipelineAfterTrackChange() async {
        guard let report = session.compatibilityReport else {
            return
        }

        guard !isPreparingStream else {
            logger.log(.warning, category: "Session", "Track change recorded; pipeline is already preparing")
            return
        }

        streamPreparationService.stop()
        let selectionID = activeMediaSelectionID ?? UUID()
        activeMediaSelectionID = selectionID

        do {
            try await prepareStreamForCurrentSession(selectionID: selectionID, report: report)
        } catch {
            fail(error)
        }
    }
}
