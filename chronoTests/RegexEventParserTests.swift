import Foundation
import Testing

struct RegexEventParserTests {
    private func parse(_ title: String) async throws -> EventParts { try await RegexEventParser().findParts(in: title) }

    @Test(arguments: [
        (
            "Sync with budi@example.com next thursday at 14:00",
            EventParts(day: "next thursday", time: "14:00")
        ),
        (
            "Design crit 5 jan 2pm singapore time dina@example.com",
            EventParts(
                day: "5 jan", time: "2pm",
                timeZone: "singapore time")
        ),
        (
            "Project review monday 10:30 for 45 min with a@x.com and b@y.org",
            EventParts(
                day: "monday", time: "10:30",
                duration: "45 min")
        ),
        (
            "demo for acme jan 12 at 9:15 PST kim@acme.com",
            EventParts(day: "jan 12", time: "9:15", timeZone: "PST")
        ),
        (
            "tomorrow 10 to 11 vendor call, Budi <budi@example.com>",
            EventParts(day: "tomorrow", time: "10 to 11")
        ),
        (
            "1:1 with sam@example.com friday 3",
            EventParts(day: "friday", time: "3")
        ),
        ("board prep on the 15th at 4", EventParts(day: "the 15th", time: "4")),
        ("sync in 3 days at noon", EventParts(day: "in 3 days", time: "noon")),
        ("lunch with Budi", EventParts()),
    ])
    func findsEachPart(title: String, expected: EventParts) async throws {
        #expect(try await parse(title) == expected)
    }

    @Test(arguments: [
        ("friday 3 pst", "3", "pst"),
        ("friday 3 singapore time", "3", "singapore time"),
        ("friday 3 people", nil, nil),
        ("friday 3 art review", nil, nil),
        ("Sprint 12 friday", nil, nil),
        ("1-1 with sam friday 3", "3", nil),
        ("1 to 1 with sam 3pm", "3pm", nil),
        ("3pm-3pm", nil, nil),
        ("3pm to 3pm", nil, nil),
        ("sync 3pm - 3pm", nil, nil),
        ("sync at 3-3pm", nil, nil),
        ("sync 3pm – 15:00", nil, nil),
        ("1-1 with sam 3pm - 4pm", "3pm - 4pm", nil),
        ("3am-3pm", "3am-3pm", nil),
        ("9am pst", "9am", "pst"),
        ("3pm art review", "3pm", nil),
        ("lunch in paris 3pm", "3pm", nil),
        ("release 7.30", nil, nil),
        ("sync 07.30", "07.30", nil),
        ("sync 7.30pm", "7.30pm", nil),
        ("sync 10.00-11.00", "10.00-11.00", nil),
        ("call 13pm", nil, nil),
        ("release 7.30 at 9am", "9am", nil),
        ("versions 2.10 to 2.20", nil, nil),
        ("review PR 45 - 9am", "9am", nil),
        ("review 30-40 pages at 9am", "9am", nil),
        ("sync 3pm - 30 people", "3pm", nil),
        ("sync 3pm - 1-1 with sam", "3pm", nil),
        ("sync 10:30-45", nil, nil),
        ("good afternoon 3pm", "3pm", nil),
        ("Lunch from noon to 1pm Singapore time", "noon to 1pm", "Singapore time"),
        ("friday 2-3 people", nil, nil),
        ("lunch at 10 to 11 people", nil, nil),
        ("10-11 interviews", "10-11", nil),
        ("Review Friday at 9 for a 2-3-hour workshop", "9", nil),
        ("4-5-person dinner friday at 7", "7", nil),
        ("offsite 5-7 jan 8 o’clock", "8 o’clock", nil),
    ])
    func findsATimeOnlyWhereItIsClear(
        title: String, time: Substring?, timeZone: Substring?
    ) async throws {
        let parts = try await parse(title)
        #expect(parts.time == time)
        #expect(parts.timeZone == timeZone)
    }

    private static let separators = ["-", " - ", "–", " – ", " to ", " until ", " till "]

    @Test(
        arguments: separators, [("3pm", "4PM"), ("9", "10:30"), ("10.00", "11.00"), ("noon", "1pm"), ("9am", "noon")])
    func findsAWholeRange(separator: String, ends: (String, String)) async throws {
        let range = ends.0 + separator + ends.1
        let parts = try await parse("sync \(range) friday")
        #expect(parts == EventParts(day: "friday", time: range[...]))
        #expect(DateResolver.isTime(range))
    }

    /// Reading only the valid end would give the wrong start or length.
    @Test(
        arguments: separators,
        [
            ("25:00", "9am"), ("9am", "25:00"), ("9:60", "10:00"), ("13pm", "3pm"), ("3pm", "13pm"),
            ("7.30", "8.30pm"), ("noon", "12pm"), ("noon", "noon"), ("3", "3pm"), ("midnight", "1am"),
            ("noon", "midnight"),
        ])
    func ignoresAWholeRefusedRange(separator: String, ends: (String, String)) async throws {
        let title = "sync " + ends.0 + separator + ends.1
        #expect(try await parse(title) == EventParts())
    }

    @Test(arguments: [
        ("monthly review tomorrow", "tomorrow", nil),
        ("may planning friday", "friday", nil),
        ("planning in may 45 min", nil, "45 min"),
        ("sync may 5 1h", "may 5", "1h"),
        ("sync 12:30 jan 5", "jan 5", nil),
        ("sync in 2 hours", nil, nil),
        ("sync friday 1h30m", "friday", "1h30m"),
        ("sync 0 min at 9am", nil, nil),
        ("0 min prep 45 min", nil, "45 min"),
        ("release v15 jan", nil, nil),
        ("review for 2-3 hours friday", "friday", nil),
        ("offsite 5th–7th jan 2028", "5th–7th jan 2028", nil),
        ("offsite 5 to 7 jan 2pm", "5 to 7 jan", nil),
        ("offsite 5-7 jan 10-11", "5-7 jan", nil),
        ("offsite 5-7 jan 8 o'clock", "5-7 jan", nil),
        ("planning in may 8 o'clock", nil, nil),
        ("sync 3-4 jan 5", "jan 5", nil),
        ("Sprint 3 - 5 jan", "5 jan", nil),
    ])
    func findsDaysAndDurationsAsWholeWords(
        title: String, day: Substring?, duration: Substring?
    ) async throws {
        let parts = try await parse(title)
        #expect(parts.day == day)
        #expect(parts.duration == duration)
    }

    /// The check shared by all parsers.
    @Test func partOfAWordDoesNotCountAsTyped() {
        let parts = EventParts(day: "mon", time: "9AM", duration: "1h", timeZone: "est")
        #expect(parts.locatingFields(in: "monthly test of version19am 1h30m") == EventParts())
        #expect(
            parts.locatingFields(in: "monthly version19am, Mon 9am (1h) est")
                == EventParts(day: "Mon", time: "9am", duration: "1h", timeZone: "est"))
    }

    @Test(arguments: [
        ("Sync tomorrow@9am", "tomorrow", "9am"), ("Sync Friday@14:00", "Friday", "14:00"),
        ("Sync Friday@14.00", "Friday", "14.00"), ("Sync tomorrow@7.30pm", "tomorrow", "7.30pm"),
        ("friday 3 sam@example.com", "friday", "3"),
    ])
    func onlyAnEmailAddressIsSkipped(title: String, day: Substring, time: Substring) async throws {
        #expect(try await parse(title) == EventParts(day: day, time: time))
    }

    @Test(arguments: ["mon@example.com", "<9am@example.com>", "sam@sun.example", "may.5@example.com,"])
    func ignoresWordsInsideAddresses(address: String) async throws {
        #expect(try await parse("sync \(address) friday 3pm") == EventParts(day: "friday", time: "3pm"))
    }
}
