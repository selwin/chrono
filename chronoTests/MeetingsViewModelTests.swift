import Foundation
import SwiftData
import Testing

extension GoogleTests {
    @MainActor
    struct MeetingsViewModelTests {
        private let container: ModelContainer
        private let account = Account(provider: .google, externalID: "1", email: "a@example.com")
        private let event: CalendarEvent

        init() throws {
            container = try ModelContainer(
                for: Account.self, CalendarEvent.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            event = CalendarEvent(account: account, externalID: "event1", title: "Sync", start: .now, end: .now)
            let other = CalendarEvent(account: account, externalID: "event2", title: "Other", start: .now, end: .now)
            for event in [event, other] { container.mainContext.insert(event) }
            try container.mainContext.save()
            CalendarEndpoint.install()
        }

        private func makeViewModel(
            getAccessToken: @escaping MeetingsViewModel.GetAccessToken = { _ in "token" }
        ) -> MeetingsViewModel {
            MeetingsViewModel(
                container: container, api: CalendarAPI(session: CalendarEndpoint.session()),
                getAccessToken: getAccessToken)
        }

        private func titles() throws -> [String] {
            try container.mainContext.fetch(CalendarEvent.bySoonest).map(\.title)
        }

        /// 404 and 410 mean the event is already gone.
        @Test(arguments: [CalendarEndpoint.Reply.json(204, ""), .error(404), .error(410)])
        func deletingRemovesOnlyThatMeeting(reply: CalendarEndpoint.Reply) async throws {
            CalendarEndpoint.install(reply)
            let viewModel = makeViewModel()
            await viewModel.delete(event)
            #expect(CalendarEndpoint.requests.map(\.url.lastPathComponent) == ["event1"])
            #expect(viewModel.errorMessage == nil)
            #expect(try titles() == ["Other"])
        }

        @Test func aFailedDeleteKeepsTheMeetingAndCanBeRetried() async throws {
            CalendarEndpoint.install(.error(403, reason: "forbidden", message: "Not allowed."), .json(204, ""))
            let viewModel = makeViewModel()
            await viewModel.delete(event)
            #expect(viewModel.errorMessage?.contains("Not allowed.") == true)
            #expect(try titles().contains("Sync"))

            await viewModel.delete(event)
            #expect(viewModel.errorMessage == nil)
            #expect(try titles() == ["Other"])
        }

        @Test func anAccountGoogleRefusesIsNamed() async throws {
            let viewModel = makeViewModel { account in
                account.state = .needsReconnect
                throw URLError(.userAuthenticationRequired)
            }
            await viewModel.delete(event)
            #expect(viewModel.errorMessage?.contains("a@example.com needs reconnecting") == true)
            #expect(CalendarEndpoint.requests.isEmpty)
            #expect(try titles().contains("Sync"))
        }

        /// Reading the removed event would crash.
        @Test func theRowStaysUntilGoogleAnswersEvenIfTheAccountGoes() async throws {
            let reply = HeldReply()
            CalendarEndpoint.install(.held(reply, .json(204, "")))
            let viewModel = makeViewModel()
            let deletion = Task { await viewModel.delete(event) }
            try await reply.waitForRequest()
            #expect(viewModel.deletingKeys == [event.key])
            #expect(try titles().contains("Sync"))

            // A second click sends nothing.
            await viewModel.delete(event)
            #expect(CalendarEndpoint.methods == ["DELETE"])

            container.mainContext.delete(account)
            try container.mainContext.save()
            reply.release()
            await deletion.value
            #expect(viewModel.errorMessage == nil)
            #expect(viewModel.deletingKeys.isEmpty)
        }
    }
}
