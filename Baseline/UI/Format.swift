import BaselineCore
import Foundation

/// One number format per kind of figure, used everywhere.
enum Format {
    static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    static func strain(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    /// "7:42" for 7 h 42 min.
    static func hours(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }

    /// "7 h 42 min", for sentences and labels.
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    /// "+8% vs 30-day avg" style change for a comparison.
    static func change(_ comparison: BaselineComparison, digits: Int = 0, unit: String = "") -> String {
        let delta = comparison.delta
        let sign = delta > 0 ? "+" : delta < 0 ? "−" : "±"
        return "\(sign)\(number(abs(delta), digits: digits))\(unit) vs 30-day avg"
    }

    static func dayTitle(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    static func relative(_ date: Date, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h ago" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

extension RecoveryBand {
    var label: String {
        switch self {
        case .high: "Ready for load"
        case .moderate: "Maintaining"
        case .low: "Recover today"
        }
    }
}
