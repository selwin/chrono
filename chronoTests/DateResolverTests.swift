import Foundation
import Testing

struct DateResolverTests {
    /// The draft for words typed in Jakarta, unless another time zone is given.
    private func resolve(
        _ parts: EventParts, on now: String = "2026-12-26T10:00:00+07:00", in timeZone: String = "Asia/Jakarta"
    ) throws -> EventDraft {
        let localTimeZone = try #require(TimeZone(identifier: timeZone))
        let resolver = DateResolver(now: try Date(now, strategy: .iso8601), localTimeZone: localTimeZone)
        var draft = EventDraft()
        draft.timeZone = localTimeZone
        draft.apply(resolver.resolve(parts), replacing: EventDetails())
        return draft
    }

    private func date(_ day: DateComponents?) -> String? {
        day.map { String(format: "%04d-%02d-%02d", $0.year ?? 0, $0.month ?? 0, $0.day ?? 0) }
    }

    private func clock(_ time: DateComponents?) -> String? {
        time.map { String(format: "%02d:%02d", $0.hour ?? 0, $0.minute ?? 0) }
    }

    /// 26 December 2026 is a Saturday.
    @Test(arguments: [
        ("26", "thursday", "2026-12-31"),
        ("26", "next thursday", "2026-12-31"),
        ("28", "Thursday", "2026-12-31"),
        ("28", "this thu", "2026-12-31"),
        ("28", "next thursday", "2027-01-07"),
        ("31", "thursday", "2027-01-07"),
        ("26", "next sunday", "2027-01-03"),
        ("28", "friday next week", "2027-01-08"),
        ("28", "tuesday of next week", "2027-01-05"),
        ("28", "next week friday", "2027-01-08"),
        ("28", "a week from friday", "2027-01-08"),
    ])
    func weekdays(typedOn day: String, words: Substring, expected: String) throws {
        let draft = try resolve(EventParts(day: words), on: "2026-12-\(day)T10:00:00+07:00")
        #expect(date(draft.day) == expected)
    }

    @Test(arguments: [
        ("today", "2026-12-26"),
        ("tomorrow", "2026-12-27"),
        ("in 6 days", "2027-01-01"),
        ("26 dec", "2026-12-26"),
        ("25 dec", "2027-12-25"),
        ("jan 5th", "2027-01-05"),
        ("5 january 2028", "2028-01-05"),
        ("the 15th", "2027-01-15"),
        ("the 31st", "2026-12-31"),
        ("2027-01-08", "2027-01-08"),
        ("29 feb", "2028-02-29"),
        ("5-7 jan", "2027-01-05"),
        ("5th to 7th jan 2028", "2028-01-05"),
        ("30-2 jan", nil),
        ("28-30 feb", nil),
        ("30 feb", nil),
        ("30 feb 2027", nil),
        ("2027-02-30", nil),
        ("someday", nil),
    ])
    func dates(words: Substring, expected: String?) throws {
        #expect(date(try resolve(EventParts(day: words)).day) == expected)
    }

    /// Its first day has passed, so without a year it is the next one, whichever way it is typed.
    @Test(arguments: [("5-7 jan", "2028-01-05"), ("jan 5", "2028-01-05"), ("5-7 jan 2027", "2027-01-05")])
    func aRangeThatHasStartedIsNextYears(words: Substring, expected: String) throws {
        #expect(date(try resolve(EventParts(day: words), on: "2027-01-06T10:00:00+07:00").day) == expected)
    }

    @Test func todayIsTheUsersDayEvenForAnotherTimeZone() throws {
        // Still 26 December in Los Angeles.
        let now = "2026-12-27T00:30:00+07:00"
        let parts = EventParts(day: "tomorrow", time: "9am", timeZone: "pst")
        #expect(date(try resolve(parts, on: now).day) == "2026-12-28")
        #expect(date(try resolve(parts, on: now, in: "America/Los_Angeles").day) == "2026-12-27")
    }

    /// Santiago's clocks go from 00:00 to 01:00 on 5 September 2027.
    @Test(arguments: ["tomorrow", "sunday", "5 sep", "the 5th"])
    func aDayWithoutMidnightIsNotSkipped(words: Substring) throws {
        let draft = try resolve(EventParts(day: words), on: "2027-09-04T16:00:00Z", in: "America/Santiago")
        #expect(date(draft.day) == "2027-09-05")
    }

    @Test(arguments: [
        ("3", "15:00", nil),
        ("3:30", "15:30", nil),
        ("8", "08:00", nil),
        ("12", "12:00", nil),
        ("3am", "03:00", nil),
        ("12am", "00:00", nil),
        ("07:00", "07:00", nil),
        ("15:00", "15:00", nil),
        ("7.30pm", "19:30", nil),
        ("noon", "12:00", nil),
        ("3-4:30pm", "15:00", 90),
        ("11-1pm", "11:00", 120),
        ("10 to 11", "10:00", 60),
        ("3-4", "15:00", 60),
        ("7-8", "19:00", 60),
        ("11pm-1", "23:00", 120),
        ("3pm-16:00", "15:00", 60),
        ("9-16:00", "09:00", 420),
        ("noon to 1pm", "12:00", 60),
        ("noon-1", "12:00", 60),
        ("9am until noon", "09:00", 180),
        ("11-noon", "11:00", 60),
        ("11pm-1am", "23:00", 120),
        ("23:00-01:00", "23:00", 120),
        ("3-3pm", nil, nil),
        ("3pm-15:00", nil, nil),
        ("3pm-3", nil, nil),
        ("7.30", nil, nil),
        ("25:00", nil, nil),
        ("13pm", nil, nil),
    ])
    func times(words: Substring, start: String?, minutes: Int?) throws {
        let draft = try resolve(EventParts(time: words))
        #expect(clock(draft.time) == start)
        #expect(draft.minutes == minutes ?? EventDraft().minutes)
    }

    @Test(arguments: [
        ("friday morning", "7", "07:00"),
        ("friday morning", "12", "12:00"),
        ("friday morning", "9-5", "09:00"),
        ("friday afternoon", "10", nil),
        ("friday evening", "8", "20:00"),
        ("friday evening", "3", nil),
        ("friday evening", "3pm", "15:00"),
        ("friday night", "12", nil),
        ("friday evening", "8 in the morning", "08:00"),
    ])
    func thePartOfDayDecidesBetweenMorningAndEvening(day: Substring, time: Substring, start: String?) throws {
        #expect(clock(try resolve(EventParts(day: day, time: time)).time) == start)
    }

    /// Los Angeles changes its clocks at 02:00 on 14 March and 7 November 2027.
    @Test(arguments: [
        ("14 mar 2027", "1am-4am", nil, 120),
        ("13 mar 2027", "11pm-4am", nil, 240),
        ("7 nov 2027", "12am-4am", nil, 300),
        ("14 mar 2027", "1am-4am", "45 min", 45),
        ("14 mar 2027", "2:30am-3am", nil, 30),
        (nil, "1am-4am", nil, 180),
    ])
    func aRangeEndsAtTheTypedTimeWhenClocksChange(
        day: Substring?, time: Substring, duration: Substring?, minutes: Int
    ) throws {
        let draft = try resolve(EventParts(day: day, time: time, duration: duration, timeZone: "pst"))
        #expect(draft.minutes == minutes)
    }

    @Test(arguments: [
        ("45 min", 45), ("2h", 120), ("1.5 hours", 90), ("1h30m", 90), ("1 hour 15 min", 75), ("0 min", nil),
        ("99 hours", nil),
    ])
    func durations(words: Substring, minutes: Int?) throws {
        #expect(try resolve(EventParts(duration: words)).minutes == minutes ?? EventDraft().minutes)
    }

    @Test(arguments: [
        ("PST", "America/Los_Angeles"),
        ("pdt", "America/Los_Angeles"),
        ("cst time", "America/Chicago"),
        ("Singapore time", "Asia/Singapore"),
        ("new york time", "America/New_York"),
        ("art time", "Asia/Jakarta"),
        (nil, "Asia/Jakarta"),
    ])
    func timeZones(words: Substring?, identifier: String) throws {
        #expect(try resolve(EventParts(timeZone: words)).timeZone.identifier == identifier)
    }

    @Test(arguments: [("5 jan 2027", "2027-01-05T17:00:00Z"), ("5 jul 2027", "2027-07-05T16:00:00Z")])
    func anAbbreviationFollowsThePlacesClock(day: Substring, start: String) throws {
        for zone: Substring in ["pst", "pdt"] {
            let draft = try resolve(EventParts(day: day, time: "9am", timeZone: zone))
            #expect(draft.start == (try Date(start, strategy: .iso8601)))
        }
    }
}
