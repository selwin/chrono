import Foundation

/// How the form shows a draft.
extension EventDraft {
    var dayText: String? {
        // In GMT, because midnight doesn't exist on every day in every time zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return day.flatMap(calendar.date(from:))?
            .formatted(Date.FormatStyle(timeZone: .gmt).weekday(.abbreviated).day().month(.abbreviated).year())
    }

    var timeText: String? { time.map(calendar.timeText) }

    static func durationText(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

extension Calendar {
    /// On a day without a clock change, so every time can be shown.
    func date(showing time: DateComponents) -> Date {
        date(from: DateComponents(year: 2001, month: 1, day: 1, hour: time.hour, minute: time.minute)) ?? .now
    }

    func timeText(_ time: DateComponents) -> String {
        date(showing: time).timeText(in: timeZone)
    }
}

extension Date {
    /// Always such as "01:00", because some regions write "1.00".
    func timeText(in timeZone: TimeZone = .current) -> String {
        formatted(
            Date.VerbatimFormatStyle(
                format: """
                    \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)
                    """,
                locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone,
                calendar: Calendar(identifier: .gregorian)))
    }
}

extension TimeZone {
    /// Such as "America/New York".
    var displayIdentifier: String { identifier.replacingOccurrences(of: "_", with: " ") }
}
