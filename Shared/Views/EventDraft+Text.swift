import Foundation

/// How the form shows a draft.
extension EventDraft {
    var startDayText: String? { day.flatMap(Self.dayText) }
    var startTimeText: String? { time.map(calendar.timeText) }
    var endDayText: String? { endDay.flatMap(Self.dayText) }
    var endTimeText: String? { endTime.map(calendar.timeText) }

    private static func dayText(_ day: DateComponents) -> String? {
        // In GMT, because midnight doesn't exist on every day in every time zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: day)?
            .formatted(Date.FormatStyle(timeZone: .gmt).weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// What is wrong with the start or end. A missing one isn't, because the form may not be finished.
    func timeErrorText(_ errors: Set<Error>) -> String? {
        if errors.contains(.missingStart) { return startTimeText.map(skippedText) }
        if errors.contains(.startsInPast) { return "This time has already passed." }
        if errors.contains(.endsBeforeStart) { return "The end time must be after the start time." }
        if errors.contains(.missingEnd) { return endTimeText.map(skippedText) }
        return nil
    }

    private func skippedText(_ time: String) -> String {
        "\(time) doesn't exist in \(timeZone.cityName) on this day, because clocks go forward."
    }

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

    /// Such as "New York".
    var cityName: String { displayIdentifier.split(separator: "/").last.map(String.init) ?? displayIdentifier }
}
