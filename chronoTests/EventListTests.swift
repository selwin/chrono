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

    private func allDayEvent(_ title: String, _ firstDay: String, to lastDay: String? = nil) -> CalendarEvent {
        CalendarEvent(
            account: account, externalID: title, title: title, firstDay: firstDay, lastDay: lastDay ?? firstDay)
    }

    private func list(
        _ events: [CalendarEvent], filter: EventFilter = .all, deleting: [CalendarEvent] = [], at now: String
    ) throws -> EventList {
        EventList(
            events, filter: filter, deletingKeys: Set(deleting.map(\.key)), now: try date(now),
            timeZone: Self.jakarta)
    }

    @Test func groupsMeetingsByDayAroundMidnightAndTheNewYear() throws {
        let events = [
            try event("a", "2026-12-30 23:45"), try event("b", "2026-12-31 00:00"),
            try event("c", "2026-12-31 23:59"), try event("d", "2027-01-01 00:00"),
            try event("e", "2027-01-07 14:00"),
        ]
        let list = try list(events, at: "2026-12-31 00:05")
        #expect(list.pastDays.map(\.heading) == ["Yesterday"])
        #expect(list.pastDays.map { $0.rows.map(\.event.title) } == [["a"]])
        let laterDay = try date("2027-01-07 14:00").dayText(in: Self.jakarta)
        #expect(list.currentDays.map(\.heading) == ["Today", "Tomorrow", laterDay])
        #expect(list.currentDays.map { $0.rows.map(\.event.title) } == [["b", "c"], ["d"], ["e"]])

        // Meetings leave the list a day after they end.
        #expect(try self.list(events, at: "2027-01-01 12:00").rows.map(\.event.title) == ["c", "d", "e"])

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

    @Test func eventsWithoutATimeComeLast() throws {
        let list = try list([event("undated", nil), event("a", "2026-12-28 09:00")], at: "2026-12-28 08:20")
        #expect(list.currentDays.map(\.heading) == ["Today", "No date"])
        #expect(list.upNext?.title == "a")
    }

    /// An older version saved it, and no sync has removed it yet.
    @Test func cancelledEventsAreNotListed() throws {
        let events = [
            try event("cancelled", "2026-12-28 08:30", state: .cancelled), try event("a", "2026-12-28 09:00"),
        ]
        let list = try list(events, at: "2026-12-28 08:20")
        #expect(list.rows.map(\.event.title) == ["a"])
        #expect(list.upNext?.title == "a")
    }

    @Test func upNextSkipsMeetingsThatEndedOrWontHappen() throws {
        let ended = try event("ended", "2026-12-28 07:30")
        let deleting = try event("deleting", "2026-12-28 08:45")
        let declined = try event("declined", "2026-12-28 08:50")
        declined.isOrganizer = false
        declined.selfAttendeeEmail = account.email
        declined.guests = [CalendarEvent.Guest(email: account.email, response: .declined)]
        let next = try event("next", "2026-12-28 09:00")
        let events = [ended, deleting, declined, next]
        #expect(try list(events, deleting: [deleting], at: "2026-12-28 08:20").upNext?.title == "next")
        // A running meeting stays until it ends.
        #expect(try list(events, at: "2026-12-28 09:29").upNext?.title == "next")
        #expect(try list(events, at: "2026-12-28 09:30").upNext == nil)
    }

    @Test func allDayEventsAreListedTodayUntilTheirLastDayEnds() throws {
        let events = [
            allDayEvent("offsite", "2026-12-26", to: "2026-12-28"), allDayEvent("yesterday", "2026-12-27"),
            try event("meeting", "2026-12-28 09:00"), allDayEvent("tomorrow", "2026-12-29"),
        ]
        let running = try list(events, at: "2026-12-28 08:20")
        #expect(running.pastDays.map { $0.rows.map(\.event.title) } == [["yesterday"]])
        #expect(running.currentDays.map { $0.rows.map(\.event.title) } == [["offsite", "meeting"], ["tomorrow"]])

        let ended = try list(events, at: "2026-12-29 00:00")
        #expect(ended.pastDays.map { $0.rows.map(\.event.title) } == [["offsite"], ["meeting"]])
    }

    /// Kiritimati is 14 hours ahead of UTC, and Pago Pago 11 behind.
    @Test(arguments: ["Pacific/Kiritimati", "Asia/Jakarta", "Pacific/Pago_Pago"])
    func anAllDayEventKeepsItsDayInEveryTimeZone(identifier: String) throws {
        let timeZone = try #require(TimeZone(identifier: identifier))
        let birthday = allDayEvent("birthday", "2026-12-28")
        let dayStart = try #require(PlainDay.startOfDay("2026-12-28", in: timeZone))
        func days(at now: Date) -> [String] {
            EventList([birthday], now: now, timeZone: timeZone).currentDays.map(\.heading)
        }
        #expect(days(at: dayStart.addingTimeInterval(-1)) == ["Tomorrow"])
        #expect(days(at: dayStart) == ["Today"])
        #expect(days(at: dayStart.addingTimeInterval(24 * 60 * 60 - 1)) == ["Today"])
        // Listed for a day after it ends, like other events.
        #expect(days(at: dayStart.addingTimeInterval(24 * 60 * 60)) == ["Yesterday"])
        #expect(days(at: dayStart.addingTimeInterval(48 * 60 * 60)).isEmpty)
    }

    @Test func copiesOfAnAllDayEventShareARow() throws {
        let studio = Account(provider: .google, externalID: "2", email: "studio@example.org")
        func copy(
            _ title: String, in account: Account, id: String = "copy", to lastDay: String = "2026-12-28"
        ) -> CalendarEvent {
            CalendarEvent(
                account: account, externalID: id, title: title, firstDay: "2026-12-28", lastDay: lastDay,
                isOrganizer: account.key == studio.key)
        }
        let first = copy("Ines’s birthday", in: account)
        let second = copy("INES’S birthday", in: studio)
        let now = "2026-12-28 08:20"
        let list = try list(
            [
                first, copy("Ines’s birthday", in: account, id: "longer", to: "2026-12-29"), second,
                copy("Budi’s birthday", in: studio, id: "other"),
            ], at: now)
        #expect(list.rows.map(\.calendars.count) == [2, 1, 1])
        let row = try #require(list.rows.first)
        #expect(row.calendars == ["selwin@example.com", "studio@example.org"])
        // Clicking it opens the one that can be deleted. Another copy that is already open stays open.
        #expect(row.event.key == second.key)
        #expect(list.selection(keeping: first.key)?.event.key == first.key)
        #expect(row.contains(first.key))

        // Two in one account are one row in one calendar.
        let sameAccount = try self.list([first, copy("Ines’s birthday", in: account, id: "twice")], at: now)
        #expect(sameAccount.rows.map(\.calendars) == [["selwin@example.com"]])
    }

    /// Events with times can be different meetings with the same name.
    @Test func eventsWithTimesAreNeverGrouped() throws {
        let events = [try event("sync", "2026-12-28 09:00"), try event("sync", "2026-12-28 09:00")]
        #expect(try list(events, at: "2026-12-28 08:20").rows.count == 2)
    }

    /// Santiago's 6 September 2026 starts at 01:00, so it is shorter than 24 hours.
    @Test func theDayAfterAShortDayIsTomorrow() throws {
        let santiago = try #require(TimeZone(identifier: "America/Santiago"))
        let now = try #require(PlainDay.startOfDay("2026-09-06", in: santiago))
        let events = [allDayEvent("today", "2026-09-06"), allDayEvent("tomorrow", "2026-09-07")]
        let list = EventList(events, now: now, timeZone: santiago)
        #expect(list.currentDays.map(\.heading) == ["Today", "Tomorrow"])
    }

    @Test func allDayEventsComeFirstInTheirDayWhateverTheirSavedTime() throws {
        let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // Saved at midnight in Jakarta by an older version, which is 09:00 the day before in Los Angeles.
        let old = try event("old", "2026-12-28 00:00")
        old.isAllDay = true
        old.end = try date("2026-12-29 00:00")
        let events = [
            allDayEvent("new", "2026-12-27"), try event("08:00", "2026-12-27 23:00"), old,
            try event("10:00", "2026-12-28 01:00"),
        ]
        let list = EventList(events, now: try date("2026-12-27 22:00"), timeZone: losAngeles)
        #expect(list.rows.map(\.event.title) == ["new", "old", "08:00", "10:00"])
    }

    @Test func anAllDayEventFromAnOlderVersionUsesItsSavedTimes() throws {
        let old = try event("old", "2026-12-28 00:00")
        old.isAllDay = true
        old.end = try date("2026-12-30 00:00")
        #expect(try list([old], at: "2026-12-29 08:20").currentDays.map(\.heading) == ["Today"])
        #expect(try list([old], at: "2026-12-31 00:00").rows.isEmpty)
    }

    @Test func onlyAMeetingWithATimeIsUpNext() throws {
        let other = CalendarEvent(
            account: account, externalID: "focus", title: "focus", kind: .other, start: try date("2026-12-28 08:30"),
            end: try date("2026-12-28 17:00"))
        let events = [allDayEvent("offsite", "2026-12-28"), other]
        let withMeeting = try list(events + [event("meeting", "2026-12-28 09:00")], at: "2026-12-28 08:20")
        #expect(withMeeting.upNext?.title == "meeting")
        #expect(try list(events, at: "2026-12-28 08:20").upNext == nil)
    }

    @Test func theFilterChangesOnlyTheList() throws {
        let birthday = allDayEvent("birthday", "2026-12-29")
        birthday.kind = .birthday
        let focus = try event("focus", "2026-12-28 08:30")
        focus.kind = .other
        // Saved by an older version.
        let old = try event("old", "2026-12-30 09:00")
        old.kind = nil
        let events = [birthday, focus, try event("meeting", "2026-12-28 09:00"), old]
        let expected: [(EventFilter, [[String]])] = [
            (.all, [["focus", "meeting"], ["birthday"], ["old"]]), (.meetings, [["meeting"], ["old"]]),
            (.otherEvents, [["focus"]]), (.birthdays, [["birthday"]]),
        ]
        for (filter, days) in expected {
            let list = try list(events, filter: filter, at: "2026-12-28 08:20")
            #expect(list.currentDays.map { $0.rows.map(\.event.title) } == days)
            #expect(list.upNext?.title == "meeting")
            #expect(list.selection(keeping: focus.key)?.event.title == "focus")
            #expect(list.selection(keeping: nil)?.event.title == "meeting")
        }

        // From an event that the filter hides, the arrow keys go to one that it shows.
        let meetings = try list(events, filter: .meetings, at: "2026-12-28 08:20")
        #expect(meetings.selection(movedBy: 1, from: focus.key)?.event.title == "meeting")
        let birthdays = try list(events, filter: .birthdays, at: "2026-12-28 08:20")
        #expect(birthdays.selection(movedBy: 1, from: focus.key)?.event.title == "birthday")
        #expect(try list([focus], filter: .birthdays, at: "2026-12-28 08:20").selection(movedBy: 1, from: nil) == nil)
    }

    /// Someone can add a guest to only one of the copies.
    @Test func theFilterAppliesToEachCopyOfAnAllDayEvent() throws {
        let studio = Account(provider: .google, externalID: "2", email: "studio@example.org")
        let other = allDayEvent("offsite", "2026-12-28")
        other.kind = .other
        let meeting = CalendarEvent(
            account: studio, externalID: "offsite", title: "offsite", firstDay: "2026-12-28", lastDay: "2026-12-28",
            isOrganizer: false)
        let now = "2026-12-28 08:20"
        let meetings = try list([other, meeting], filter: .meetings, at: now)
        #expect(meetings.rows.map(\.calendars) == [["studio@example.org"]])
        let opened = try #require(meetings.rows.first).event

        // Switching to All keeps that copy open, although a click on its row would open the other one.
        let all = try list([other, meeting], at: now)
        let row = try #require(all.rows.first)
        #expect(row.calendars.count == 2)
        #expect(row.event.key == other.key)
        #expect(row.contains(opened.key))
        #expect(all.selection(keeping: opened.key)?.event.key == meeting.key)
    }

    @Test func aMissingSelectionFallsBackToUpNextThenTheFirstMeeting() throws {
        let ended = try event("ended", "2026-12-28 07:30")
        let next = try event("next", "2026-12-28 09:00")
        let later = try event("later", "2026-12-28 14:00")
        let all = try list([ended, next, later], at: "2026-12-28 08:20")
        #expect(all.selection(keeping: later.key)?.event.title == "later")
        #expect(all.selection(keeping: nil)?.event.title == "next")

        // Deleted, or removed by a refresh.
        #expect(try list([ended, later], at: "2026-12-28 08:20").selection(keeping: next.key)?.event.title == "later")
        #expect(try list([ended], at: "2026-12-28 08:20").selection(keeping: next.key)?.event.title == "ended")
        #expect(try list([], at: "2026-12-28 08:20").selection(keeping: next.key) == nil)

        // Without a meeting to come, it is the first event of the day the list opens on.
        let past = try event("past", "2026-12-27 09:00")
        let birthday = allDayEvent("birthday", "2026-12-29")
        #expect(try list([past, birthday], at: "2026-12-28 08:20").selection(keeping: nil)?.event.title == "birthday")
    }

    @Test func movingTheSelectionStopsAtBothEnds() throws {
        let first = try event("first", "2026-12-28 09:00")
        let last = try event("last", "2026-12-29 09:00")
        let list = try list([first, last], at: "2026-12-28 08:20")
        #expect(list.selection(movedBy: 1, from: first.key)?.event.title == "last")
        #expect(list.selection(movedBy: 1, from: last.key)?.event.title == "last")
        #expect(list.selection(movedBy: -1, from: first.key)?.event.title == "first")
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
