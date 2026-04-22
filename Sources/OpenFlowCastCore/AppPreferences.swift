import Foundation

public enum LogLevel: String, Codable, CaseIterable {
    case error
    case warning
    case info
    case debug
    case trace
}

public enum SubtitleBehavior: String, Codable, CaseIterable {
    case auto
    case alwaysEnabled
    case disabled
}

public enum TranscodingPreset: String, Codable, CaseIterable {
    case directPlayPreferred
    case balanced
    case quality
    case speed
}

public struct AppPreferences: Codable, Equatable {
    public var ffmpegPath: String?
    public var ffprobePath: String?
    public var preferredLocalPort: Int
    public var defaultTranscodingPreset: TranscodingPreset
    public var initialVolume: Double
    public var logLevel: LogLevel
    public var advancedDebugEnabled: Bool
    public var subtitleBehavior: SubtitleBehavior
    public var preferredDeviceID: String?

    public init(
        ffmpegPath: String? = nil,
        ffprobePath: String? = nil,
        preferredLocalPort: Int = 8080,
        defaultTranscodingPreset: TranscodingPreset = .balanced,
        initialVolume: Double = 0.8,
        logLevel: LogLevel = .info,
        advancedDebugEnabled: Bool = false,
        subtitleBehavior: SubtitleBehavior = .auto,
        preferredDeviceID: String? = nil
    ) {
        self.ffmpegPath = ffmpegPath
        self.ffprobePath = ffprobePath
        self.preferredLocalPort = preferredLocalPort
        self.defaultTranscodingPreset = defaultTranscodingPreset
        self.initialVolume = min(max(initialVolume, 0), 1)
        self.logLevel = logLevel
        self.advancedDebugEnabled = advancedDebugEnabled
        self.subtitleBehavior = subtitleBehavior
        self.preferredDeviceID = preferredDeviceID
    }
}
