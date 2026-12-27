import Foundation

/// Turns the words a parser found into real values. Words it doesn't understand leave their field empty.
struct DateResolver {
    let now: Date
    /// Where the user is, which decides what "today" means. The event can be in another time zone.
    let localTimeZone: TimeZone

    func resolve(_ parts: EventParts) -> EventDraft {
        var draft = EventDraft(title: parts.title, guestText: parts.guests.joined(separator: ", "))
        draft.timeZone = parts.timeZone.flatMap { Self.timeZone($0.lowercased()) } ?? localTimeZone
        draft.day = parts.day.flatMap { day($0.lowercased()) }
        if let time = parts.time.flatMap({ TimeRange($0.lowercased()) }) {
            draft.time = DateComponents(hour: time.start / 60, minute: time.start % 60)
            if let end = time.end { draft.minutes = Self.minutes(from: time.start, to: end, in: draft) }
        }
        if let minutes = parts.duration.flatMap({ Self.duration($0.lowercased()) }) { draft.minutes = minutes }
        return draft
    }

    /// The end is a time on the clock, so a clock change in between makes the event shorter or longer.
    private static func minutes(from start: Int, to end: Int, in draft: EventDraft) -> Int {
        guard let day = draft.day, let startDate = draft.start,
            let endDate = draft.calendar.date(
                from: DateComponents(
                    year: day.year, month: day.month, day: day.day.map { $0 + end / 1440 }, hour: end % 1440 / 60,
                    minute: end % 60)),
            // A start in the skipped hour is moved, possibly past the end. The form refuses it anyway.
            endDate > startDate
        else { return end - start }
        return Int(endDate.timeIntervalSince(startDate) / 60)
    }

    /// Lets a parser leave words in the title that would be ignored here.
    static func isTime(_ words: String) -> Bool { TimeRange(words.lowercased()) != nil }
    static func isDuration(_ words: String) -> Bool { duration(words.lowercased()) != nil }

    private static func duration(_ words: String) -> Int? {
        guard let match = words.wholeMatch(of: /(\d+(?:\.\d+)?) ?(h|m)[a-z]*(?: ?(\d+) ?m[a-z]*)?/),
            let amount = Double(match.1)
        else { return nil }
        let extra = match.3.flatMap { Double($0) } ?? 0
        let minutes = (amount * (match.2 == "h" ? 60 : 1) + extra).rounded()
        return (1...1440).contains(minutes) ? Int(minutes) : nil
    }
}

// MARK: - Days

extension DateResolver {
    /// No day here starts or ends with a clock change, so counting days is safe.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private var today: Date? {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = localTimeZone
        return Self.calendar.date(from: local.dateComponents([.year, .month, .day], from: now))
    }

    private func day(_ words: String) -> DateComponents? {
        if words == "today" { return day(after: 0) }
        if words == "tomorrow" { return day(after: 1) }
        if let match = words.wholeMatch(of: /in (\d+) days?/) { return Int(match.1).flatMap(day(after:)) }
        if let match = words.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d)/) {
            return date(year: Int(match.1), month: Int(match.2), day: Int(match.3))
        }
        if let match = words.wholeMatch(of: /the (\d+)(?:st|nd|rd|th)/) { return date(day: Int(match.1)) }
        if let match = words.wholeMatch(of: /(\d+)(?:st|nd|rd|th)? ([a-z]+)(?:,? (\d{4}))?/),
            let month = Self.months[String(match.2)]
        {
            return date(year: match.3.flatMap { Int($0) }, month: month, day: Int(match.1))
        }
        if let match = words.wholeMatch(of: /([a-z]+) (\d+)(?:st|nd|rd|th)?(?:,? (\d{4}))?/),
            let month = Self.months[String(match.1)]
        {
            return date(year: match.3.flatMap { Int($0) }, month: month, day: Int(match.2))
        }
        if let match = words.wholeMatch(of: /(next |this )?([a-z]+)/),
            let weekday = Self.weekdays[String(match.2)]
        {
            return next(weekday, inFollowingWeek: match.1 == "next ")
        }
        return nil
    }

    private func day(after days: Int) -> DateComponents? {
        today.flatMap { Self.calendar.date(byAdding: .day, value: days, to: $0) }.map(Self.components)
    }

    /// Without a year, the next such date, which can be today.
    private func date(year: Int? = nil, month: Int? = nil, day: Int?) -> DateComponents? {
        let wanted = DateComponents(year: year, month: month, day: day)
        // Calendar would turn 30 February into 2 March.
        if year != nil { return wanted.isValidDate(in: Self.calendar) ? wanted : nil }
        return today.flatMap {
            Self.calendar.nextDate(after: $0.addingTimeInterval(-1), matching: wanted, matchingPolicy: .strict)
        }.map(Self.components)
    }

    private func next(_ weekday: Int, inFollowingWeek: Bool) -> DateComponents? {
        guard let today else { return nil }
        // Calendar counts from Sunday, which is 1. Weeks here start on Monday, which is 0.
        let current = (Self.calendar.component(.weekday, from: today) + 5) % 7
        // Today's own weekday means a week from now.
        return day(after: inFollowingWeek ? 7 - current + weekday : (weekday - current + 6) % 7 + 1)
    }

    private static func components(_ date: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }
}

// MARK: - Times

/// Minutes since midnight. The end passes 1440 when it is on the next day.
private struct TimeRange {
    let start: Int
    let end: Int?

    init?(_ words: String) {
        if let time = ClockTime(words) {
            (start, end) = (time.defaultMinutesSinceMidnight, nil)
            return
        }
        guard let match = words.wholeMatch(of: /(.+?) ?(?:-|–|to|until|till) ?(.+)/),
            let first = ClockTime(String(match.1)),
            let last = ClockTime(String(match.2))
        else { return nil }

        var start = first.defaultMinutesSinceMidnight
        if !first.isExact, let half = last.half {
            // "3-4pm" is in one half of the day, "11-1pm" is not.
            start = first.minutes(in: half)
            if start > last.defaultMinutesSinceMidnight { start = first.minutes(in: half == .am ? .pm : .am) }
        }
        // An hour without am or pm is the next time a clock shows it.
        var end = last.isExact ? last.defaultMinutesSinceMidnight : last.minutes(in: .am)
        let step = last.isExact ? 1440 : 720
        // The same time twice isn't a range.
        if (end - start) % step == 0 { return nil }
        while end < start { end += step }
        (self.start, self.end) = (start, end)
    }
}

private struct ClockTime {
    enum Half {
        case am
        case pm
    }

    let hour: Int
    let minute: Int
    let half: Half?
    /// False for "3", which can be in either half of the day. True for "3pm", "03:00" and "15:00".
    let isExact: Bool

    init?(_ words: String) {
        if words == "noon" {
            (hour, minute, half, isExact) = (12, 0, .pm, true)
            return
        }
        guard let match = words.wholeMatch(of: /(\d{1,2})(?:([:.])(\d\d))? ?(am|pm)?/), let hour = Int(match.1),
            let minute = Int(match.3 ?? "0"), hour < 24, minute < 60, match.4 == nil || (1...12).contains(hour),
            // "7.30" looks like a version number.
            match.2 != "." || match.1.count == 2 || match.4 != nil
        else { return nil }
        self.hour = hour
        self.minute = minute
        half = match.4.map { $0 == "am" ? .am : .pm }
        isExact = half != nil || match.1.hasPrefix("0") || hour > 12
    }

    /// Without am or pm, an hour from 1 to 7 is in the afternoon.
    var defaultMinutesSinceMidnight: Int {
        if let half { return minutes(in: half) }
        return !isExact && (1...7).contains(hour) ? minutes(in: .pm) : hour * 60 + minute
    }

    func minutes(in half: Half) -> Int { (hour % 12 + (half == .pm ? 12 : 0)) * 60 + minute }
}

// MARK: - Words

extension DateResolver {
    /// Counted from Monday, which starts the week.
    static let weekdays = [
        "monday": 0, "mon": 0, "tuesday": 1, "tues": 1, "tue": 1, "wednesday": 2, "wed": 2, "thursday": 3,
        "thurs": 3, "thur": 3, "thu": 3, "friday": 4, "fri": 4, "saturday": 5, "sat": 5, "sunday": 6, "sun": 6,
    ]

    static let months = [
        "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4, "may": 5,
        "june": 6, "jun": 6, "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sept": 9, "sep": 9,
        "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
    ]

    /// Each means a place, not a fixed offset, so "pst" in July is Los Angeles summer time.
    /// Leave out English words, such as "art", "eat" and "wit", or they would vanish from titles.
    static let abbreviations = [
        "utc": "GMT", "gmt": "GMT", "pst": "America/Los_Angeles", "pdt": "America/Los_Angeles",
        "mst": "America/Denver", "mdt": "America/Denver", "cst": "America/Chicago", "cdt": "America/Chicago",
        "est": "America/New_York", "edt": "America/New_York", "bst": "Europe/London", "cet": "Europe/Paris",
        "cest": "Europe/Paris", "ist": "Asia/Kolkata", "sgt": "Asia/Singapore", "hkt": "Asia/Hong_Kong",
        "jst": "Asia/Tokyo", "kst": "Asia/Seoul", "aest": "Australia/Sydney", "aedt": "Australia/Sydney",
        "wib": "Asia/Jakarta", "wita": "Asia/Makassar",
    ]

    /// Such as "new york" for America/New_York.
    static let cities = Dictionary(
        TimeZone.knownTimeZoneIdentifiers.map { identifier in
            let city = identifier.split(separator: "/").last ?? ""
            return (city.replacingOccurrences(of: "_", with: " ").lowercased(), identifier)
        }, uniquingKeysWith: { first, _ in first })

    private static func timeZone(_ words: String) -> TimeZone? {
        let name = words.hasSuffix(" time") ? String(words.dropLast(5)) : words
        return (abbreviations[name] ?? cities[name]).flatMap(TimeZone.init(identifier:))
    }
}
