import Foundation
import Testing

struct GoogleHolidayAPITests {
    private func parse(_ lines: String...) throws -> [ProviderHoliday] {
        try GoogleHolidayAPI.parse(Data(lines.joined(separator: "\r\n").utf8))
    }

    @Test func readsPublicHolidaysAndLeavesOutObservances() throws {
        let holidays = try parse(
            "BEGIN:VCALENDAR", "X-WR-CALNAME:Holidays in United Kingdom",
            "BEGIN:VEVENT", "DTSTART;VALUE=DATE:20271031", "DTEND;VALUE=DATE:20271101", "UID:halloween",
            #"DESCRIPTION:Observance\nTo hide observances\, go to Google Calendar Setting"#,
            " s > Holidays in United Kingdom", "SUMMARY:Halloween", "END:VEVENT",
            "BEGIN:VEVENT", "DTSTART;VALUE=DATE:20271231", "DTEND;VALUE=DATE:20280102", "UID:new-year",
            #"DESCRIPTION:Public holiday in England\, Wal"#, #" es\nDate: may change"#, "SUMMARY:New Year",
            "END:VEVENT",
            "END:VCALENDAR", "")
        // One for each day.
        #expect(
            holidays
                == ["2027-12-31", "2028-01-01"].map {
                    ProviderHoliday(
                        id: "new-year \($0)", title: "New Year", date: $0,
                        notes: "Public holiday in England, Wales\nDate: may change")
                })
    }

    private func event(start: String = "20270501", end: String = "20270502", title: String = "May Day") -> String {
        [
            "BEGIN:VEVENT", "DTSTART;VALUE=DATE:\(start)", "DTEND;VALUE=DATE:\(end)", "UID:1",
            "DESCRIPTION:Public holiday", "SUMMARY:\(title)", "END:VEVENT",
        ].joined(separator: "\r\n")
    }

    @Test func aFoldedLineLosesOnlyTheFirstSpaceOrTab() throws {
        func title(_ folded: String) throws -> String? {
            try parse("BEGIN:VCALENDAR", event(title: folded), "END:VCALENDAR").first?.title
        }
        #expect(try title("Fi\r\n\trst") == "First")
        #expect(try title("May\r\n  Day") == "May Day")
    }

    @Test func refusesAFileItCannotReadInFull() {
        #expect(throws: URLError.self) { try parse("<html>Error</html>") }
        // Cut short.
        #expect(throws: URLError.self) { try parse("BEGIN:VCALENDAR", event()) }
        // An event that doesn't end, before another and at the end of the file, and one that doesn't begin.
        #expect(throws: URLError.self) {
            try parse("BEGIN:VCALENDAR", "BEGIN:VEVENT", "UID:2", event(), "END:VCALENDAR")
        }
        #expect(throws: URLError.self) {
            try parse("BEGIN:VCALENDAR", event(), "BEGIN:VEVENT", "UID:2", "END:VCALENDAR")
        }
        #expect(throws: URLError.self) { try parse("BEGIN:VCALENDAR", event(), "END:VEVENT", "END:VCALENDAR") }
    }

    @Test(arguments: [("20270501", "20270501"), ("20270230", "20270303"), ("20270501T090000Z", "20270502"), ("", "")])
    func refusesImpossibleDays(start: String, end: String) {
        #expect(throws: URLError.self) {
            try parse("BEGIN:VCALENDAR", event(start: start, end: end), "END:VCALENDAR")
        }
    }
}
