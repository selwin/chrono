import Foundation

/// How the meetings screen shows an event.
extension CalendarEvent {
    var isCancelled: Bool { state == .cancelled }

    /// Such as "09:00 - 09:30".
    func timeRangeText(in timeZone: TimeZone) -> String? {
        guard let start, let end else { return nil }
        return "\(start.timeText(in: timeZone)) - \(end.timeText(in: timeZone))"
    }

    /// Such as "Monday, 28 Dec". Names the last day too if the meeting runs past midnight.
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

    /// Nil if Google didn't say who organizes someone else's meeting.
    var organizer: String? { organizerEmail ?? (isOrganizer ? account?.email : nil) }

    /// Google can list the organizer as a guest of their own meeting.
    private var guestsWithoutOrganizer: [Guest] {
        guests.filter { $0.email.caseInsensitiveCompare(organizer ?? "") != .orderedSame }
    }

    /// In the order to show them: you first, with your `pending` answer if there is one. Without the organizer.
    func invitedGuests(pending: Guest.Response? = nil) -> [Guest] {
        var guests = guestsWithoutOrganizer
        guard let selfAttendeeEmail, let index = guests.firstIndex(where: { $0.email == selfAttendeeEmail }) else {
            return guests
        }
        var you = guests.remove(at: index)
        if let pending { you.response = pending }
        return [you] + guests
    }

    /// How many guests accepted. Nil until someone replies.
    func replyCount(pending: Guest.Response? = nil) -> (accepted: Int, total: Int)? {
        let responses = guestsWithoutOrganizer.map { guest in
            guest.email == selfAttendeeEmail ? pending ?? guest.response : guest.response
        }
        guard responses.contains(where: { $0 != .needsAction }) else { return nil }
        return (responses.count { $0 == .accepted }, responses.count)
    }

    /// The link to join or copy. Nil disables both.
    var joinURL: URL? { isCancelled ? nil : meetingURL }

    var isCreatingLink: Bool { !isCancelled && meetingState == .pending }

    /// The link, or the progress of the Meet link chrono asked for. Nil if there is nothing to show.
    var linkText: String? {
        if isCancelled { return nil }
        if let meetingURL { return "\(meetingURL.host() ?? "")\(meetingURL.path())" }
        return switch meetingState {
        case .pending: "Creating link…"
        case .failed: "Google couldn't create a Meet link"
        case .ready, nil: nil
        }
    }

    /// Without the files that the notes already link to.
    func attachmentsNotLinked(in notes: AttributedString?) -> [Attachment] {
        let links = notes?.runs.compactMap(\.link) ?? []
        return attachments.filter { file in !links.contains(where: file.isOpened) }
    }

    /// What deleting the meeting does, naming the first few guests.
    var deletionText: String {
        let scope = isRecurringOccurrence ? "Only this occurrence is deleted. " : ""
        let emails = guestsWithoutOrganizer.map(\.email)
        if emails.isEmpty { return "\(scope)This removes it from Google Calendar. chrono can’t undo it." }
        let named = 5
        let others = emails.count - named
        let names = emails.prefix(named) + (others > 0 ? ["\(others) \(others == 1 ? "other" : "others")"] : [])
        // British English has no comma before "and".
        let list = names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
        return "\(scope)\(list) will get a cancellation email."
    }
}

extension CalendarEvent.Attachment {
    /// One Google Drive file can have several links, such as to view it or to edit it.
    fileprivate func isOpened(by link: URL) -> Bool {
        if link == url { return true }
        guard let fileID, ["docs.google.com", "drive.google.com"].contains(link.host()?.lowercased()) else {
            return false
        }
        // Such as "/document/d/ID/edit" or "/open?id=ID".
        let queryItems = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return link.pathComponents.contains(fileID) || queryItems.contains(URLQueryItem(name: "id", value: fileID))
    }
}

extension CalendarEvent.Guest.Response {
    var statusLabel: String {
        switch self {
        case .needsAction: "No reply yet"
        case .accepted: "Accepted"
        case .declined: "Declined"
        case .tentative: "Maybe"
        }
    }

    var systemImageName: String {
        switch self {
        case .needsAction: "circle"
        case .accepted: "checkmark.circle.fill"
        case .declined: "xmark.circle"
        case .tentative: "questionmark.circle"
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
    /// In the region's order, such as "Thursday, 7 Jan" or "Thursday, Jan 7".
    func dayText(in timeZone: TimeZone, locale: Locale = .current) -> String {
        formatted(
            Date.FormatStyle(locale: locale, calendar: Calendar(identifier: .gregorian), timeZone: timeZone)
                .weekday(.wide).day().month(.abbreviated))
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
