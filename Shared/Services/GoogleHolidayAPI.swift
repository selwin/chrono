import Foundation

/// Google's public holiday calendars, which need no sign-in.
struct GoogleHolidayAPI: PublicHolidayAPI {
    var session = URLSession.shared

    /// From about five years ago to five years ahead.
    func listHolidays(in country: Country) async throws -> [ProviderHoliday] {
        guard let url = Self.calendarURL(for: country) else { throw URLError(.badURL) }
        let holidays = try Self.parse(await session.file(at: url))
        // Keep saved holidays if the feed contains no recognized public holidays.
        guard !holidays.isEmpty else { throw URLError(.cannotParseResponse) }
        return holidays
    }

    /// Always in English, because `parse` reads the description. Calendars with ".official" leave out observances, which
    /// makes them smaller.
    private static func calendarURL(for country: Country) -> URL? {
        URL(
            string: "https://calendar.google.com/calendar/ical/en.\(country.googleCalendarName).official"
                + "%23holiday%40group.v.calendar.google.com/public/basic.ics")
    }
}

/// Reads the iCalendar format, but only the parts that Google's holiday calendars use.
extension GoogleHolidayAPI {
    /// Throws unless the whole file can be read, because the result replaces the saved holidays.
    static func parse(_ file: Data) throws -> [ProviderHoliday] {
        guard let text = String(data: file, encoding: .utf8) else { throw URLError(.cannotParseResponse) }
        let lines = unfoldedLines(text)
        // Without the last line, the download was cut short.
        guard lines.first == "BEGIN:VCALENDAR", lines.last == "END:VCALENDAR" else {
            throw URLError(.cannotParseResponse)
        }
        var holidays: [ProviderHoliday] = []
        // Nil outside an event.
        var fields: [Substring: String]?
        for line in lines {
            if line == "BEGIN:VEVENT" {
                guard fields == nil else { throw URLError(.cannotParseResponse) }
                fields = [:]
            } else if line == "END:VEVENT" {
                guard let event = fields else { throw URLError(.cannotParseResponse) }
                fields = nil
                // The others are observances, such as Halloween.
                guard event["DESCRIPTION"]?.hasPrefix("Public holiday") == true else { continue }
                guard let days = Self.holidays(event) else { throw URLError(.cannotParseResponse) }
                holidays += days
            } else if let colon = line.firstIndex(of: ":") {
                // The name can have parameters, as in "DTSTART;VALUE=DATE:20270101".
                let name = line[..<colon].prefix { $0 != ";" }
                fields?[name] = unescape(line[line.index(after: colon)...])
            }
        }
        guard fields == nil else { throw URLError(.cannotParseResponse) }
        return holidays
    }

    /// One for each day. Google has only listed single days so far, but the format allows longer events.
    private static func holidays(_ fields: [Substring: String]) -> [ProviderHoliday]? {
        guard let id = fields["UID"], let title = fields["SUMMARY"], let notes = fields["DESCRIPTION"],
            let firstDay = fields["DTSTART"].flatMap(day),
            // The day after the last one.
            let end = fields["DTEND"].flatMap(day), end > firstDay
        else { return nil }
        return sequence(first: firstDay) { PlainDay.adding(1, to: $0) }.prefix { $0 < end }
            .map { ProviderHoliday(id: "\(id) \($0)", title: title, date: $0, notes: notes) }
    }

    /// A long line continues on the next one, after a space or tab.
    private static func unfoldedLines(_ text: String) -> [String] {
        var lines: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            // Compares scalars, because an accent after the space would make both one character.
            if let first = line.unicodeScalars.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1].unicodeScalars += line.unicodeScalars.dropFirst()
            } else {
                lines.append(String(line))
            }
        }
        return lines
    }

    private static func unescape(_ value: Substring) -> String {
        String(value.replacing(/\\(.)/) { $0.output.1.lowercased() == "n" ? "\n" : $0.output.1 })
    }

    /// Turns "20270101" into "2027-01-01". Nil for anything else, such as 30 February.
    private static func day(_ value: String) -> String? {
        let style = Date.ISO8601FormatStyle(dateSeparator: .omitted, timeZone: .gmt).year().month().day()
        // Reading is lenient: 30 February becomes 2 March.
        guard let date = try? Date(value, strategy: style), date.formatted(style) == value else { return nil }
        return PlainDay.text(for: date, in: .gmt)
    }
}
