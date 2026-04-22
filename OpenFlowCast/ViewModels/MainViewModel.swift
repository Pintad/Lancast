import Foundation
import AVFoundation

@MainActor
final class MainViewModel: ObservableObject {
    @Published var selectedDevice: CastDevice?

    private let state: AppState

    init(state: AppState) {
        self.state = state
    }

    var devices: [CastDevice] { state.castTransport.devices }

    func selectFile(_ url: URL) {
        state.currentFile = url
        state.mediaInfo = nil
        state.playbackMode = nil
        state.pipelineStatus = "Fichier chargé"
        state.logger.info("UI: fichier sélectionné \(url.lastPathComponent)")
    }

    func analyze() async {
        guard let file = state.currentFile else { return }
        state.pipelineStatus = "Analyse en cours"

        do {
            let media = try await state.mediaInspector.inspectMedia(at: file)
            state.mediaInfo = media
            let mode = state.decisionService.decidePlayback(for: media)
            state.playbackMode = mode
            state.pipelineStatus = "Analyse terminée"

            if mode == .directPlay {
                state.logger.info("Pipeline: direct play")
            } else {
                state.logger.info("Pipeline: transcodage requis")
            }
        } catch {
            state.pipelineStatus = "Erreur analyse"
            state.logger.error("Analyze failed: \(error.localizedDescription)")
        }
    }

    func cast() async {
        guard let inputFile = state.currentFile,
              let device = selectedDevice else { return }

        do {
            state.pipelineStatus = "Connexion device"
            try await state.castTransport.connect(to: device)
            state.castState = state.castTransport.state

            let outputURL: URL
            if state.playbackMode == .transcode {
                state.pipelineStatus = "Transcodage"
                outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("openflowcast-output.mp4")
                try await state.transcodingService.startTranscoding(inputURL: inputFile, outputURL: outputURL)
            } else {
                outputURL = inputFile
            }

            state.pipelineStatus = "Serveur HTTP"
            try state.streamingServer.startServing(fileURL: outputURL)

            guard let mediaURL = state.streamingServer.streamURL else {
                state.logger.error("Stream URL indisponible")
                return
            }

            state.pipelineStatus = "Chargement média sur mock cast"
            try await state.castTransport.load(mediaURL: mediaURL)
            state.castState = state.castTransport.state
            state.pipelineStatus = "Casting en cours"
        } catch {
            state.pipelineStatus = "Erreur casting"
            state.logger.error("Cast failed: \(error.localizedDescription)")
        }
    }

    func playLocal() {
        guard let currentFile = state.currentFile else { return }
        state.localPlayer.replaceCurrentItem(with: AVPlayerItem(url: currentFile))
        state.localPlayer.play()
        state.logger.info("Local player: lecture")
    }

    func pauseLocal() {
        state.localPlayer.pause()
        state.logger.info("Local player: pause")
    }

    func mockPlay() async {
        await state.castTransport.play()
        state.castState = state.castTransport.state
    }

    func mockPause() async {
        await state.castTransport.pause()
        state.castState = state.castTransport.state
    }

    func mockSeek(seconds: Double) async {
        await state.castTransport.seek(seconds: seconds)
    }
}
