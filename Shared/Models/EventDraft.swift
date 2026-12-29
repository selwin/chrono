import Foundation

/// What the form edits. Day and time are separate because either can be missing.
struct EventDraft: Equatable, Sendable {
    enum Length: Equatable, Sendable {
        case minutes(Int)
        /// Typed. In minutes since midnight of the start day, so the end passes 1440 when it is on the next day.
        case range(start: Int, end: Int)
        /// Picked in the form. Can be before the start while the user is still choosing.
        case until(day: DateComponents, time: DateComponents)
    }

    let id = UUID()
    /// Fills in the title, day, time, length and time zone. Never sent to Google.
    var sentence = ""
    /// What guests see. Change it with `setManualTitle` or `setSentenceTitle`, which decide who wins.
    var title = ""
    /// Whether the title is the user's own, so the sentence must not change it. A blank one isn't.
    private(set) var hasManualTitle = false
    /// Kept while there is a manual title, in case the user clears that.
    private var sentenceTitle = ""
    /// As typed, so an unfinished address isn't lost.
    var guestText = ""
    /// Year, month and day. Use `moveStart` to keep the event's length.
    var day: DateComponents?
    /// Hour and minute. Use `moveStart` to keep the event's length.
    var time: DateComponents?
    var length = Length.minutes(60)
    /// Whether the user picked the end, so the sentence no longer decides the length until it says a new one.
    var isEndPicked = false
    var timeZone = TimeZone.current

    /// Google allows only lowercase letters up to v, and digits.
    var eventID: String { id.uuidString.lowercased().replacingOccurrences(of: "-", with: "") }

    mutating func setManualTitle(_ title: String) {
        // Text fields also write back unchanged text, which isn't an edit.
        guard title != self.title else { return }
        self.title = title
        hasManualTitle = !Self.isBlank(title)
    }

    mutating func setSentenceTitle(_ title: String) {
        sentenceTitle = title
        restoreTitleIfCleared()
    }

    /// Call this when the user leaves the title, not as they clear it, or they couldn't type another one.
    mutating func restoreTitleIfCleared() {
        if !hasManualTitle { title = sentenceTitle }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Each address once, even if it was typed twice.
    var guests: [String] { Self.guests(in: guestText[...]) }

    private static func guests(in text: Substring) -> [String] {
        var seen: Set<String> = []
        return text.split(whereSeparator: separatesGuests)
            .map(String.init)
            .filter { seen.insert($0.lowercased()).inserted }
    }

    /// The name or address being typed, to match against possible guests. Can be a full address.
    var guestPrefix: String {
        guestText[guestPrefixStart...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Follows the last comma, semicolon or finished address. Other spaces can be part of a name.
    private var guestPrefixStart: String.Index {
        var start = guestText.startIndex
        var wordStart = start
        for index in guestText.indices where Self.separatesGuests(guestText[index]) {
            let next = guestText.index(after: index)
            if !guestText[index].isWhitespace || Self.isEmail(String(guestText[wordStart..<index])) { start = next }
            wordStart = next
        }
        return guestText[start...].firstIndex { !$0.isWhitespace } ?? guestText.endIndex
    }

    private static func separatesGuests(_ character: Character) -> Bool {
        character.isWhitespace || character == "," || character == ";"
    }

    /// Google expects days in the Gregorian calendar, whichever one this device uses.
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    var start: Date? {
        guard let day, let time else { return nil }
        return date(day, time)
    }

    /// Moves the end along, so the event lasts as long as before even if the clocks change in between.
    mutating func moveStart(day: DateComponents?, time: DateComponents?) {
        length = elapsedLength
        self.day = day
        self.time = time
    }

    /// The length without its end on the clock. Unchanged if there is no start yet, or if the end isn't after it:
    /// that end stays, so moving the start can fix it.
    var elapsedLength: Length { start != nil && minutes > 0 ? .minutes(minutes) : length }

    /// Zero or less when the end isn't after the start.
    var minutes: Int {
        // The end is a time on the clock, so a clock change in between makes the event shorter or longer.
        let elapsed = start.flatMap { start in
            clockEnd.flatMap(date).map { Int($0.timeIntervalSince(start) / 60) }
        }
        switch length {
        case .minutes(let minutes): return minutes
        case .range(let start, let end):
            // A start in the skipped hour is moved, possibly past the end. The form refuses it anyway.
            return elapsed.flatMap { $0 > 0 ? $0 : nil } ?? end - start
        case .until: return elapsed ?? 0
        }
    }

    /// The end as typed or picked. Nil when it only follows from a length, as it does once a typed range no longer
    /// begins at the start.
    private var clockEnd: (day: DateComponents, time: DateComponents)? {
        guard let day, let time else { return nil }
        switch length {
        case .minutes: return nil
        case .range(let start, let end):
            guard time.minutesSinceMidnight == start else { return nil }
            let endDay = DateComponents(year: day.year, month: day.month, day: day.day.map { $0 + end / 1440 })
            // Midnight can be skipped by a clock change, which could give another day.
            return date(endDay, DateComponents(hour: 12, minute: 0)).map {
                (dayComponents($0), DateComponents(hour: end % 1440 / 60, minute: end % 60))
            }
        case .until(let endDay, let endTime): return (endDay, endTime)
        }
    }

    private func date(_ day: DateComponents, _ time: DateComponents) -> Date? {
        calendar.date(
            from: DateComponents(
                year: day.year, month: day.month, day: day.day, hour: time.hour, minute: time.minute))
    }

    private func dayComponents(_ date: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day], from: date)
    }

    var end: Date? { start?.addingTimeInterval(TimeInterval(minutes * 60)) }

    /// Year, month and day. Nil until there is a start, and setting it does nothing before that.
    var endDay: DateComponents? {
        // Not from `end`, because Calendar moves a time in the skipped hour, and the form shows what was chosen.
        get { clockEnd?.day ?? end.map(dayComponents) }
        set { pickEnd(day: newValue, time: endTime) }
    }

    /// Hour and minute. Nil until there is a start, and setting it does nothing before that.
    var endTime: DateComponents? {
        get { clockEnd?.time ?? end.map { calendar.dateComponents([.hour, .minute], from: $0) } }
        set { pickEnd(day: endDay, time: newValue) }
    }

    private mutating func pickEnd(day: DateComponents?, time: DateComponents?) {
        guard start != nil, let day, let time else { return }
        length = .until(day: day, time: time)
        isEndPicked = true
    }

    /// The usual end times on the end day that are after the start, with the event's length for each.
    var endTimeChoices: [(time: DateComponents, minutes: Int)] {
        guard let start, let endDay else { return [] }
        let calendar = calendar
        return DateComponents.quarterHours.compactMap { time in
            guard let end = date(endDay, time), end > start, calendar.shows(time, at: end) else { return nil }
            return (time, Int(end.timeIntervalSince(start) / 60))
        }
    }

    /// When clocks go forward, Calendar moves a time in the skipped hour instead of refusing it.
    fileprivate var isStartSkipped: Bool {
        guard let start, let time else { return false }
        return !calendar.shows(time, at: start)
    }

    /// An end that only follows from a length always exists.
    fileprivate var isEndSkipped: Bool {
        guard let clockEnd, let end = date(clockEnd.day, clockEnd.time) else { return false }
        return !calendar.shows(clockEnd.time, at: end)
    }
}

extension DateComponents {
    /// Every 15 minutes of a day, as hour and minute.
    static let quarterHours = (0..<96).map { DateComponents(hour: $0 / 4, minute: $0 % 4 * 15) }

    fileprivate var minutesSinceMidnight: Int { (hour ?? 0) * 60 + (minute ?? 0) }
}

extension Calendar {
    fileprivate func shows(_ time: DateComponents, at date: Date) -> Bool {
        let actual = dateComponents([.hour, .minute], from: date)
        return (actual.hour, actual.minute) == (time.hour, time.minute)
    }
}

extension EventDraft {
    struct GuestSuggestion: Equatable {
        let email: String
        /// Nil for a past guest, because chrono saves only their email.
        var name: String?
        /// Only these can be removed from chrono.
        let isPastGuest: Bool
    }

    /// Up to five guests to offer. Past guests, already matched to `guestPrefix`, come before `people`, who are
    /// matched here. The preferred account's past guests come first, and each group keeps the order it is given.
    func guestSuggestions(
        newestFirst: [Contact], preferredAccountKey: String?, people: [AddressBook.Person]
    ) -> [GuestSuggestion] {
        let preferred = newestFirst.filter { $0.account?.key == preferredAccountKey }
        let others = newestFirst.filter { $0.account?.key != preferredAccountKey }
        let pastGuests = (preferred + others).map { GuestSuggestion(email: $0.email, isPastGuest: true) }
        let typed = guestPrefix
        let matchingPeople = people.filter { $0.matches(typed) }.map {
            GuestSuggestion(email: $0.email, name: $0.name.isEmpty ? nil : $0.name, isPastGuest: false)
        }
        // Includes `guestPrefix`, so an address typed in full isn't suggested.
        var seen = Set(guests.map { $0.lowercased() })
        return Array((pastGuests + matchingPeople).filter { seen.insert($0.email).inserted }.prefix(5))
    }

    /// The guest text once `email` replaces `guestPrefix`, ready for another one.
    func guestText(completedWith email: String) -> String {
        "\(guestText[..<guestPrefixStart])\(email), "
    }
}

extension EventDraft {
    enum Error: Swift.Error {
        case missingTitle
        case invalidGuests
        case missingDay
        case missingTime
        /// Clocks go forward that day and skip the chosen time.
        case missingStart
        case missingEnd
        case startsInPast
        case endsBeforeStart
    }

    /// Empty when the meeting can be created.
    func errors(now: Date = .now) -> Set<Error> {
        var errors: Set<Error> = []
        if Self.isBlank(title) { errors.insert(.missingTitle) }
        if !invalidGuests.isEmpty { errors.insert(.invalidGuests) }
        if day == nil { errors.insert(.missingDay) }
        if time == nil { errors.insert(.missingTime) }
        if let start {
            if isStartSkipped { errors.insert(.missingStart) }
            if isEndSkipped { errors.insert(.missingEnd) }
            if start < now { errors.insert(.startsInPast) }
            if minutes <= 0 { errors.insert(.endsBeforeStart) }
        }
        return errors
    }

    var invalidGuests: [String] { guests.filter { !Self.isEmail($0) } }

    /// Leaves out `guestPrefix`, which may still be unfinished.
    var invalidFinishedGuests: [String] {
        Self.guests(in: guestText[..<guestPrefixStart]).filter { !Self.isEmail($0) }
    }

    static func isEmail(_ text: String) -> Bool {
        text.wholeMatch(of: /[A-Za-z0-9_%+'\-]+(\.[A-Za-z0-9_%+'\-]+)*@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)+/) != nil
    }
}
