import Foundation
import SwiftData
import Testing

extension GoogleTests {
    @MainActor
    struct CalendarSyncServiceTests {
        private let container: ModelContainer
        private let account = Account(provider: .google, externalID: "1", email: "a@example.com")
        private var context: ModelContext { container.mainContext }

        init() throws {
            container = try ModelContainer(
                for: Account.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            context.insert(account)
            try context.save()
        }

        private func makeService(
            getAccessToken: @escaping GetAccessToken = { _, _ in "token" }
        ) -> CalendarSyncService {
            CalendarSyncService(
                container: container, api: CalendarAPI(session: CalendarEndpoint.session()),
                getAccessToken: getAccessToken)
        }

        @discardableResult
        private func addEvent(_ id: String, to account: Account? = nil) throws -> CalendarEvent {
            let event = CalendarEvent(
                account: account ?? self.account, externalID: id, title: "Saved \(id)", start: .now, end: .now)
            context.insert(event)
            try context.save()
            return event
        }

        private func titles() throws -> [String] {
            try context.fetch(FetchDescriptor<CalendarEvent>()).map(\.title).sorted()
        }

        /// Runs `change` after Google has received the request but before it answers.
        private func sync(_ reply: CalendarEndpoint.Reply, during change: () throws -> Void) async throws {
            let held = HeldReply()
            CalendarEndpoint.install(.held(held, .page()), reply)
            let sync = Task { await makeService().syncAccounts() }
            try await held.waitForRequest()
            try change()
            held.release()
            await sync.value
        }

        @Test func syncingAgainUpdatesTheSameMeeting() async throws {
            CalendarEndpoint.install(
                .page(), .page(.event(title: "Sync", meet: "pending")),
                .page(), .page(.event(title: "Renamed")))
            await makeService().syncAccounts()
            let event = try #require(try context.fetch(CalendarEvent.bySoonest).first)
            #expect(event.meetingState == .pending)
            await makeService().syncAccounts()

            #expect(try titles() == ["Renamed"])
            // Views hold on to the first one.
            #expect(event.title == "Renamed")
            #expect(event.meetingState == .ready)
            #expect(event.account?.key == account.key)
            #expect(account.eventsLoadedAt != nil)
        }

        // MARK: Only the changes

        /// 31 December 2026, 07:00 UTC, when `event` replies start by default.
        private static let now = Date(timeIntervalSince1970: 1_798_700_400)
        private static let day: TimeInterval = 24 * 60 * 60

        /// As after a full sync that was `age` seconds ago.
        private func setToken(_ token: String, age: TimeInterval = 60) throws {
            account.syncToken = token
            account.lastFullSyncAt = Self.now - age
            account.eventsLoadedAt = Self.now
            try context.save()
        }

        private func tokensSent() -> [String?] { CalendarEndpoint.queries.map { $0["syncToken"] } }

        @Test func afterAFullSyncOnlyChangesAreLoaded() async throws {
            CalendarEndpoint.install(
                .page(syncToken: "not this one"),
                .page(
                    .event(id: "a", title: "Same"), .event(id: "b", title: "Old"),
                    .event(id: "c", title: "Cancelled later"), syncToken: "1"),
                .page(
                    .event(id: "b", title: "Renamed"), .cancelled(id: "c"), .event(id: "d", title: "New"),
                    syncToken: "2"),
                .page(syncToken: "3"))
            let service = makeService()
            for _ in 1...3 { await service.syncAccounts(at: Self.now) }

            #expect(tokensSent() == [nil, nil, "1", "2"])
            // Google left out the first one because it is the same.
            #expect(try titles() == ["New", "Renamed", "Same"])
        }

        /// The window is from 24 hours ago to a year ahead, and events last 30 minutes.
        @Test func changesOutsideTheWindowAreRemovedOrNotSaved() async throws {
            for id in ["ended", "at cutoff", "declined"] { try addEvent(id) }
            try setToken("1")
            let firstKept = Self.now - Self.day - 30 * 60 + 1
            let cutoff = try Date("2027-12-31T07:00:00Z", strategy: .iso8601)
            func theirs(_ title: String, _ start: Date) -> CalendarEndpoint.Reply {
                .event(id: title, title: title, isCreatedByChrono: false, start: start)
            }
            CalendarEndpoint.install(
                .page(
                    theirs("ended", firstKept - 1), theirs("just running", firstKept),
                    theirs("before cutoff", cutoff - 1), theirs("at cutoff", cutoff),
                    theirs("new at cutoff", cutoff), .event(id: "declined", response: "declined"),
                    // A one-off meeting made in chrono can be any time ahead.
                    .event(id: "ours", title: "ours", start: cutoff), syncToken: "2"))
            await makeService().syncAccounts(at: Self.now)
            #expect(try titles() == ["before cutoff", "just running", "ours"])
        }

        /// At the cutoff, the day has begun in the first calendar but not in the second. No Mac is in both time zones.
        @Test(arguments: [("Pacific/Kiritimati", true), ("Etc/GMT+12", false)])
        func anAllDayEventStartsInTheTimeZoneOfItsCalendar(timeZone: String, isSaved: Bool) async throws {
            try setToken("1")
            let event = #"{"id": "a", "start": {"date": "2027-12-31"}, "end": {"date": "2028-01-01"}}"#
            CalendarEndpoint.install(.page(.json(200, event), syncToken: "2", timeZone: timeZone))
            await makeService().syncAccounts(at: Self.now)
            #expect(try titles().isEmpty != isSaved)
        }

        /// Google then sends only the occurrences, each with a new ID.
        @Test func anEventThatStartsToRepeatIsReplacedByItsOccurrences() async throws {
            try addEvent("weekly")
            try setToken("1")
            let time = #"{"dateTime": "2026-12-31T07:00:00Z"}"#
            let occurrence = #"{"id": "weekly_1", "recurringEventId": "weekly", "summary": "First", "start": \#(time)}"#
            CalendarEndpoint.install(.page(.json(200, occurrence), syncToken: "2"))
            await makeService().syncAccounts(at: Self.now)
            #expect(try titles() == ["First"])
        }

        /// Google can name the former series on its cancelled occurrences. The event that stays has the series' ID.
        @Test(arguments: [false, true])
        func aSeriesThatBecomesOneEventKeepsIt(cancelledFirst: Bool) async throws {
            try addEvent("weekly_1")
            try setToken("1")
            let event = CalendarEndpoint.Reply.event(id: "weekly", title: "Once")
            let cancelled = CalendarEndpoint.Reply.json(
                200, #"{"id": "weekly_1", "status": "cancelled", "recurringEventId": "weekly"}"#)
            CalendarEndpoint.install(
                cancelledFirst ? .page(cancelled, event, syncToken: "2") : .page(event, cancelled, syncToken: "2"))
            await makeService().syncAccounts(at: Self.now)
            #expect(try titles() == ["Once"])
        }

        /// Recorded from Google, and shortened: a weekly series moved from 10:00 to 11:00.
        @Test func movingASeriesLeavesOnlyItsNewOccurrences() async throws {
            for id in ["chronosync1_20270103T030000Z", "chronosync1_20270117T030000Z"] { try addEvent(id) }
            try setToken("1")
            CalendarEndpoint.install(try .recorded("series-moved"))
            await makeService().syncAccounts(at: Self.now)
            let events = try context.fetch(FetchDescriptor<CalendarEvent>())
            #expect(events.map(\.externalID) == ["chronosync1_20270103T040000Z"])
        }

        @Test func aMeetingDeletedWhileChangesLoadStaysDeleted() async throws {
            let deleted = try addEvent("event1")
            try setToken("1")
            let held = HeldReply()
            CalendarEndpoint.install(.held(held, .page(.event(), syncToken: "2")))
            let sync = Task { await makeService().syncAccounts(at: Self.now) }
            try await held.waitForRequest()
            context.delete(deleted)
            try context.save()
            held.release()
            await sync.value
            #expect(try titles().isEmpty)
        }

        @Test func aRefusedTokenLeadsToAFullSync() async throws {
            try addEvent("gone")
            try setToken("1")
            CalendarEndpoint.install(.error(410), .page(), .page(.event(title: "Kept"), syncToken: "2"))
            await makeService().syncAccounts(at: Self.now)
            #expect(tokensSent() == ["1", nil, nil])
            #expect(try titles() == ["Kept"])
            #expect(account.syncToken == "2")
            #expect(account.lastFullSyncAt == Self.now)
        }

        @Test func aFullSyncIsDueAfterExactlyADay() async throws {
            try setToken("1", age: Self.day - 1)
            CalendarEndpoint.install(.page(syncToken: "1"), .page(), .page(syncToken: "2"))
            let service = makeService()
            await service.syncAccounts(at: Self.now)
            #expect(tokensSent() == ["1"])
            await service.syncAccounts(at: Self.now + 1)
            #expect(tokensSent() == ["1", nil, nil])
        }

        /// The views reload after every save.
        @Test func aSyncWithoutChangesIsSavedEveryTenMinutes() async throws {
            try setToken("1")
            CalendarEndpoint.install(.page(syncToken: "2"), .page(syncToken: "3"))
            let service = makeService()
            await service.syncAccounts(at: Self.now + 599)
            #expect(account.syncToken == "1" && account.eventsLoadedAt == Self.now)
            await service.syncAccounts(at: Self.now + 600)
            #expect(account.syncToken == "3" && account.eventsLoadedAt == Self.now + 600)
        }

        // MARK: Overlapping syncs

        /// Otherwise the first sync's older answer could arrive last and win.
        @Test func syncingDuringASyncWaitsForItInsteadOfAskingAgain() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(
                .held(held, .page()), .page(.event(title: "Old")), .page(), .page(.event(title: "New")))
            let service = makeService()
            let first = Task { await service.syncAccounts() }
            try await held.waitForRequest()
            // Immediate, so it has started before the first answer arrives.
            let second = Task.immediate { await service.syncAccounts() }
            held.release()
            await first.value
            await second.value
            // One sync is two requests.
            #expect(CalendarEndpoint.requests.count == 2)

            await service.syncAccounts()
            #expect(try titles() == ["New"])
        }

        /// The running sync may have asked Google before the meeting was created.
        @Test func syncingAgainWaitsForTheRunningSyncThenAsksOnce() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(
                .held(held, .page()), .page(.event(title: "Old")), .page(), .page(.event(title: "New")))
            let service = makeService()
            let running = Task { await service.syncAccounts() }
            try await held.waitForRequest()
            // Immediate, so both are waiting before the first answer arrives.
            let again = [
                Task.immediate { await service.syncAgain(account.key) },
                Task.immediate { await service.syncAgain(account.key) },
            ]
            held.release()
            await running.value
            for task in again { await task.value }

            #expect(CalendarEndpoint.requests.count == 4)
            #expect(try titles() == ["New"])
        }

        @Test func syncingRepeatedlyStopsWhenCancelled() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(
                .page(), .page(.event(title: "First")), .page(), .page(.event(title: "Second")),
                .held(held, .page()), .page(.event(title: "Third")))
            let service = makeService()
            let loop = Task { await service.syncRepeatedly(every: .milliseconds(1)) }
            try await held.waitForRequest()
            loop.cancel()
            held.release()
            await loop.value

            #expect(CalendarEndpoint.requests.count == 6)
            // The sync in progress still finishes.
            #expect(try titles() == ["Third"])
        }

        @Test func cancelledEventsAreRemovedOrNotSaved() async throws {
            try addEvent("saved")
            CalendarEndpoint.install(.page(), .page(.cancelled(id: "saved"), .cancelled(id: "unsaved")))
            await makeService().syncAccounts()
            #expect(try titles().isEmpty)
        }

        @Test func everyEventIsSavedExceptYourOwnThatYouDeclined() async throws {
            CalendarEndpoint.install(
                .page(.event(id: "a", title: "Ours, in two months")),
                .page(
                    .event(id: "b", title: "Ours, no link", meet: nil),
                    .event(id: "c", title: "Ours, declined", response: "declined"),
                    .event(id: "d", title: "Theirs", isCreatedByChrono: false, response: "needsAction"),
                    .event(id: "e", title: "Theirs, no link", meet: nil, isCreatedByChrono: false),
                    .event(id: "f", title: "Theirs, link pending", meet: "pending", isCreatedByChrono: false),
                    .event(id: "g", title: "Theirs, declined", isCreatedByChrono: false, response: "declined")))
            await makeService().syncAccounts()
            #expect(
                try titles() == [
                    "Ours, in two months", "Ours, no link", "Theirs", "Theirs, declined", "Theirs, link pending",
                    "Theirs, no link",
                ])

            let events = try context.fetch(FetchDescriptor<CalendarEvent>())
            #expect(events.filter(\.canDelete).count == 2)
            let theirs = try #require(events.first { $0.title == "Theirs" })
            #expect(events.filter(\.isCreatedByChrono).count == 2)
            #expect(!theirs.isCreatedByChrono)
            #expect(theirs.organizerEmail == "boss@example.com")
            #expect(theirs.meetingState == .ready)
        }

        /// The second value is what Google sends besides the ID and times.
        @Test(arguments: [
            (
                CalendarEvent.Kind.meeting,
                #""attendees": [{"email": "a@example.com", "self": true}, {"email": "b@b.co"}]"#
            ),
            (.meeting, #""hangoutLink": "https://meet.google.com/abc-defg-hij""#),
            (.meeting, #""conferenceData": {"createRequest": {"status": {"statusCode": "pending"}}}"#),
            (.birthday, #""eventType": "birthday""#),
            (.other, #""eventType": "default""#),
            (.other, #""eventType": "focusTime""#),
            (.other, #""conferenceData": {"createRequest": {"status": {"statusCode": "failure"}}}"#),
            // Made in chrono.
            (
                .meeting,
                #""conferenceData": {"createRequest": {"status": {"statusCode": "failure"}}}, "#
                    + #""extendedProperties": {"private": {"createdBy": "meeting-invite-app"}}"#
            ),
            // Only you and a room.
            (
                .other,
                #""attendees": [{"email": "a@example.com", "self": true}, {"email": "r@b.co", "resource": true}]"#
            ),
        ])
        func guestsALinkOrChronoMakeAnEventAMeeting(kind: CalendarEvent.Kind, fields: String) async throws {
            let times = #""start": {"date": "2026-12-31"}, "end": {"date": "2027-01-01"}"#
            CalendarEndpoint.install(
                .page(), .page(.json(200, #"{"id": "a", \#(times), \#(fields)}"#), .event(id: "b")))
            await makeService().syncAccounts()
            // Another context reads what was saved, not what is in memory.
            let events = try ModelContext(container).fetch(FetchDescriptor<CalendarEvent>())
            #expect(events.first { $0.externalID == "a" }?.kind == kind)
        }

        @Test func anAllDayEventIsSavedWithItsFirstAndLastDay() async throws {
            // Saved by an older version, which kept midnight instead of the days.
            try addEvent("a").isAllDay = true
            try context.save()
            let days = #""start": {"date": "2026-12-31"}, "end": {"date": "2027-01-03"}"#
            CalendarEndpoint.install(
                .page(),
                .page(.json(200, #"{"id": "a", "organizer": {"self": true}, \#(days)}"#), .event(id: "b")))
            await makeService().syncAccounts()
            // Another context reads what was saved, not what is in memory.
            let events = try ModelContext(container).fetch(CalendarEvent.bySoonest)
            let allDay = try #require(events.first)
            #expect(allDay.firstDay == "2026-12-31" && allDay.lastDay == "2027-01-02")
            #expect(allDay.isAllDay && allDay.start == nil && allDay.end == nil)
            let timed = try #require(events.last)
            #expect(!timed.isAllDay && timed.firstDay == nil && timed.lastDay == nil)
            #expect(timed.start != nil && timed.end != nil)
        }

        @Test func notesAndSecureAttachmentsAreSavedAndLaterRemoved() async throws {
            func event(_ extras: String) -> CalendarEndpoint.Reply {
                .json(
                    200,
                    #"{"id": "a", "extendedProperties": {"private": {"createdBy": "meeting-invite-app"}}\#(extras)}"#)
            }
            let extras = #"""
                , "description": "<b>Agenda</b>", "attachments": [
                {"title": "Tasks", "fileUrl": "https://docs.google.com/document/d/doc1/edit", "fileId": "doc1"},
                {"title": "PDF", "fileUrl": "https://example.com/a.pdf", "fileId": ""},
                {"title": "App", "fileUrl": "file:///Applications/Calculator.app"}, {"title": "Broken", "fileUrl": ""}]
                """#
            CalendarEndpoint.install(.page(), .page(event(extras)), .page(), .page(event("")))
            await makeService().syncAccounts()
            // Another context reads what was saved, not what is in memory.
            let saved = try #require(try ModelContext(container).fetch(CalendarEvent.bySoonest).first)
            #expect(saved.notes == "<b>Agenda</b>")
            #expect(saved.attachments.map(\.title) == ["Tasks", "PDF"])
            #expect(saved.attachments.map(\.fileID) == ["doc1", nil])

            await makeService().syncAccounts()
            let updated = try #require(try ModelContext(container).fetch(CalendarEvent.bySoonest).first)
            #expect(updated.notes == nil && updated.attachments.isEmpty)
        }

        @Test func savedInvitationsStayOnceDeclinedOrWithoutALink() async throws {
            CalendarEndpoint.install(
                .page(),
                .page(.event(id: "a", isCreatedByChrono: false), .event(id: "b", isCreatedByChrono: false)),
                .page(),
                .page(
                    .event(id: "a", isCreatedByChrono: false, response: "declined"),
                    .event(id: "b", meet: nil, isCreatedByChrono: false)))
            await makeService().syncAccounts()
            #expect(try titles() == ["Sync", "Sync"])
            await makeService().syncAccounts()
            let events = try context.fetch(FetchDescriptor<CalendarEvent>())
            #expect(Set(events.map(\.externalID)) == ["a", "b"])
            #expect(events.first { $0.externalID == "a" }?.isDeclined() == true)
            #expect(events.first { $0.externalID == "b" }?.meetingURL == nil)
        }

        /// Recorded from Google: a series with one declined occurrence.
        @Test func yourAnswerToEachOccurrenceIsSaved() async throws {
            CalendarEndpoint.install(.page(), try .recorded("series-occurrences-one-declined"))
            await makeService().syncAccounts()
            // Another context reads what was saved, not what is in memory.
            let events = try ModelContext(container).fetch(CalendarEvent.bySoonest)
            #expect(events.map(\.ownResponse) == [.needsAction, .declined, .needsAction])
            for event in events {
                #expect(event.selfAttendeeEmail == "a@example.com")
                #expect(event.recurringEventID == "chronorsvps1")
                #expect(event.iCalUID == "chronorsvps1@google.com")
            }
        }

        @Test func meetingsGoogleNoLongerReturnsAreRemoved() async throws {
            let other = Account(provider: .google, externalID: "2", email: "b@example.com")
            try addEvent("gone")
            try addEvent("theirs", to: other)
            CalendarEndpoint.install(.page(), .page(.event(title: "Kept")))
            // The other account fails, so its meetings stay.
            await makeService { account, _ in
                if account.email == "b@example.com" { throw URLError(.userAuthenticationRequired) }
                return "token"
            }.syncAccounts()
            #expect(try titles() == ["Kept", "Saved theirs"])
            #expect(other.eventsLoadedAt == nil)
        }

        /// Whether Google fails on the second request or on a later page of it.
        @Test(arguments: [
            [CalendarEndpoint.Reply.page(.event(title: "Renamed")), .error(503)],
            [.page(), .page(.event(title: "Renamed"), next: "2"), .error(503)],
        ])
        func aFailedPageChangesNothing(replies: [CalendarEndpoint.Reply]) async throws {
            try addEvent("event1")
            try addEvent("event2")
            CalendarEndpoint.install(replies)
            await makeService().syncAccounts()
            #expect(CalendarEndpoint.requests.count == replies.count)
            #expect(try titles() == ["Saved event1", "Saved event2"])
            #expect(account.eventsLoadedAt == nil)
        }

        @Test func anAccountIsMarkedAsFailedUntilItsNextSuccessfulSync() async throws {
            CalendarEndpoint.install(.failure(.notConnectedToInternet), .page(), .page())
            let service = makeService()
            await service.syncAccounts()
            #expect(service.failedKeys == [account.key])
            await service.syncAccounts()
            #expect(service.failedKeys.isEmpty)
        }

        /// The account changed during the sync, so Google may be fine.
        @Test func aCancelledSyncIsNotAFailure() async throws {
            let service = makeService { _, _ in throw CancellationError() }
            await service.syncAccounts()
            #expect(service.failedKeys.isEmpty)
        }

        @Test func meetingsCreatedOrDeletedDuringASyncStayThatWay() async throws {
            let deleted = try addEvent("event1")
            try await sync(.page(.event())) {
                context.delete(deleted)
                try addEvent("created")
            }
            #expect(try titles() == ["Saved created"])
        }

        @Test func anAccountRemovedDuringItsSyncStaysRemoved() async throws {
            try await sync(.page(.event())) {
                context.delete(account)
                try context.save()
            }
            #expect(try titles().isEmpty)
            #expect(try context.fetchCount(FetchDescriptor<Account>()) == 0)
        }
    }
}
