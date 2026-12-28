import Foundation

/// How the meetings screen shows an event.
extension CalendarEvent {
    var isCancelled: Bool { state == .cancelled }

    /// Such as "09:00 - 09:30".
    func timeRangeText(in timeZone: TimeZone) -> String? {
        guard let start, let end else { return nil }
        return "\(start.timeText(in: timeZone)) - \(end.timeText(in: timeZone))"
    }

    /// Such as "Monday, 28 December". Names the last day too if the meeting runs past midnight.
    func dayText(in timeZone: TimeZone) -> String? {
        guard let start else { return nil }
        let startDay = start.dayText(in: timeZone)
        // One second earlier, because a meeting that ends at midnight doesn't reach the next day.
        guard let lastMoment = end?.addingTimeInterval(-1), lastMoment > start else { return startDay }
        let endDay = lastMoment.dayText(in: timeZone)
        return endDay == startDay ? startDay : "\(startDay) - \(endDay)"
    }

    /// Such as "Up next, in 40 min".
    func upNextText(at now: Date, in timeZone: TimeZone) -> String {
        guard let start, start > now else { return "Up next, now" }
        switch start.days(after: now, in: timeZone) {
        case 0:
            // Rounded up, so it never says 0 minutes.
            let totalMinutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
            let (hours, minutes) = totalMinutes.quotientAndRemainder(dividingBy: 60)
            if hours == 0 { return "Up next, in \(minutes) min" }
            if minutes == 0 { return "Up next, in \(hours) h" }
            return "Up next, in \(hours) h \(minutes) min"
        case 1: return "Up next, tomorrow"
        default: return "Up next, \(start.dayText(in: timeZone))"
        }
    }

    /// Without the organizer, whom Google can list as a guest of their own meeting.
    var invitedGuests: [Guest] {
        guests.filter { $0.email.caseInsensitiveCompare(account?.email ?? "") != .orderedSame }
    }

    /// How many guests accepted. Nil until someone replies.
    var replyCount: (accepted: Int, total: Int)? {
        let guests = invitedGuests
        guard guests.contains(where: { $0.response != .needsAction }) else { return nil }
        return (guests.count { $0.response == .accepted }, guests.count)
    }

    /// The link to join or copy. Nil disables both.
    var joinURL: URL? { isCancelled ? nil : meetURL }

    var isCreatingLink: Bool { !isCancelled && meetState == .pending }

    /// The Meet link or its progress. Nil if there is nothing to show.
    var linkText: String? {
        if isCancelled { return nil }
        return switch meetState {
        case .pending: "Creating link…"
        case .ready: meetURL.map { "\($0.host() ?? "")\($0.path())" }
        case .failed: "Google couldn't create a Meet link"
        case nil: nil
        }
    }

    /// What deleting the meeting does, naming the first few guests.
    var deletionText: String {
        let emails = invitedGuests.map(\.email)
        if emails.isEmpty { return "This removes it from Google Calendar. chrono can’t undo it." }
        let named = 5
        let others = emails.count - named
        let names = emails.prefix(named) + (others > 0 ? ["\(others) \(others == 1 ? "other" : "others")"] : [])
        // British English has no comma before "and".
        let list = names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
        return "\(list) will get a cancellation email."
    }
}

extension CalendarEvent.Guest.Response {
    /// Nil for a guest who hasn't replied.
    var text: String? {
        switch self {
        case .needsAction: nil
        case .accepted: "Accepted"
        case .declined: "Declined"
        case .tentative: "Maybe"
        }
    }
}

extension Calendar {
    static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

extension Date {
    /// Always such as "Thursday, 7 January", whatever the region.
    func dayText(in timeZone: TimeZone) -> String {
        formatted(
            Date.VerbatimFormatStyle(
                format: "\(weekday: .wide), \(day: .defaultDigits) \(month: .wide)",
                locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone,
                calendar: Calendar(identifier: .gregorian)))
    }

    /// "Yesterday", "Today" or "Tomorrow", or else the day itself.
    func relativeDayText(at now: Date, in timeZone: TimeZone) -> String {
        switch days(after: now, in: timeZone) {
        case -1: "Yesterday"
        case 0: "Today"
        case 1: "Tomorrow"
        default: dayText(in: timeZone)
        }
    }

    /// Counts calendar days, not periods of 24 hours.
    func days(after now: Date, in timeZone: TimeZone) -> Int {
        let calendar = Calendar.gregorian(in: timeZone)
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: self))
        return days.day ?? 0
    }
}
