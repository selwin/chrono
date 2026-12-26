import Foundation
import Testing

struct EventDraftTests {
    private let now = Date(timeIntervalSince1970: 1_798_261_200)  // Sat, 26 Dec 2026, 13:00 in Shanghai.
    private var draft = EventDraft()

    /// Starts valid: an hour from `now`.
    init() throws {
        draft.title = "Sync"
        draft.guestText = "budi@example.com"
        draft.day = DateComponents(year: 2026, month: 12, day: 26)
        draft.time = DateComponents(hour: 14, minute: 0)
        draft.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    }

    @Test mutating func onlyGuestsAreOptional() {
        #expect(draft.errors(now: now).isEmpty)

        draft.guestText = ""
        #expect(draft.errors(now: now).isEmpty)

        draft.title = "  "
        draft.day = nil
        draft.time = nil
        #expect(draft.errors(now: now) == [.missingTitle, .missingDay, .missingTime])
    }

    @Test mutating func guestsMustBeEmailAddresses() {
        draft.guestText = "budi@example.com, budi, ana@example, <dina@example.com>, ana..lee@example.com"
        #expect(draft.errors(now: now) == [.invalidGuests])
        #expect(draft.invalidGuests == ["budi", "ana@example", "<dina@example.com>", "ana..lee@example.com"])
    }

    @Test mutating func guestsAreSplitAndListedOnce() {
        draft.guestText = "budi@example.com, ana@example.com;dina@example.com\nBudi@Example.com,"
        #expect(draft.guests == ["budi@example.com", "ana@example.com", "dina@example.com"])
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
        #expect(draft.errors(now: now) == (isSkipped ? [.skippedTime] : []))

        // Only the hour and minute matter, whatever else the components carry.
        draft.time?.timeZone = draft.timeZone
        #expect(draft.errors(now: now) == (isSkipped ? [.skippedTime] : []))
    }
}
