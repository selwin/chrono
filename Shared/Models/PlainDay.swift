import Foundation

/// A day without a time, as Google writes it, such as "2026-12-31". Kept as text because a `Date` would need a time
/// zone, and could then fall on another day in a different one. Text in this form also sorts in date order.
enum PlainDay {
    /// When the day begins in `timeZone`.
    static func startOfDay(_ day: String, in timeZone: TimeZone) -> Date? {
        guard let date = try? Date(day, strategy: style(.gmt)) else { return nil }
        let components = Calendar.gregorian(in: .gmt).dateComponents([.year, .month, .day], from: date)
        // Not read in `timeZone` directly, because some days there start at 01:00, when the clocks go forward.
        return Calendar.gregorian(in: timeZone).date(from: components)
    }

    /// When the day after begins in `timeZone`.
    static func startOfDay(after day: String, in timeZone: TimeZone) -> Date? {
        adding(1, to: day).flatMap { startOfDay($0, in: timeZone) }
    }

    static func adding(_ days: Int, to day: String) -> String? {
        startOfDay(day, in: .gmt)
            .flatMap { Calendar.gregorian(in: .gmt).date(byAdding: .day, value: days, to: $0) }
            .map { text(for: $0, in: .gmt) }
    }

    /// The day that `date` falls on in `timeZone`.
    static func text(for date: Date, in timeZone: TimeZone) -> String { date.formatted(style(timeZone)) }

    private static func style(_ timeZone: TimeZone) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
    }
}
