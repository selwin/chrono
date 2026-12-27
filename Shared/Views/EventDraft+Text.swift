import Foundation

/// How the form and the preview show a draft.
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

    /// One line with everything but the title. The time zone is left out when it is the user's own.
    func previewText(localTimeZone: TimeZone = .current) -> String {
        var texts = [dayText ?? "No day", timeText ?? "No time"]
        if timeZone != localTimeZone { texts.append(timeZone.displayIdentifier) }
        return (texts + [Self.durationText(minutes)] + guests).joined(separator: ", ")
    }
}

extension Calendar {
    /// On a day without a clock change, so every time can be shown.
    func date(showing time: DateComponents) -> Date {
        date(from: DateComponents(year: 2001, month: 1, day: 1, hour: time.hour, minute: time.minute)) ?? .now
    }

    func timeText(_ time: DateComponents) -> String {
        date(showing: time).formatted(Date.FormatStyle(time: .shortened, timeZone: timeZone))
    }
}

extension TimeZone {
    /// Such as "America/New York".
    var displayIdentifier: String { identifier.replacingOccurrences(of: "_", with: " ") }
}
