import Foundation
import Testing

struct EventDetailsTests {
    private let nine = DateComponents(hour: 9, minute: 0)
    private let ten = DateComponents(hour: 10, minute: 0)
    private let monday = DateComponents(year: 2026, month: 12, day: 28)
    private let friday = DateComponents(year: 2027, month: 1, day: 1)
    private var draft = EventDraft()

    @Test mutating func fieldsFollowTheTitleUntilItsWordsAreGone() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let full = EventDetails(
            day: monday, time: nine, length: .minutes(45), timeZone: tokyo)
        draft.apply(full, replacing: EventDetails())
        #expect(draft.day == monday)
        #expect(draft.time == nine)
        #expect(draft.minutes == 45)
        #expect(draft.timeZone == tokyo)

        draft.apply(EventDetails(), replacing: full)
        #expect(draft.day == nil)
        #expect(draft.time == nil)
        #expect(draft.minutes == 30)
        #expect(draft.timeZone == .current)
    }

    @Test mutating func aFieldTheUserSetStaysUntilTheTitleSaysSomethingNew() {
        let typed = EventDetails(day: monday, time: nine)
        draft.apply(typed, replacing: EventDetails())
        draft.time = ten
        draft.minutes = 60

        // Another part of the title changed.
        draft.apply(EventDetails(day: friday, time: nine), replacing: typed)
        #expect(draft.day == friday)
        #expect(draft.time == ten)
        #expect(draft.minutes == 60)

        draft.apply(EventDetails(day: friday), replacing: EventDetails(day: friday, time: nine))
        #expect(draft.time == ten)

        draft.apply(EventDetails(day: friday, time: nine, length: .minutes(30)), replacing: EventDetails(day: friday))
        #expect(draft.time == nine)
        #expect(draft.minutes == 30)
    }

    /// Los Angeles skips 02:00 to 03:00 on 14 March 2027.
    @Test(arguments: [("1am-4am", 120), ("1am-4am 45 min", 45)])
    func aRangeEndsAtTheTypedTimeOnTheDayInTheForm(title: String, minutes: Int) async throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let parts = try await RegexEventParser().findParts(in: title)
        let details = DateResolver(now: .now, localTimeZone: .gmt).resolve(parts)
        let shortDay = DateComponents(year: 2027, month: 3, day: 14)

        var pickedFirst = EventDraft()
        pickedFirst.day = shortDay
        pickedFirst.timeZone = losAngeles
        pickedFirst.apply(details, replacing: EventDetails())
        #expect(pickedFirst.minutes == minutes)

        var pickedLater = EventDraft()
        pickedLater.apply(details, replacing: EventDetails())
        pickedLater.day = shortDay
        pickedLater.timeZone = losAngeles
        #expect(pickedLater.minutes == minutes)

        // Later that day no hour is skipped, so moving the meeting keeps its usual length.
        pickedLater.time = ten
        #expect(pickedLater.minutes == (minutes == 45 ? 45 : 180))
    }
}
