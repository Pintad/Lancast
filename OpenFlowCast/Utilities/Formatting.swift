import Foundation

enum Formatting {
    static func percent(_ value: Double) -> String {
        NumberFormatter.percent.string(from: NSNumber(value: value)) ?? "\(Int(value * 100))%"
    }

    static func duration(_ value: TimeInterval) -> String {
        let total = max(Int(value), 0)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }

        return String(format: "%02d:%02d", minutes, seconds)
    }
}

private extension NumberFormatter {
    static let percent: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter
    }()
}
