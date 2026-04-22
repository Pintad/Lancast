import Foundation

public enum DependencyIssue: Equatable {
    case notFound(tool: String)
    case notExecutable(path: String)
    case versionTooOld(tool: String, found: String, required: String)
}

public struct DependencyStatus: Equatable {
    public var ffmpegPath: String?
    public var ffprobePath: String?
    public var issues: [DependencyIssue]

    public var isHealthy: Bool { issues.isEmpty }

    public init(ffmpegPath: String?, ffprobePath: String?, issues: [DependencyIssue]) {
        self.ffmpegPath = ffmpegPath
        self.ffprobePath = ffprobePath
        self.issues = issues
    }
}

public struct DependencyChecker {
    public var minimumFFmpegMajor = 6
    public var minimumFFprobeMajor = 6

    public init() {}

    public func validate(preferences: AppPreferences) -> DependencyStatus {
        let ffmpegPath = resolveBinary(named: "ffmpeg", preferredPath: preferences.ffmpegPath)
        let ffprobePath = resolveBinary(named: "ffprobe", preferredPath: preferences.ffprobePath)

        var issues = [DependencyIssue]()
        if ffmpegPath == nil { issues.append(.notFound(tool: "ffmpeg")) }
        if ffprobePath == nil { issues.append(.notFound(tool: "ffprobe")) }

        if let ffmpegPath, FileManager.default.isExecutableFile(atPath: ffmpegPath) == false {
            issues.append(.notExecutable(path: ffmpegPath))
        }
        if let ffprobePath, FileManager.default.isExecutableFile(atPath: ffprobePath) == false {
            issues.append(.notExecutable(path: ffprobePath))
        }

        if let ffmpegPath {
            if let major = parseMajorVersion(for: ffmpegPath), major < minimumFFmpegMajor {
                issues.append(.versionTooOld(tool: "ffmpeg", found: String(major), required: String(minimumFFmpegMajor)))
            }
        }

        if let ffprobePath {
            if let major = parseMajorVersion(for: ffprobePath), major < minimumFFprobeMajor {
                issues.append(.versionTooOld(tool: "ffprobe", found: String(major), required: String(minimumFFprobeMajor)))
            }
        }

        return DependencyStatus(ffmpegPath: ffmpegPath, ffprobePath: ffprobePath, issues: issues)
    }

    private func resolveBinary(named: String, preferredPath: String?) -> String? {
        if let preferredPath, !preferredPath.isEmpty {
            return preferredPath
        }

        let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let components = envPath.split(separator: ":").map(String.init)
        for component in components {
            let path = URL(fileURLWithPath: component).appendingPathComponent(named).path
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }
        return nil
    }

    private func parseMajorVersion(for executablePath: String) -> Int? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = ["-version"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return nil }
        let pattern = #"\bversion\s+(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(match.range(at: 1), in: output) else {
            return nil
        }
        return Int(output[range])
    }
}
