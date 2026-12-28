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
            CalendarEndpoint.install(.held(held, reply))
            let sync = Task { await makeService().syncAccounts() }
            try await held.waitForRequest()
            try change()
            held.release()
            await sync.value
        }

        @Test func syncingAgainUpdatesTheSameMeeting() async throws {
            CalendarEndpoint.install(
                .page(.event(title: "Sync", meet: "pending")), .page(.event(title: "Renamed")))
            await makeService().syncAccounts()
            let event = try #require(try context.fetch(CalendarEvent.bySoonest).first)
            #expect(event.meetState == .pending)
            await makeService().syncAccounts()

            #expect(try titles() == ["Renamed"])
            // Views hold on to the first one.
            #expect(event.title == "Renamed")
            #expect(event.meetState == .ready)
            #expect(event.account?.key == account.key)
            #expect(account.eventsLoadedAt != nil)
        }

        /// Otherwise the first sync's older answer could arrive last and win.
        @Test func syncingDuringASyncWaitsForItInsteadOfAskingAgain() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(.held(held, .page(.event(title: "Old"))), .page(.event(title: "New")))
            let service = makeService()
            let first = Task { await service.syncAccounts() }
            try await held.waitForRequest()
            // Immediate, so it has started before the first answer arrives.
            let second = Task.immediate { await service.syncAccounts() }
            held.release()
            await first.value
            await second.value
            #expect(CalendarEndpoint.requests.count == 1)

            await service.syncAccounts()
            #expect(try titles() == ["New"])
        }

        /// The running sync may have asked Google before the meeting was created.
        @Test func syncingAgainWaitsForTheRunningSyncThenAsksOnce() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(.held(held, .page(.event(title: "Old"))), .page(.event(title: "New")))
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

            #expect(CalendarEndpoint.requests.count == 2)
            #expect(try titles() == ["New"])
        }

        @Test func syncingRepeatedlyStopsWhenCancelled() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(
                .page(.event(title: "First")), .page(.event(title: "Second")),
                .held(held, .page(.event(title: "Third"))))
            let service = makeService()
            let loop = Task { await service.syncRepeatedly(every: .milliseconds(1)) }
            try await held.waitForRequest()
            loop.cancel()
            held.release()
            await loop.value

            #expect(CalendarEndpoint.requests.count == 3)
            // The sync in progress still finishes.
            #expect(try titles() == ["Third"])
        }

        @Test func onlySavedMeetingsBecomeCancelled() async throws {
            let event = try addEvent("saved")
            CalendarEndpoint.install(.page(.cancelled(id: "saved"), .cancelled(id: "unsaved")))
            await makeService().syncAccounts()
            #expect(try context.fetchCount(FetchDescriptor<CalendarEvent>()) == 1)
            #expect(event.state == .cancelled)
            #expect(event.start == nil)
        }

        @Test func meetingsGoogleNoLongerReturnsAreRemoved() async throws {
            let other = Account(provider: .google, externalID: "2", email: "b@example.com")
            try addEvent("gone")
            try addEvent("theirs", to: other)
            CalendarEndpoint.install(.page(.event(title: "Kept")))
            // The other account fails, so its meetings stay.
            await makeService { account, _ in
                if account.email == "b@example.com" { throw URLError(.userAuthenticationRequired) }
                return "token"
            }.syncAccounts()
            #expect(try titles() == ["Kept", "Saved theirs"])
            #expect(other.eventsLoadedAt == nil)
        }

        @Test func aFailedPageChangesNothing() async throws {
            try addEvent("event1")
            try addEvent("event2")
            CalendarEndpoint.install(.page(.event(title: "Renamed"), next: "2"), .error(503))
            await makeService().syncAccounts()
            #expect(CalendarEndpoint.requests.count == 2)
            #expect(try titles() == ["Saved event1", "Saved event2"])
            #expect(account.eventsLoadedAt == nil)
        }

        @Test func anAccountIsMarkedAsFailedUntilItsNextSuccessfulSync() async throws {
            CalendarEndpoint.install(.failure(.notConnectedToInternet), .page())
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
