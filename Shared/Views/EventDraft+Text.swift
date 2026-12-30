import Foundation

/// How the form shows a draft.
extension EventDraft {
    var startTimeText: String? { time.map(calendar.timeText) }
    var endTimeText: String? { endTime.map(calendar.timeText) }

    func startDayText(now: Date = .now) -> String? { day.flatMap { dayText($0, now: now) } }
    func endDayText(now: Date = .now) -> String? { endDay.flatMap { dayText($0, now: now) } }

    /// Such as "Tue, 29 Dec", or "28 Mar 2027" in another year, because the field has no room for both.
    private func dayText(_ day: DateComponents, now: Date) -> String? {
        let isThisYear = day.year == self.calendar.component(.year, from: now)
        let style = Date.FormatStyle(timeZone: .gmt).day().month(.abbreviated)
        // In GMT, because midnight doesn't exist on every day in every time zone.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: day)?.formatted(isThisYear ? style.weekday(.abbreviated) : style.year())
    }

    /// What is wrong with the start or end. A missing one isn't, because the form may not be finished.
    func timeErrorText(_ errors: Set<Error>) -> String? {
        if errors.contains(.missingStart) { return startTimeText.map(skippedText) }
        if errors.contains(.startsInPast) { return "This time has already passed." }
        if errors.contains(.endsBeforeStart) { return "The end time must be after the start time." }
        if errors.contains(.missingEnd) { return endTimeText.map(skippedText) }
        return nil
    }

    /// What Create will do, or what to fix first. Nil while a field is still empty, which the form already shows.
    func footerNote(_ errors: Set<Error>) -> String? {
        guard errors.isDisjoint(with: [.missingTitle, .missingDay, .missingTime]) else { return nil }
        if errors.contains(.endsBeforeStart) { return "Choose a later end" }
        if !errors.isDisjoint(with: [.startsInPast, .missingStart, .missingEnd]) { return "Choose another time" }
        if errors.contains(.invalidGuests) { return "Fix the guest's address" }
        if errors.contains(.unfinishedGuest) { return "Finish adding the guest" }
        switch guests.count {
        case 0: return "Sends no emails"
        case 1: return "Emails 1 guest"
        default: return "Emails \(guests.count) guests"
        }
    }

    /// When to look up offsets, because clock changes move them.
    func offsetDate(now: Date = .now) -> Date { start ?? day.flatMap(calendar.date(from:)) ?? now }

    /// Such as "GMT+7", on the chosen day.
    func timeZoneText(now: Date = .now) -> String {
        offsetDate(now: now).formatted(
            Date.FormatStyle(locale: Locale(identifier: "en_US"), timeZone: timeZone).timeZone(.localizedGMT(.short)))
    }

    /// The offset if the meeting were in another time zone.
    func timeZoneText(in timeZone: TimeZone, now: Date = .now) -> String {
        var draft = self
        draft.timeZone = timeZone
        return draft.timeZoneText(now: now)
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
