import Foundation
import Combine

protocol TranscodingServiceProtocol {
    var progressPublisher: AnyPublisher<TranscodingJob, Never> { get }

    func startTranscoding(input: URL, metadata: MediaMetadata, audioTrack: AudioTrackSelection?, subtitle: SubtitleTrack?) async throws -> TranscodingJob
    func stop(job: TranscodingJob)
    func stopAll()
    func cleanup(job: TranscodingJob)
}

final class FFmpegTranscodingService: TranscodingServiceProtocol, @unchecked Sendable {
    private let logger: LoggingServiceProtocol
    private var runningProcesses: [UUID: Process] = [:]
    private var runningJobs: [UUID: TranscodingJob] = [:]
    private var runningJobIDsByInput: [URL: UUID] = [:]
    private var cancelledJobIDs = Set<UUID>()
    private let progressSubject = PassthroughSubject<TranscodingJob, Never>()

    init(logger: LoggingServiceProtocol) {
        self.logger = logger
    }

    var progressPublisher: AnyPublisher<TranscodingJob, Never> {
        progressSubject.eraseToAnyPublisher()
    }

    func startTranscoding(input: URL, metadata: MediaMetadata, audioTrack: AudioTrackSelection?, subtitle: SubtitleTrack?) async throws -> TranscodingJob {
        guard let ffmpeg = BinaryLocator.resolve("ffmpeg") else {
            logger.log(.error, category: "Transcoding", "ffmpeg is missing; cannot prepare a transcoded stream")
            throw TranscodingError.executableMissing
        }

        logger.log(.info, category: "Transcoding", "Using \(ffmpeg.source.displayName.lowercased()) ffmpeg at \(ffmpeg.url.path)")

        if let existingJobID = runningJobIDsByInput[input],
           let existingJob = runningJobs[existingJobID],
           runningProcesses[existingJobID]?.isRunning == true {
            logger.log(.info, category: "Transcoding", "Reusing running ffmpeg job \(existingJob.id.uuidString)")
            return existingJob
        }

        let jobID = UUID()
        let outputDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenFlowCast", isDirectory: true)
            .appendingPathComponent(jobID.uuidString, isDirectory: true)
        let playlistFile = outputDirectory.appendingPathComponent("index.m3u8")
        let logFile = outputDirectory.appendingPathComponent("ffmpeg.log")

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true, attributes: nil)
        _ = FileManager.default.createFile(atPath: logFile.path, contents: nil)

        let segmentPattern = outputDirectory.appendingPathComponent("segment_%03d.ts").path
        let selectedAudioStream = audioTrack?.stream ?? metadata.audioStreams.first
        let audioMap = selectedAudioStream.map { "0:\($0.index)" } ?? "0:a:0?"

        if let selectedAudioStream {
            logger.log(.info, category: "Transcoding", "Selected audio track: index \(selectedAudioStream.index), codec \(selectedAudioStream.codecDescription), language \(selectedAudioStream.language ?? "unknown")")
            logger.log(.info, category: "Transcoding", "Audio transcoding: \(selectedAudioStream.codecDescription.uppercased()) -> AAC")
        } else {
            logger.log(.warning, category: "Transcoding", "No valid audio stream selected")
        }

        let arguments = [
            "-hide_banner",
            "-y",
            "-nostats",
            "-i", input.path,
            "-map", "0:v:0",
            "-map", audioMap,
            "-c:v", "libx264",
            "-preset", "veryfast",
            "-crf", "22",
            "-c:a", "aac",
            "-b:a", "160k",
            "-ac", "2",
            "-ar", "48000",
            "-f", "hls",
            "-hls_time", "4",
            "-hls_list_size", "0",
            "-hls_segment_filename", segmentPattern,
            "-progress", "pipe:1",
            playlistFile.path
        ]

        logger.log(.debug, category: "Transcoding", "ffmpeg command: \(Self.shellCommand(executable: ffmpeg.url.path, arguments: arguments))")

        if subtitle != nil {
            logger.log(.info, category: "Transcoding", "External subtitles will be exposed separately for this MVP")
        }

        let process = Process()
        process.executableURL = ffmpeg.url
        process.arguments = arguments

        let logHandle = try FileHandle(forWritingTo: logFile)
        let progressPipe = Pipe()
        let diagnosticsPipe = Pipe()
        process.standardOutput = progressPipe
        process.standardError = diagnosticsPipe

        process.terminationHandler = { [weak self] process in
            try? logHandle.close()
            progressPipe.fileHandleForReading.readabilityHandler = nil
            diagnosticsPipe.fileHandleForReading.readabilityHandler = nil

            DispatchQueue.main.async {
                self?.handleTermination(jobID: jobID, status: process.terminationStatus)
            }
        }

        logger.log(.info, category: "Transcoding", "Starting transcoding job \(jobID.uuidString)")

        var job = TranscodingJob(
            id: jobID,
            inputURL: input,
            processIdentifier: 0,
            outputDirectory: outputDirectory,
            playlistFile: playlistFile,
            logFile: logFile,
            startedAt: Date(),
            state: .starting,
            progress: TranscodingProgress(
                state: .starting,
                processedTime: nil,
                totalDuration: nil,
                speed: nil,
                message: "Starting ffmpeg"
            ),
            isPlaylistReady: false
        )

        runningJobs[jobID] = job
        runningJobIDsByInput[input] = jobID
        publish(job)

        do {
            try process.run()
        } catch {
            runningJobs.removeValue(forKey: jobID)
            runningJobIDsByInput.removeValue(forKey: input)
            throw TranscodingError.processFailed(status: -1, stderr: error.localizedDescription)
        }

        job.processIdentifier = process.processIdentifier
        job.state = .transcoding
        job.progress.state = .transcoding
        job.progress.message = "Transcoding"
        runningProcesses[jobID] = process
        runningJobs[jobID] = job
        publish(job)
        observeProgress(pipe: progressPipe, jobID: jobID)
        observeDiagnostics(pipe: diagnosticsPipe, logHandle: logHandle, jobID: jobID)

        for _ in 0..<30 {
            if FileManager.default.fileExists(atPath: playlistFile.path) {
                let includesAudio = await validateHLSAudio(playlistFile: playlistFile)
                logger.log(includesAudio ? .info : .warning, category: "Transcoding", "HLS output includes audio: \(includesAudio ? "yes" : "no")")

                job.state = .transcoding
                job.isPlaylistReady = true
                job.progress.state = .transcoding
                job.progress.message = "HLS playlist ready"
                runningJobs[jobID] = job
                publish(job)
                logger.log(.info, category: "Transcoding", "HLS playlist ready")
                return job
            }

            if !process.isRunning {
                let logText = (try? String(contentsOf: logFile, encoding: .utf8)) ?? "No ffmpeg log available"
                throw TranscodingError.processFailed(status: process.terminationStatus, stderr: logText)
            }

            try await Task.sleep(nanoseconds: 300_000_000)
        }

        logger.log(.warning, category: "Transcoding", "HLS playlist is not visible yet; continuing with live job")
        return job
    }

    func stop(job: TranscodingJob) {
        guard let process = runningProcesses.removeValue(forKey: job.id), process.isRunning else {
            return
        }

        logger.log(.info, category: "Transcoding", "Stopping ffmpeg job \(job.id.uuidString)")
        cancelledJobIDs.insert(job.id)
        process.terminate()
        update(jobID: job.id, state: .cancelled, message: "Cancelled")
    }

    func stopAll() {
        for (jobID, process) in runningProcesses where process.isRunning {
            cancelledJobIDs.insert(jobID)
            process.terminate()
            update(jobID: jobID, state: .cancelled, message: "Cancelled")
        }

        runningProcesses.removeAll()
        runningJobIDsByInput.removeAll()
    }

    func cleanup(job: TranscodingJob) {
        stop(job: job)

        do {
            try FileManager.default.removeItem(at: job.outputDirectory)
            logger.log(.debug, category: "Transcoding", "Cleaned \(job.outputDirectory.path)")
        } catch {
            logger.log(.warning, category: "Transcoding", "Could not clean \(job.outputDirectory.path): \(error.localizedDescription)")
        }
    }

    private func observeProgress(pipe: Pipe, jobID: UUID) {
        var buffer = ""
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
                return
            }

            buffer += text
            let chunks = buffer.components(separatedBy: "\n")
            buffer = chunks.last ?? ""

            let lines = chunks.dropLast()
            DispatchQueue.main.async {
                self?.parseProgress(lines: Array(lines), jobID: jobID)
            }
        }
    }

    private func parseProgress(lines: [String], jobID: UUID) {
        guard var job = runningJobs[jobID] else {
            return
        }

        var updatedProgress = job.progress

        for line in lines {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }

            switch parts[0] {
            case "out_time_ms":
                if let microseconds = TimeInterval(parts[1]) {
                    updatedProgress.processedTime = microseconds / 1_000_000
                }
            case "out_time":
                if let seconds = Self.parseFFmpegTimestamp(parts[1]) {
                    updatedProgress.processedTime = seconds
                }
            case "speed":
                updatedProgress.speed = parts[1]
            case "progress":
                if parts[1] == "end" {
                    updatedProgress.state = .finished
                    updatedProgress.message = "Completed"
                }
            default:
                break
            }
        }

        job.progress = updatedProgress
        runningJobs[jobID] = job
        publish(job)
    }

    private func observeDiagnostics(pipe: Pipe, logHandle: FileHandle, jobID: UUID) {
        var lineBuffer = ""
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else {
                return
            }

            try? logHandle.write(contentsOf: data)
            lineBuffer += text
            let lines = lineBuffer.components(separatedBy: .newlines)
            lineBuffer = lines.last ?? ""

            DispatchQueue.main.async {
                self?.parseDiagnostics(lines: Array(lines.dropLast()), jobID: jobID)
            }
        }
    }

    private func parseDiagnostics(lines: [String], jobID: UUID) {
        guard var job = runningJobs[jobID] else {
            return
        }

        var updated = false
        for line in lines {
            if let duration = Self.parseDurationLine(line) {
                job.progress.totalDuration = duration
                updated = true
            }

            if line.localizedCaseInsensitiveContains("error") {
                logger.log(.warning, category: "Transcoding", line.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        if updated {
            runningJobs[jobID] = job
            publish(job)
        }
    }

    private func handleTermination(jobID: UUID, status: Int32) {
        defer {
            if let job = runningJobs[jobID] {
                runningJobIDsByInput.removeValue(forKey: job.inputURL)
            }
            runningProcesses.removeValue(forKey: jobID)
            cancelledJobIDs.remove(jobID)
        }

        if cancelledJobIDs.contains(jobID) {
            logger.log(.info, category: "Transcoding", "ffmpeg cancelled")
            update(jobID: jobID, state: .cancelled, message: "Cancelled")
        } else if status == 0 {
            logger.log(.info, category: "Transcoding", "ffmpeg completed")
            update(jobID: jobID, state: .finished, message: "Completed")
        } else {
            logger.log(.error, category: "Transcoding", "ffmpeg exited with status \(status)")
            update(jobID: jobID, state: .failed, message: "ffmpeg exited with status \(status)")
        }
    }

    private func update(jobID: UUID, state: TranscodingState, message: String) {
        guard var job = runningJobs[jobID] else {
            return
        }

        job.state = state
        job.progress.state = state
        job.progress.message = message
        if state == .finished {
            job.progress.processedTime = job.progress.totalDuration ?? job.progress.processedTime
        }
        runningJobs[jobID] = job
        publish(job)
    }

    private func publish(_ job: TranscodingJob) {
        progressSubject.send(job)
    }

    private func validateHLSAudio(playlistFile: URL) async -> Bool {
        guard let ffprobe = BinaryLocator.resolve("ffprobe") else {
            logger.log(.warning, category: "Transcoding", "ffprobe is missing; cannot validate HLS audio track")
            return false
        }

        for _ in 0..<10 {
            let arguments = [
                "-v", "error",
                "-select_streams", "a",
                "-show_entries", "stream=index,codec_name,channels,sample_rate",
                "-of", "json",
                playlistFile.path
            ]

            do {
                let result = try await ProcessRunner.run(executableURL: ffprobe.url, arguments: arguments)
                if result.status == 0,
                   let text = String(data: result.standardOutput, encoding: .utf8),
                   text.contains("\"codec_name\"") {
                    logger.log(.debug, category: "Transcoding", "HLS audio validation output: \(text.trimmingCharacters(in: .whitespacesAndNewlines))")
                    return true
                }

                if result.status != 0 {
                    logger.log(.debug, category: "Transcoding", "HLS audio validation pending: \(result.standardErrorText)")
                }
            } catch {
                logger.log(.debug, category: "Transcoding", "HLS audio validation pending: \(error.localizedDescription)")
            }

            try? await Task.sleep(nanoseconds: 300_000_000)
        }

        return false
    }

    private static func shellCommand(executable: String, arguments: [String]) -> String {
        ([executable] + arguments)
            .map(shellEscaped)
            .joined(separator: " ")
    }

    private static func shellEscaped(_ value: String) -> String {
        if value.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: "'\"\\$`"))) == nil {
            return value
        }

        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func parseDurationLine(_ line: String) -> TimeInterval? {
        guard let range = line.range(of: "Duration: ") else {
            return nil
        }

        let suffix = line[range.upperBound...]
        let timestamp = suffix.split(separator: ",").first.map(String.init) ?? ""
        return parseFFmpegTimestamp(timestamp)
    }

    private static func parseFFmpegTimestamp(_ value: String) -> TimeInterval? {
        let parts = value.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 3,
              let hours = TimeInterval(parts[0]),
              let minutes = TimeInterval(parts[1]),
              let seconds = TimeInterval(parts[2]) else {
            return nil
        }

        return hours * 3600 + minutes * 60 + seconds
    }
}
