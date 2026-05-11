import Foundation

enum AppFormatters {
    static func duration(_ value: Double?) -> String {
        guard let value else { return "n/a" }
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute, .second]
        f.unitsStyle = .abbreviated
        return f.string(from: value) ?? "n/a"
    }

    static func bitrate(_ value: Int?) -> String {
        guard let value else { return "n/a" }
        return "\(value / 1_000) kb/s"
    }
}
