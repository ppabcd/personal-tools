import Foundation

enum TimestampTransform {
    /// Above this a number is taken as milliseconds (year 33658 in seconds).
    private static let millisecondThreshold = 1e12

    static func convert(_ input: String, now: Date) throws -> [DevOutput] {
        let date = try parsed(input.trimmingCharacters(in: .whitespacesAndNewlines), now: now)
        let seconds = date.timeIntervalSince1970
        return [
            DevOutput(label: "Unix seconds", value: String(Int(seconds.rounded(.down)))),
            DevOutput(label: "Unix milliseconds", value: String(Int((seconds * 1000).rounded(.down)))),
            DevOutput(label: "ISO 8601 (UTC)", value: isoFormatter().string(from: date)),
            DevOutput(label: "Local time", value: date.formatted(date: .complete, time: .standard)),
            DevOutput(label: "Relative", value: relative(date, to: now)),
        ]
    }

    static func describe(_ date: Date, relativeTo now: Date) -> String {
        "\(isoFormatter().string(from: date))  (\(relative(date, to: now)))"
    }

    private static func parsed(_ text: String, now: Date) throws -> Date {
        if text.isEmpty { return now }
        if let number = Double(text) {
            return Date(timeIntervalSince1970: number > millisecondThreshold ? number / 1000 : number)
        }
        let withFraction = isoFormatter()
        withFraction.formatOptions.insert(.withFractionalSeconds)
        guard let date = isoFormatter().date(from: text) ?? withFraction.date(from: text) else {
            throw DevToolError(message: "Use Unix seconds, milliseconds, or an ISO 8601 date like 2026-12-06T10:00:00Z.")
        }
        return date
    }

    private static func isoFormatter() -> ISO8601DateFormatter {
        ISO8601DateFormatter()
    }

    private static func relative(_ date: Date, to now: Date) -> String {
        RelativeDateTimeFormatter().localizedString(for: date, relativeTo: now)
    }
}
