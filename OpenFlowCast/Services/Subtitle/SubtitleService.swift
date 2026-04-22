import Foundation

final class SubtitleService: SubtitleServiceProtocol {
    func loadSubtitle(url: URL) throws -> SubtitleFile {
        guard url.pathExtension.lowercased() == "srt" else {
            throw CocoaError(.fileReadUnknown)
        }
        return SubtitleFile(url: url, languageHint: nil)
    }
}
