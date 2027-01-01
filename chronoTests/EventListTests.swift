import Foundation
import Testing

@MainActor
struct EventListTests {
    private static let jakarta = TimeZone(identifier: "Asia/Jakarta")!
    private let account = Account(provider: .google, externalID: "1", email: "selwin@example.com")

    /// A time in Jakarta, such as "2026-12-28 08:20".
    private func date(_ text: String) throws -> Date {
        try Date("\(text.replacing(" ", with: "T")):00+07:00", strategy: .iso8601)
    }

    /// Lasts 30 minutes. The title is also the ID.
    private func event(_ title: String, _ start: String?, state: CalendarEvent.State = .confirmed) throws
        -> CalendarEvent
    {
        let start = try start.map(date)
        return CalendarEvent(
            account: account, externalID: title, title: title, start: start, end: start?.addingTimeInterval(1800),
            state: state)
    }

    /// From midnight on `day`.
    private func allDayEvent(_ title: String, _ day: String, days: Double = 1) throws -> CalendarEvent {
        let start = try date("\(day) 00:00")
        return CalendarEvent(
            account: account, externalID: title, title: title, start: start,
            end: start.addingTimeInterval(days * 24 * 60 * 60), isAllDay: true)
    }

    private func list(_ events: [CalendarEvent], deleting: [CalendarEvent] = [], at now: String) throws
        -> EventList
    {
        EventList(events, deletingKeys: Set(deleting.map(\.key)), now: try date(now), timeZone: Self.jakarta)
    }

    @Test func groupsMeetingsByDayAroundMidnightAndTheNewYear() throws {
        let events = [
            try event("a", "2026-12-30 23:45"), try event("b", "2026-12-31 00:00"),
            try event("c", "2026-12-31 23:59"), try event("d", "2027-01-01 00:00"),
            try event("e", "2027-01-07 14:00"),
        ]
        let list = try list(events, at: "2026-12-31 00:05")
        #expect(list.pastDays.map(\.heading) == ["Yesterday"])
        #expect(list.pastDays.map { $0.events.map(\.title) } == [["a"]])
        let laterDay = try date("2027-01-07 14:00").dayText(in: Self.jakarta)
        #expect(list.currentDays.map(\.heading) == ["Today", "Tomorrow", laterDay])
        #expect(list.currentDays.map { $0.events.map(\.title) } == [["b", "c"], ["d"], ["e"]])

        // Meetings leave the list a day after they end.
        #expect(try self.list(events, at: "2027-01-01 12:00").events.map(\.title) == ["c", "d", "e"])

        // With nothing after them, past meetings are where the list opens.
        let onlyPast = try self.list([events[0]], at: "2026-12-31 00:05")
        #expect(onlyPast.pastDays.isEmpty)
        #expect(onlyPast.currentDays.map(\.heading) == ["Yesterday"])
    }

    @Test func daysFollowTheTimeZone() throws {
        let events = [try event("a", "2026-12-29 01:00")]
        let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
        let now = try date("2026-12-28 23:00")
        #expect(EventList(events, now: now, timeZone: Self.jakarta).currentDays.map(\.heading) == ["Tomorrow"])
        #expect(EventList(events, now: now, timeZone: losAngeles).currentDays.map(\.heading) == ["Today"])
    }

    @Test func cancelledMeetingsWithoutATimeComeLast() throws {
        let list = try list(
            [event("undated", nil, state: .cancelled), event("a", "2026-12-28 09:00")], at: "2026-12-28 08:20")
        #expect(list.currentDays.map(\.heading) == ["Today", "No date"])
        #expect(list.upNext?.title == "a")
    }

    @Test func upNextSkipsMeetingsThatEndedOrWontHappen() throws {
        let ended = try event("ended", "2026-12-28 07:30")
        let cancelled = try event("cancelled", "2026-12-28 08:30", state: .cancelled)
        let deleting = try event("deleting", "2026-12-28 08:45")
        let declined = try event("declined", "2026-12-28 08:50")
        declined.isOrganizer = false
        declined.selfAttendeeEmail = account.email
        declined.guests = [CalendarEvent.Guest(email: account.email, response: .declined)]
        let next = try event("next", "2026-12-28 09:00")
        let events = [ended, cancelled, deleting, declined, next]
        #expect(try list(events, deleting: [deleting], at: "2026-12-28 08:20").upNext?.title == "next")
        // A running meeting stays until it ends.
        #expect(try list(events, at: "2026-12-28 09:29").upNext?.title == "next")
        #expect(try list(events, at: "2026-12-28 09:30").upNext == nil)
    }

    @Test func allDayEventsAreListedTodayUntilTheirLastDayEnds() throws {
        let events = [
            try allDayEvent("offsite", "2026-12-26", days: 3), try allDayEvent("yesterday", "2026-12-27"),
            try event("meeting", "2026-12-28 09:00"), try allDayEvent("tomorrow", "2026-12-29"),
        ]
        let running = try list(events, at: "2026-12-28 08:20")
        #expect(running.pastDays.map { $0.events.map(\.title) } == [["yesterday"]])
        #expect(running.currentDays.map { $0.events.map(\.title) } == [["offsite", "meeting"], ["tomorrow"]])

        let ended = try list(events, at: "2026-12-29 00:00")
        #expect(ended.pastDays.map { $0.events.map(\.title) } == [["offsite"], ["meeting"]])
    }

    @Test func onlyAMeetingWithATimeIsUpNext() throws {
        let other = CalendarEvent(
            account: account, externalID: "focus", title: "focus", kind: .other, start: try date("2026-12-28 08:30"),
            end: try date("2026-12-28 17:00"))
        let events = [try allDayEvent("offsite", "2026-12-28"), other]
        let withMeeting = try list(events + [event("meeting", "2026-12-28 09:00")], at: "2026-12-28 08:20")
        #expect(withMeeting.upNext?.title == "meeting")
        #expect(try list(events, at: "2026-12-28 08:20").upNext == nil)
    }

    @Test func aMissingSelectionFallsBackToUpNextThenTheFirstMeeting() throws {
        let ended = try event("ended", "2026-12-28 07:30")
        let next = try event("next", "2026-12-28 09:00")
        let later = try event("later", "2026-12-28 14:00")
        let all = try list([ended, next, later], at: "2026-12-28 08:20")
        #expect(all.selection(keeping: later.key)?.title == "later")
        #expect(all.selection(keeping: nil)?.title == "next")

        // Deleted, or removed by a refresh.
        #expect(try list([ended, later], at: "2026-12-28 08:20").selection(keeping: next.key)?.title == "later")
        #expect(try list([ended], at: "2026-12-28 08:20").selection(keeping: next.key)?.title == "ended")
        #expect(try list([], at: "2026-12-28 08:20").selection(keeping: next.key) == nil)

        // Without a meeting to come, it is the first event of the day the list opens on.
        let past = try event("past", "2026-12-27 09:00")
        let birthday = try allDayEvent("birthday", "2026-12-29")
        #expect(try list([past, birthday], at: "2026-12-28 08:20").selection(keeping: nil)?.title == "birthday")
    }

    @Test func movingTheSelectionStopsAtBothEnds() throws {
        let first = try event("first", "2026-12-28 09:00")
        let last = try event("last", "2026-12-29 09:00")
        let list = try list([first, last], at: "2026-12-28 08:20")
        #expect(list.selection(movedBy: 1, from: first.key)?.title == "last")
        #expect(list.selection(movedBy: 1, from: last.key)?.title == "last")
        #expect(list.selection(movedBy: -1, from: first.key)?.title == "first")
    }

    @Test func aSignedOutAccountIsShownBeforeAFailedRefresh() throws {
        let now = try date("2026-12-28 08:20")
        let studio = Account(provider: .google, externalID: "2", email: "studio@example.org")
        account.eventsLoadedAt = try date("2026-12-28 08:03")
        studio.eventsLoadedAt = try date("2026-12-27 21:15")
        func problem(_ failedKeys: Set<String>) -> SyncProblem? {
            SyncProblem(accounts: [account, studio], failedKeys: failedKeys, now: now, timeZone: Self.jakarta)
        }
        #expect(problem([]) == nil)

        let failed = try #require(problem([account.key]))
        #expect(failed.title == "Couldn't refresh events")
        #expect(failed.lastLoadedText == "Last loaded 08:03")
        #expect(failed.signedOutAccount == nil)

        studio.state = .needsReconnect
        let signedOut = try #require(problem([account.key]))
        #expect(signedOut.title == "studio@example.org is signed out")
        let sunday = try date("2026-12-27 21:15").dayText(in: Self.jakarta)
        #expect(signedOut.lastLoadedText == "Last loaded \(sunday), 21:15")
        #expect(signedOut.signedOutAccount?.key == studio.key)
    }
}
