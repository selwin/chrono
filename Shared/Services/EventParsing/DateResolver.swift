import Foundation

/// Turns the words a parser found into real values. Words it doesn't understand leave their field empty.
struct DateResolver {
    let now: Date
    /// Where the user is, which decides what "today" means. The event can be in another time zone.
    let localTimeZone: TimeZone

    func resolve(_ parts: EventParts) -> EventDetails {
        var details = EventDetails()
        details.timeZone = parts.timeZone.flatMap { Self.timeZone($0.lowercased()) }
        var partOfDay: PartOfDay?
        if let typedDay = parts.day?.lowercased() {
            var words = typedDay.replacing("tonight", with: "today night")
                .replacing(/this (?=morning|afternoon|evening)/, with: "today ")
            partOfDay = PartOfDay.remove(from: &words)
            details.day = day(words)
        }
        if let time = parts.time.flatMap({ TimeRange($0.lowercased(), in: partOfDay) }) {
            details.time = DateComponents(hour: time.start / 60, minute: time.start % 60)
            if let end = time.end { details.length = .range(start: time.start, end: end) }
        }
        if let minutes = parts.duration.flatMap({ Self.duration($0.lowercased()) }) {
            details.length = .minutes(minutes)
        }
        return details
    }

    /// Lets a parser skip words that would be ignored here.
    static func isTime(_ words: String) -> Bool { TimeRange(words.lowercased()) != nil }
    static func isDuration(_ words: String) -> Bool { duration(words.lowercased()) != nil }

    private static func duration(_ words: String) -> Int? {
        if words == "an hour" { return 60 }
        if words == "an hour and a half" { return 90 }
        if words.hasPrefix("half") { return 30 }
        guard let match = words.wholeMatch(of: /(\d+(?:\.\d+)?)[ -]?(h|m)[a-z]*(?: ?(\d+) ?m[a-z]*)?/),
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
        if ["today", "now"].contains(words) { return day(after: 0) }
        if ["tomorrow", "tmrw", "tmr", "tmw"].contains(words) { return day(after: 1) }
        if words.hasSuffix("day after tomorrow") { return day(after: 2) }
        if let match = words.wholeMatch(of: /in (\w+) (day|week)s?/) {
            return Self.days(String(match.1), isWeeks: match.2 == "week").flatMap { day(after: $0) }
        }
        if let match = words.wholeMatch(of: /(\w+) (day|week)s? from (\w+)/) {
            guard let days = Self.days(String(match.1), isWeeks: match.2 == "week") else { return nil }
            return day(String(match.3)).flatMap(Self.calendar.date(from:)).flatMap { day(after: days, from: $0) }
        }
        if let match = words.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d)/) {
            return date(year: Int(match.1), month: Int(match.2), day: Int(match.3))
        }
        if let match = words.wholeMatch(of: /the (\d+)(?:st|nd|rd|th)/) { return date(day: Int(match.1)) }
        if let match = words.wholeMatch(of: /(\d+)(?:st|nd|rd|th)?(?:-|–| to )(\d+)(?:st|nd|rd|th)?( .+)/) {
            // An event has one day, so "5-7 jan" is its first. "30-2 jan" starts in a month that isn't typed.
            guard let first = day("\(match.1)\(match.3)"), let firstDay = first.day, let lastDay = Int(match.2),
                firstDay < lastDay, date(year: first.year, month: first.month, day: lastDay) != nil
            else { return nil }
            return first
        }
        if let match = words.wholeMatch(of: /(\d+)(?:st|nd|rd|th)?(?: of)? ([a-z]+)(?:,? (\d{4}))?/),
            let month = Self.months[String(match.2)]
        {
            return date(year: match.3.flatMap { Int($0) }, month: month, day: Int(match.1))
        }
        if let match = words.wholeMatch(of: /([a-z]+) (\d+)(?:st|nd|rd|th)?(?:,? (\d{4}))?/),
            let month = Self.months[String(match.1)]
        {
            return date(year: match.3.flatMap { Int($0) }, month: month, day: Int(match.2))
        }
        if let match = words.wholeMatch(of: /next week (?:on )?([a-z]+)|([a-z]+),? (?:of )?next week/),
            let weekday = (match.1 ?? match.2).flatMap({ Self.weekdays[String($0)] })
        {
            return next(weekday, inFollowingWeek: true)
        }
        if let match = words.wholeMatch(of: /(next |this )?([a-z]+)/),
            let weekday = Self.weekdays[String(match.2)]
        {
            return next(weekday, inFollowingWeek: match.1 == "next ")
        }
        return nil
    }

    /// Counts from today unless another day is given.
    private func day(after days: Int, from start: Date? = nil) -> DateComponents? {
        (start ?? today).flatMap { Self.calendar.date(byAdding: .day, value: days, to: $0) }.map(Self.components)
    }

    private static func days(_ amount: String, isWeeks: Bool) -> Int? {
        (Int(amount) ?? amounts[amount]).map { $0 * (isWeeks ? 7 : 1) }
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

/// Tells which half of the day "8" is in. Never a time by itself, because calendars disagree on when it starts.
private enum PartOfDay: String {
    case morning
    case afternoon
    case evening
    case night

    /// Takes "evening" off "friday evening", and "in the evening" off "8 in the evening".
    static func remove(from words: inout String) -> PartOfDay? {
        guard let match = words.wholeMatch(of: /(.+?)(?: in the| at)? (morning|afternoon|evening|night)/) else {
            return nil
        }
        let part = PartOfDay(rawValue: String(match.2))
        words = String(match.1)
        return part
    }
}

/// Minutes since midnight. The end passes 1440 when it is on the next day.
private struct TimeRange {
    let start: Int
    let end: Int?

    /// `partOfDay` comes from the day, such as "friday evening". The time's own words win.
    init?(_ words: String, in partOfDay: PartOfDay? = nil) {
        var words = words.replacing(/([ap])\.m\.?/) { "\($0.1)m" }
        let partOfDay = PartOfDay.remove(from: &words) ?? partOfDay
        if let time = ClockTime(words) {
            guard let start = time.minutes(in: partOfDay) else { return nil }
            (self.start, end) = (start, nil)
            return
        }
        guard let match = words.wholeMatch(of: /(.+?) ?(?:-|–|to|until|till|through|and) ?(.+)/),
            let first = ClockTime(String(match.1)),
            let last = ClockTime(String(match.2)),
            var start = last.half == nil ? first.minutes(in: partOfDay) : first.defaultMinutesSinceMidnight
        else { return nil }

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
        guard let match = words.wholeMatch(of: /(\d{1,2})(?:([:.])(\d\d))? ?(am|pm|o['’]clock)?/),
            let hour = Int(match.1),
            let minute = Int(match.3 ?? "0"), hour < 24, minute < 60, match.4 == nil || (1...12).contains(hour),
            // "7.30" looks like a version number.
            match.2 != "." || match.1.count == 2 || match.4 != nil
        else { return nil }
        self.hour = hour
        self.minute = minute
        half = match.4 == "am" ? .am : match.4 == "pm" ? .pm : nil
        isExact = half != nil || match.1.hasPrefix("0") || hour > 12
    }

    /// Without am or pm, an hour from 1 to 7 is in the afternoon.
    var defaultMinutesSinceMidnight: Int {
        if let half { return minutes(in: half) }
        return !isExact && (1...7).contains(hour) ? minutes(in: .pm) : hour * 60 + minute
    }

    /// Nil if the hour isn't in that part of the day, such as 12 at night, where noon would be wrong.
    func minutes(in partOfDay: PartOfDay?) -> Int? {
        guard !isExact, let partOfDay else { return defaultMinutesSinceMidnight }
        switch partOfDay {
        case .morning: return hour == 12 ? defaultMinutesSinceMidnight : minutes(in: Half.am)
        case .afternoon: return hour == 12 || hour < 8 ? minutes(in: Half.pm) : nil
        case .evening, .night: return (5...11).contains(hour) ? minutes(in: Half.pm) : nil
        }
    }

    func minutes(in half: Half) -> Int { (hour % 12 + (half == .pm ? 12 : 0)) * 60 + minute }
}

// MARK: - Words

extension DateResolver {
    /// Counted from Monday, which starts the week.
    static let weekdays = [
        "monday": 0, "mon": 0, "tuesday": 1, "tues": 1, "tue": 1, "wednesday": 2, "wed": 2, "weds": 2, "thursday": 3,
        "thurs": 3, "thur": 3, "thu": 3, "friday": 4, "fri": 4, "saturday": 5, "sat": 5, "sunday": 6, "sun": 6,
    ]

    /// Before "week" or "days from".
    static let amounts = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4]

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
