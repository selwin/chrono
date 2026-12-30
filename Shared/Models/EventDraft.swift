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
    /// What the user typed to describe the meeting. Fills in the title, day, time, length and time zone. Never sent to
    /// Google.
    var prompt = ""
    /// What guests see. Change it with `setManualTitle` or `setPromptTitle`, which decide who wins.
    var title = ""
    /// Whether the title is the user's own, so the prompt must not change it. A blank one isn't.
    private(set) var hasManualTitle = false
    /// Kept while there is a manual title, in case the user clears that.
    private var promptTitle = ""
    /// The addresses to invite, each once, in the order they were added.
    private(set) var guests: [String] = []
    /// What is typed in the guest field and not added yet.
    var guestText = "" {
        // Text fields also write back unchanged text, which isn't an edit.
        didSet { if guestText != oldValue { hasRejectedGuest = false } }
    }
    /// Whether the text in the guest field was refused. Any edit makes it a new attempt.
    private(set) var hasRejectedGuest = false
    /// Year, month and day. Use `moveStart` to keep the event's length.
    var day: DateComponents?
    /// Hour and minute. Use `moveStart` to keep the event's length.
    var time: DateComponents?
    var length = Length.minutes(60)
    /// Whether the user picked the end, so the prompt no longer decides the length until it says a new one.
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

    mutating func setPromptTitle(_ title: String) {
        promptTitle = title
        restoreTitleIfCleared()
    }

    /// Call this when the user leaves the title, not as they clear it, or they couldn't type another one.
    mutating func restoreTitleIfCleared() {
        if !hasManualTitle { title = promptTitle }
    }

    /// As sent to Google.
    var trimmedTitle: String { Self.trimmed(title) }

    private static func isBlank(_ text: String) -> Bool { trimmed(text).isEmpty }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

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
    /// The name or address being typed, to match against possible guests.
    var typedGuest: String { Self.trimmed(guestText) }

    /// Does nothing if this isn't an email address, or is already a guest.
    mutating func addGuest(_ email: String) {
        guard Self.isEmail(email), !guests.contains(where: { $0.caseInsensitiveCompare(email) == .orderedSame })
        else { return }
        guests.append(email)
    }

    /// Adds a suggested guest instead of what was being typed.
    mutating func pickGuest(_ email: String) {
        addGuest(email)
        guestText = ""
    }

    mutating func removeGuest(_ guest: String) {
        guests.removeAll { $0 == guest }
    }

    /// Adds the addresses in the field, and leaves the rest there to be fixed.
    mutating func addTypedGuests() {
        let typed = Self.guests(in: guestText)
        for email in typed { addGuest(email) }
        guestText = typed.filter { !Self.isEmail($0) }.joined(separator: ", ")
        hasRejectedGuest = !guestText.isEmpty
    }

    /// Adds them once the text goes on after a guest: with a separator, or a space after a full address.
    mutating func addFinishedGuests(since oldText: String) {
        // Rejected guests keep a comma between them, and correcting one mustn't add it halfway.
        let hasNewSeparator =
            guestText.count(where: Self.separatesGuests) > oldText.count(where: Self.separatesGuests)
        let words = guestText.split(omittingEmptySubsequences: false, whereSeparator: \.isWhitespace)
        if hasNewSeparator || words.dropLast().contains(where: { Self.address(in: $0) != nil }) { addTypedGuests() }
    }

    /// Understands `Name <address>`, and keeps only the address.
    private static func guests(in text: String) -> [String] {
        // A quoted name can contain a comma, as in "Hartono, Budi" <budi@example.com>.
        let text = text.replacing(/"[^"]*"\s*(?=<)/, with: "")
        return text.split(whereSeparator: separatesGuests).flatMap { part in
            var guests: [String] = []
            var words: [Substring] = []
            for word in part.split(whereSeparator: \.isWhitespace) {
                guard let address = address(in: word) else {
                    words.append(word)
                    continue
                }
                // Only an address in brackets says that the words before it are its name.
                if !word.hasPrefix("<"), !words.isEmpty { guests.append(words.joined(separator: " ")) }
                guests.append(address)
                words = []
            }
            return words.isEmpty ? guests : guests + [words.joined(separator: " ")]
        }
    }

    private static func address(in word: Substring) -> String? {
        let address = word.hasPrefix("<") && word.hasSuffix(">") ? word.dropFirst().dropLast() : word
        return isEmail(String(address)) ? String(address) : nil
    }

    private static func separatesGuests(_ character: Character) -> Bool {
        character == "," || character == ";" || character.isNewline
    }
}

extension EventDraft {
    enum Error: Swift.Error {
        case missingTitle
        /// What is in the guest field was refused.
        case invalidGuests
        /// Something is in the guest field that wasn't added yet.
        case unfinishedGuest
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
        if !typedGuest.isEmpty { errors.insert(hasRejectedGuest ? .invalidGuests : .unfinishedGuest) }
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

    static func isEmail(_ text: String) -> Bool {
        text.wholeMatch(of: /[A-Za-z0-9_%+'\-]+(\.[A-Za-z0-9_%+'\-]+)*@[A-Za-z0-9\-]+(\.[A-Za-z0-9\-]+)+/) != nil
    }
}
