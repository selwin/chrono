import Foundation

/// What the form edits. Day and time are separate because either can be missing.
struct EventDraft: Equatable, Sendable {
    enum Length: Equatable, Sendable {
        case minutes(Int)
        /// In minutes since midnight. The end passes 1440 when it is on the next day.
        case range(start: Int, end: Int)
    }

    let id = UUID()
    var title = ""
    /// As typed, so an unfinished address isn't lost.
    var guestText = ""
    /// Year, month and day.
    var day: DateComponents?
    /// Hour and minute.
    var time: DateComponents?
    var length = Length.minutes(30)
    var timeZone = TimeZone.current

    /// Google allows only lowercase letters up to v, and digits.
    var eventID: String { id.uuidString.lowercased().replacingOccurrences(of: "-", with: "") }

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
        return calendar.date(
            from: DateComponents(
                year: day.year, month: day.month, day: day.day, hour: time.hour, minute: time.minute))
    }

    /// Setting this replaces a range.
    var minutes: Int {
        get {
            switch length {
            case .minutes(let minutes): minutes
            case .range(let start, let end): minutes(from: start, to: end)
            }
        }
        set { length = .minutes(newValue) }
    }

    /// The end is a time on the clock, so a clock change in between makes the event shorter or longer.
    private func minutes(from start: Int, to end: Int) -> Int {
        guard let day, let time, time == DateComponents(hour: start / 60, minute: start % 60),
            let startDate = self.start,
            let endDate = calendar.date(
                from: DateComponents(
                    year: day.year, month: day.month, day: day.day.map { $0 + end / 1440 }, hour: end % 1440 / 60,
                    minute: end % 60)),
            // A start in the skipped hour is moved, possibly past the end. The form refuses it anyway.
            endDate > startDate
        else { return end - start }
        return Int(endDate.timeIntervalSince(startDate) / 60)
    }

    var end: Date? { start?.addingTimeInterval(TimeInterval(minutes * 60)) }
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
        case skippedTime
        case startsInPast
    }

    /// Empty when the meeting can be created.
    func errors(now: Date = .now) -> Set<Error> {
        var errors: Set<Error> = []
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors.insert(.missingTitle) }
        if !invalidGuests.isEmpty { errors.insert(.invalidGuests) }
        if day == nil { errors.insert(.missingDay) }
        if time == nil { errors.insert(.missingTime) }
        if let start {
            // When clocks go forward, Calendar moves a time in the skipped hour instead of refusing it.
            let actual = calendar.dateComponents([.hour, .minute], from: start)
            if (actual.hour, actual.minute) != (time?.hour, time?.minute) { errors.insert(.skippedTime) }
            if start < now { errors.insert(.startsInPast) }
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
