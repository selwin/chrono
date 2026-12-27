import Foundation
import Testing

struct RegexEventParserTests {
    private func parse(_ line: String) async throws -> EventParts { try await RegexEventParser().parse(line) }

    @Test(arguments: [
        (
            "Sync with budi@example.com next thursday at 14:00",
            EventParts(title: "Sync", guests: ["budi@example.com"], day: "next thursday", time: "14:00")
        ),
        (
            "Design crit 5 jan 2pm singapore time dina@example.com",
            EventParts(
                title: "Design crit", guests: ["dina@example.com"], day: "5 jan", time: "2pm",
                timeZone: "singapore time")
        ),
        (
            "Project review monday 10:30 for 45 min with a@x.com and b@y.org",
            EventParts(
                title: "Project review", guests: ["a@x.com", "b@y.org"], day: "monday", time: "10:30",
                duration: "45 min")
        ),
        (
            "demo for acme jan 12 at 9:15 PST kim@acme.com",
            EventParts(title: "demo for acme", guests: ["kim@acme.com"], day: "jan 12", time: "9:15", timeZone: "PST")
        ),
        (
            "tomorrow 10 to 11 vendor call, Budi <budi@example.com>",
            EventParts(title: "vendor call, Budi", guests: ["budi@example.com"], day: "tomorrow", time: "10 to 11")
        ),
        (
            "1:1 with sam@example.com friday 3",
            EventParts(title: "1:1", guests: ["sam@example.com"], day: "friday", time: "3")
        ),
        ("board prep on the 15th at 4", EventParts(title: "board prep", day: "the 15th", time: "4")),
        ("sync in 3 days at noon", EventParts(title: "sync", day: "in 3 days", time: "noon")),
        ("lunch with Budi", EventParts(title: "lunch with Budi")),
    ])
    func findsEachPart(line: String, expected: EventParts) async throws {
        #expect(try await parse(line) == expected)
    }

    @Test(arguments: [
        ("friday 3 pst", "3", "pst", ""),
        ("friday 3 singapore time", "3", "singapore time", ""),
        ("friday 3 people", nil, nil, "3 people"),
        ("friday 3 art review", nil, nil, "3 art review"),
        ("Sprint 12 friday", nil, nil, "Sprint 12"),
        ("1-1 with sam friday 3", "3", nil, "1-1 with sam"),
        ("1 to 1 with sam 3pm", "3pm", nil, "1 to 1 with sam"),
        ("3pm-3pm", nil, nil, "3pm-3pm"),
        ("3pm to 3pm", nil, nil, "3pm to 3pm"),
        ("sync 3pm - 3pm", nil, nil, "sync 3pm - 3pm"),
        ("sync at 3-3pm", nil, nil, "sync at 3-3pm"),
        ("sync 3pm – 15:00", nil, nil, "sync 3pm – 15:00"),
        ("1-1 with sam 3pm - 4pm", "3pm - 4pm", nil, "1-1 with sam"),
        ("3am-3pm", "3am-3pm", nil, ""),
        ("9am pst", "9am", "pst", ""),
        ("3pm art review", "3pm", nil, "art review"),
        ("lunch in paris 3pm", "3pm", nil, "lunch in paris"),
        ("release 7.30", nil, nil, "release 7.30"),
        ("sync 07.30", "07.30", nil, "sync"),
        ("sync 7.30pm", "7.30pm", nil, "sync"),
        ("sync 10.00-11.00", "10.00-11.00", nil, "sync"),
        ("call 13pm", nil, nil, "call 13pm"),
        ("release 7.30 at 9am", "9am", nil, "release 7.30"),
        ("versions 2.10 to 2.20", nil, nil, "versions 2.10 to 2.20"),
        ("review PR 45 - 9am", "9am", nil, "review PR 45"),
        ("review 30-40 pages at 9am", "9am", nil, "review 30-40 pages"),
        ("sync 3pm - 30 people", "3pm", nil, "sync - 30 people"),
        ("sync 3pm - 1-1 with sam", "3pm", nil, "sync - 1-1 with sam"),
        ("sync 10:30-45", nil, nil, "sync 10:30-45"),
        ("good afternoon 3pm", "3pm", nil, "good afternoon"),
        ("Lunch from noon to 1pm Singapore time", "noon to 1pm", "Singapore time", "Lunch"),
    ])
    func findsATimeOnlyWhereItIsClear(
        line: String, time: String?, timeZone: String?, title: String
    ) async throws {
        let parts = try await parse(line)
        #expect(parts.time == time)
        #expect(parts.timeZone == timeZone)
        #expect(parts.title == title)
    }

    private static let separators = ["-", " - ", "–", " – ", " to ", " until ", " till "]

    @Test(
        arguments: separators, [("3pm", "4PM"), ("9", "10:30"), ("10.00", "11.00"), ("noon", "1pm"), ("9am", "noon")])
    func findsAWholeRange(separator: String, ends: (String, String)) async throws {
        let range = ends.0 + separator + ends.1
        let parts = try await parse("sync \(range) friday")
        #expect(parts == EventParts(title: "sync", day: "friday", time: range))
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
    func leavesAWholeRefusedRangeInTheTitle(separator: String, ends: (String, String)) async throws {
        let line = "sync " + ends.0 + separator + ends.1
        #expect(try await parse(line) == EventParts(title: line))
    }

    @Test(arguments: [
        ("monthly review tomorrow", "tomorrow", nil, "monthly review"),
        ("may planning friday", "friday", nil, "may planning"),
        ("planning in may 45 min", nil, "45 min", "planning in may"),
        ("sync may 5 1h", "may 5", "1h", "sync"),
        ("sync 12:30 jan 5", "jan 5", nil, "sync"),
        ("sync in 2 hours", nil, nil, "sync in 2 hours"),
        ("sync friday 1h30m", "friday", "1h30m", "sync"),
        ("sync 0 min at 9am", nil, nil, "sync 0 min"),
        ("0 min prep 45 min", nil, "45 min", "0 min prep"),
        ("release v15 jan", nil, nil, "release v15 jan"),
    ])
    func findsDaysAndDurationsAsWholeWords(
        line: String, day: String?, duration: String?, title: String
    ) async throws {
        let parts = try await parse(line)
        #expect(parts.day == day)
        #expect(parts.duration == duration)
        #expect(parts.title == title)
    }

    /// The check shared by all parsers.
    @Test func partOfAWordDoesNotCountAsTyped() {
        let parts = EventParts(day: "mon", time: "9AM", duration: "1h", timeZone: "est")
        #expect(parts.keepingTypedFields(in: "monthly test of version19am 1h30m") == EventParts())
        #expect(parts.keepingTypedFields(in: "monthly version19am, Mon 9am (1h) est") == parts)
    }

    @Test func onlyWholeAddressesAreGuests() async throws {
        let parts = try await parse("call ana..lee@example.com, lee@example.com")
        #expect(parts.guests == ["lee@example.com"])
        #expect(parts.title == "call ana..lee@example.com")
    }
}
