import AppKit
import Foundation
import UniformTypeIdentifiers

enum AppKitFilePicker {
    static func selectVideoFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            .movie,
            .video,
            .mpeg4Movie,
            .quickTimeMovie,
            UTType(filenameExtension: "mkv"),
            UTType(filenameExtension: "webm"),
            UTType(filenameExtension: "avi")
        ].compactMap { $0 }
        panel.title = "Open Video"
        panel.prompt = "Open"

        return panel.runModal() == .OK ? panel.urls : []
    }

    static func selectVideoFile() -> URL? {
        selectVideoFiles().first
    }

    static func selectLogExportDestination() -> URL? {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "OpenFlowCast-Logs.txt"
        panel.title = "Export Logs"
        panel.prompt = "Export"

        return panel.runModal() == .OK ? panel.url : nil
    }
}
