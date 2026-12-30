import Foundation
import Testing

struct EventDraftTests {
    private let now = Date(timeIntervalSince1970: 1_798_261_200)  // Sat, 26 Dec 2026, 13:00 in Shanghai.
    private var draft = EventDraft()

    /// Starts valid: an hour from `now`.
    init() throws {
        draft.title = "Sync"
        draft.addGuest("budi@example.com")
        draft.day = DateComponents(year: 2026, month: 12, day: 26)
        draft.time = DateComponents(hour: 14, minute: 0)
        draft.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    }

    @Test mutating func onlyGuestsAreOptional() {
        #expect(draft.errors(now: now).isEmpty)

        draft.removeGuest("budi@example.com")
        #expect(draft.errors(now: now).isEmpty)

        draft.title = "  "
        draft.day = nil
        draft.time = nil
        #expect(draft.errors(now: now) == [.missingTitle, .missingDay, .missingTime])
    }

    @Test(arguments: [
        (
            "ana@example.com, dina@example.com;rani@example.com\nmaya@example.com",
            ["ana@example.com", "dina@example.com", "rani@example.com", "maya@example.com"], ""
        ),
        ("ana@example.com dina@example.com", ["ana@example.com", "dina@example.com"], ""),
        ("Ana Lee <ana@example.com>, <dina@example.com>", ["ana@example.com", "dina@example.com"], ""),
        ("\"Lee, Ana\" <ana@example.com>", ["ana@example.com"], ""),
        ("ana@example.com, Budi@Example.com, ANA@example.com,", ["ana@example.com"], ""),
        ("dina@example, ana@example.com, rani putri", ["ana@example.com"], "dina@example, rani putri"),
        ("Ana <ana..lee@example.com>", [], "Ana <ana..lee@example.com>"),
        // Without brackets, "ana" may be a mistake instead of a name.
        ("ana dina@example.com", ["dina@example.com"], "ana"),
        (" , ", [], ""),
    ])
    mutating func onlyAddressesAreAddedAndTheRestStays(text: String, added: [String], left: String) {
        draft.guestText = text
        draft.addTypedGuests()
        #expect(draft.guests == ["budi@example.com"] + added)
        #expect(draft.guestText == left)
        #expect(draft.errors(now: now) == (left.isEmpty ? [] : [.invalidGuests]))
    }

    @Test mutating func aRefusedGuestIsUnfinishedAgainOnceItChanges() {
        draft.addGuest("ana@example")
        #expect(draft.guests == ["budi@example.com"])

        draft.guestText = "ana@example"
        #expect(draft.errors(now: now) == [.unfinishedGuest])
        draft.addTypedGuests()
        #expect(draft.errors(now: now) == [.invalidGuests])
        // Even once it is back to what was refused.
        for edited in ["ana@exampl", "ana@example"] {
            draft.guestText = edited
            #expect(draft.errors(now: now) == [.unfinishedGuest])
        }
    }

    @Test(arguments: [
        ("", "ana", false), ("ana lee", "ana lee ", false), ("ana@example.co", "ana@example.com", false),
        ("ana@example.com", "ana@example.com ", true), ("ana@example.com", "ana@example.com,", true),
        ("", "ana@example.com\n", true), ("", "Ana Lee <ana@example.com> ", true),
        // Two refused guests, while the first is being corrected.
        ("ana@example, dina", "ana@example.c, dina", false),
    ])
    mutating func goingOnAfterAGuestAddsIt(old: String, new: String, isAdded: Bool) {
        draft.guestText = new
        draft.addFinishedGuests(since: old)
        #expect(draft.guests.count == (isAdded ? 2 : 1))
        #expect(draft.guestText == (isAdded ? "" : new))
    }

    @Test mutating func theTimeZoneDecidesWhetherTheStartHasPassed() throws {
        #expect(draft.start == now.addingTimeInterval(3600))

        // 14:00 in Auckland was hours ago.
        draft.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
        #expect(draft.errors(now: now) == [.startsInPast])
    }

    /// New York's clocks go from 02:00 to 03:00 on 14 March 2027.
    @Test(arguments: [(1, false), (2, true), (3, false)])
    mutating func aTimeSkippedByDaylightSavingIsRefused(hour: Int, isSkipped: Bool) throws {
        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        draft.day = DateComponents(year: 2027, month: 3, day: 14)
        draft.time = DateComponents(hour: hour, minute: 30)
        #expect(draft.errors(now: now) == (isSkipped ? [.missingStart] : []))

        // Only the hour and minute matter, whatever else the components carry.
        let timeZone = draft.timeZone
        draft.time?.timeZone = timeZone
        #expect(draft.errors(now: now) == (isSkipped ? [.missingStart] : []))
    }

    private func clock(_ hour: Int, _ minute: Int = 0) -> DateComponents { DateComponents(hour: hour, minute: minute) }

    @Test mutating func movingTheStartKeepsTheLength() {
        draft.endTime = clock(15, 30)
        #expect(draft.minutes == 90)

        draft.moveStart(day: draft.day, time: clock(23))
        #expect(draft.endDay == DateComponents(year: 2026, month: 12, day: 27))
        #expect(draft.endTime == clock(0, 30))

        draft.moveStart(day: DateComponents(year: 2026, month: 12, day: 31), time: draft.time)
        #expect(draft.endDay == DateComponents(year: 2027, month: 1, day: 1))
        #expect(draft.endTime == clock(0, 30))
        #expect(draft.errors(now: now).isEmpty)
    }

    /// New York's clocks go from 02:00 to 03:00 on 14 March 2027.
    @Test(arguments: [(14, 10, 12), (15, 1, 3)])
    mutating func movingTheStartOffAClockChangeKeepsTheLength(day: Int, startHour: Int, endHour: Int) throws {
        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        draft.day = DateComponents(year: 2027, month: 3, day: 14)
        draft.time = clock(1)
        draft.endTime = clock(4)
        #expect(draft.minutes == 120)

        draft.moveStart(day: DateComponents(year: 2027, month: 3, day: day), time: clock(startHour))
        #expect(draft.minutes == 120)
        #expect(draft.endTime == clock(endHour))
    }

    @Test mutating func theEndCanBeOnALaterDay() {
        draft.endDay = DateComponents(year: 2026, month: 12, day: 28)
        #expect(draft.endTime == clock(15))
        #expect(draft.end == draft.start?.addingTimeInterval(49 * 60 * 60))
    }

    @Test mutating func anEndThatIsNotAfterTheStartIsRefusedUntilEitherMoves() {
        for end in [clock(14), clock(13)] {
            draft.endTime = end
            #expect(draft.errors(now: now) == [.endsBeforeStart])
            #expect(draft.endTime == end)
        }

        // The end stays, and once it is valid its length is kept again.
        draft.moveStart(day: draft.day, time: clock(12, 30))
        #expect(draft.endTime == clock(13))
        #expect(draft.minutes == 30)
        draft.moveStart(day: draft.day, time: clock(16))
        #expect(draft.endTime == clock(16, 30))
    }

    @Test mutating func thereIsNoEndWithoutAStart() {
        draft.time = nil
        draft.endTime = clock(17)
        #expect(draft.endDay == nil)
        #expect(draft.endTime == nil)

        draft.time = clock(14)
        #expect(draft.endTime == clock(15))
    }

    /// New York's clocks go from 02:00 to 03:00 on 14 March 2027.
    @Test mutating func anEndSkippedByDaylightSavingIsRefused() throws {
        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        draft.day = DateComponents(year: 2027, month: 3, day: 14)
        draft.time = clock(1, 30)
        // An hour later the clock shows 03:30, which exists.
        #expect(draft.endTime == clock(3, 30))
        #expect(draft.errors(now: now).isEmpty)

        draft.endTime = clock(2, 30)
        let errors = draft.errors(now: now)
        #expect(errors == [.missingEnd])
        #expect(
            draft.timeErrorText(errors)
                == "02:30 doesn't exist in New York on this day, because clocks go forward.")

        #expect(draft.endTimeChoices.prefix(3).map(\.time) == [clock(1, 45), clock(3), clock(3, 15)])
        #expect(draft.endTimeChoices.prefix(3).map(\.minutes) == [15, 30, 45])
    }

    @Test mutating func endTimesAreOfferedAfterTheStart() {
        #expect(draft.endTimeChoices.first?.time == clock(14, 15))
        #expect(draft.endTimeChoices.last?.time == clock(23, 45))

        draft.endDay = DateComponents(year: 2026, month: 12, day: 27)
        #expect(draft.endTimeChoices.first?.time == clock(0))
        #expect(draft.endTimeChoices.first?.minutes == 600)
    }

    @Test mutating func theFooterSaysWhatToFixOrWhatCreateDoes() {
        func note() -> String? { draft.footerNote(draft.errors(now: now)) }
        #expect(note() == "Emails 1 guest")
        draft.addGuest("ana@example.com")
        #expect(note() == "Emails 2 guests")
        draft.guestText = "an"
        #expect(note() == "Finish adding the guest")
        draft.addTypedGuests()
        #expect(note() == "Fix the guest's address")
        draft.guestText = ""
        for guest in draft.guests { draft.removeGuest(guest) }
        #expect(note() == "Sends no emails")

        draft.endTime = clock(13)
        #expect(note() == "Choose a later end")
        draft.endTime = clock(15)
        draft.moveStart(day: draft.day, time: clock(9))
        #expect(note() == "Choose another time")

        draft.time = nil
        #expect(note() == nil)
    }

    @Test mutating func theTimeZoneTextFollowsTheChosenDay() throws {
        #expect(draft.timeZoneText(now: now) == "GMT+8")

        draft.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        #expect(draft.timeZoneText(now: now) == "GMT+0")
        draft.day = DateComponents(year: 2027, month: 7, day: 1)
        #expect(draft.timeZoneText(now: now) == "GMT+1")
        // The list shows each city's offset on that day too, including half hours.
        #expect(draft.timeZoneText(in: try #require(TimeZone(identifier: "Asia/Kolkata")), now: now) == "GMT+5:30")
        #expect(draft.timeZoneText(in: try #require(TimeZone(identifier: "America/New_York")), now: now) == "GMT-4")
    }

    @Test mutating func onlyAnotherYearIsShown() throws {
        #expect(try #require(draft.startDayText(now: now)).contains("2026") == false)
        draft.day = DateComponents(year: 2027, month: 3, day: 28)
        #expect(try #require(draft.startDayText(now: now)).contains("2027"))
    }
}
