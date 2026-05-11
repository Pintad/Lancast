import Foundation

enum BinarySource: Equatable {
    case bundled
    case system

    var displayName: String {
        switch self {
        case .bundled:
            return "Bundled"
        case .system:
            return "System"
        }
    }
}

struct ResolvedBinary: Equatable {
    let name: String
    let url: URL
    let source: BinarySource
}

enum BinaryLocator {
    static func resolve(_ executableName: String) -> ResolvedBinary? {
        let fileManager = FileManager.default

        for candidate in bundledCandidates(for: executableName) {
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return ResolvedBinary(name: executableName, url: candidate, source: .bundled)
            }
        }

        let environmentPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let pathCandidates = environmentPath
            .split(separator: ":")
            .map(String.init)

        let commonDirectories = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin"
        ]

        for directory in pathCandidates + commonDirectories {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent(executableName)
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return ResolvedBinary(name: executableName, url: candidate, source: .system)
            }
        }

        return nil
    }

    static func locate(_ executableName: String) -> URL? {
        resolve(executableName)?.url
    }

    private static func bundledCandidates(for executableName: String) -> [URL] {
        var candidates: [URL] = []

        if let resourceURL = Bundle.main.url(forResource: executableName, withExtension: nil) {
            candidates.append(resourceURL)
        }

        if let toolURL = Bundle.main.url(forResource: executableName, withExtension: nil, subdirectory: "Tools") {
            candidates.append(toolURL)
        }

        if let resourcesURL = Bundle.main.resourceURL {
            candidates.append(resourcesURL.appendingPathComponent(executableName))
            candidates.append(resourcesURL.appendingPathComponent("Tools", isDirectory: true).appendingPathComponent(executableName))
        }

        return candidates
    }
}
