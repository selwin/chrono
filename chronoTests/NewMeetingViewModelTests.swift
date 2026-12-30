import Foundation
import SwiftData
import Testing

extension GoogleTests {
    @MainActor
    final class NewMeetingViewModelTests {
        private let container: ModelContainer
        private let defaultsName = "chronoTests-\(UUID())"
        private lazy var viewModel = makeViewModel()
        private var createdFrom: [String] = []

        init() throws {
            container = try ModelContainer(
                for: Account.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            CalendarEndpoint.install()
        }

        isolated deinit { UserDefaults().removePersistentDomain(forName: defaultsName) }

        /// Its draft is ready to send.
        private func makeViewModel(
            parser: any EventParser = RegexEventParser(),
            getAccessToken: @escaping GetAccessToken = { account, _ in "token-\(account.email)" }
        ) -> NewMeetingViewModel {
            let viewModel = NewMeetingViewModel(
                container: container, api: CalendarAPI(session: CalendarEndpoint.session()), parser: parser,
                defaults: UserDefaults(suiteName: defaultsName)!, linkDelays: [.zero, .zero, .zero],
                onCreate: { [unowned self] in createdFrom.append($0) },
                getAccessToken: getAccessToken)
            viewModel.draft.title = "Sync"
            viewModel.draft.addGuest("ana@example.com")
            let tomorrow = Date.now.addingTimeInterval(86400)
            viewModel.draft.day = viewModel.draft.calendar.dateComponents([.year, .month, .day], from: tomorrow)
            viewModel.draft.time = DateComponents(hour: 14, minute: 0)
            return viewModel
        }

        @discardableResult
        private func addAccount(_ id: String, _ email: String, state: Account.State = .connected) -> Account {
            let account = Account(provider: .google, externalID: id, email: email)
            account.state = state
            container.mainContext.insert(account)
            return account
        }

        /// The account the form shows.
        private func sender(of viewModel: NewMeetingViewModel) throws -> Account? {
            let accounts = try container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\Account.email)]))
            return viewModel.sender(from: accounts)
        }

        /// Clicks Create, once the form has read the prompt.
        private func create() async throws {
            await viewModel.fillFromPrompt()
            await viewModel.create(from: try sender(of: viewModel)?.key)
        }

        private func events() throws -> [CalendarEvent] {
            try container.mainContext.fetch(CalendarEvent.bySoonest)
        }

        @Test func createSavesGooglesReplyAndStartsANewDraft() async throws {
            addAccount("1", "a@example.com")
            let id = viewModel.draft.id
            CalendarEndpoint.install(.event(title: "From Google"))

            try await create()
            #expect(viewModel.errorMessage == nil)
            let event = try #require(try events().first)
            #expect(event.key == "google:1:event1")
            #expect(event.title == "From Google")
            #expect(event.start == (try Date("2026-12-31T07:00:00Z", strategy: .iso8601)))
            #expect(event.end == event.start?.addingTimeInterval(1800))
            #expect(event.guests == [CalendarEvent.Guest(email: "ana@example.com", response: .accepted)])
            #expect(event.meetingURL?.absoluteString == "https://meet.google.com/abc-defg-hij")
            #expect(event.calendarURL != nil)
            #expect(viewModel.draft.id != id)
            #expect(viewModel.draft.title.isEmpty)
            #expect(createdFrom == ["google:1"])
        }

        private func contacts() throws -> [Contact] {
            try container.mainContext.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.key)]))
        }

        private func pastInvites() throws -> [PastInvite] {
            try container.mainContext.fetch(FetchDescriptor())
        }

        @Test func onlyACreatedMeetingSavesItsGuests() async throws {
            addAccount("1", "a@example.com")
            viewModel.draft.title = " Design sync "
            viewModel.draft.addGuest("Budi@example.com")
            let start = try #require(viewModel.draft.start)
            CalendarEndpoint.install(.error(429), .failure(.timedOut), .event(title: "Edited in Google"))
            // Refused, then unconfirmed.
            for _ in 1...2 {
                try await create()
                #expect(try contacts().isEmpty)
                #expect(try pastInvites().isEmpty)
            }

            // Try again finds the meeting.
            try await create()
            #expect(try contacts().map(\.key) == ["google:1:ana@example.com", "google:1:budi@example.com"])
            #expect(try contacts().map(\.email) == ["ana@example.com", "budi@example.com"])
            let invites = try pastInvites()
            #expect(invites.count == 1)
            let invite = try #require(invites.first)
            #expect(invite.key == "google:1:event1")
            #expect(invite.title == "Design sync")
            #expect(invite.guestEmails == ["ana@example.com", "budi@example.com"])
            #expect(invite.startsAt == start)
        }

        @Test func aMeetingWithoutGuestsIsNotAPastInvite() async throws {
            addAccount("1", "a@example.com")
            viewModel.draft.removeGuest("ana@example.com")
            CalendarEndpoint.install(.event())
            try await create()
            #expect(try events().count == 1)
            #expect(try pastInvites().isEmpty)
        }

        @Test func invitingSomeoneFromAppleContactsMakesThemAPastGuest() async throws {
            addAccount("1", "a@example.com")
            let people = AddressBook.People([AddressBook.Person(name: "Budi Santoso", email: "budi@example.com")])
            func suggestions(for typed: String) throws -> [GuestSuggestion] {
                viewModel.draft.guestText = typed
                return GuestSuggester(contacts: try contacts(), senderAccountKey: nil, people: people)
                    .matches(for: viewModel.draft)
            }

            let suggestion = try #require(try suggestions(for: "budi san").first)
            #expect(!suggestion.isPastGuest)
            viewModel.draft.removeGuest("ana@example.com")
            viewModel.draft.addGuest(suggestion.email)
            viewModel.draft.guestText = ""
            #expect(try contacts().isEmpty)

            CalendarEndpoint.install(.event())
            try await create()
            #expect(try contacts().map(\.key) == ["google:1:budi@example.com"])
            #expect(
                try suggestions(for: "budi") == [
                    .init(email: "budi@example.com", name: "Budi Santoso", isPastGuest: true)
                ])
        }

        @Test func invitingSomeoneAgainKeepsOneContactPerAccount() async throws {
            let account = addAccount("1", "a@example.com")
            let other = addAccount("2", "b@example.com")
            let longAgo = Date(timeIntervalSince1970: 0)
            for account in [account, other] {
                container.mainContext.insert(
                    Contact(account: account, email: "ANA@example.com", invitedAt: longAgo))
            }
            try container.mainContext.save()

            CalendarEndpoint.install(.event())
            viewModel.pickedAccountKey = account.key
            try await create()
            #expect(try contacts().map(\.key) == ["google:1:ana@example.com", "google:2:ana@example.com"])
            #expect(try contacts().map { $0.lastInvitedAt > longAgo } == [true, false])
            #expect(try contacts().map(\.createdAt) == [longAgo, longAgo])

            // Removing the account removes only its own contacts.
            container.mainContext.delete(account)
            try container.mainContext.save()
            #expect(try contacts().map(\.key) == ["google:2:ana@example.com"])
        }

        @Test(arguments: [
            ("success", CalendarEvent.MeetingState.ready, String?("https://meet.google.com/abc-defg-hij")),
            ("failure", .failed, nil),
        ])
        func aPendingLinkIsFetchedUntilGoogleDecides(
            result: String, state: CalendarEvent.MeetingState, url: String?
        ) async throws {
            addAccount("1", "a@example.com")
            // Being offline for one request doesn't end the wait.
            CalendarEndpoint.install(
                .event(meet: "pending"), .event(meet: "pending"), .failure(.notConnectedToInternet),
                .event(meet: result))
            try await create()
            let event = try #require(try events().first)
            #expect(event.meetingState == .pending)

            try await waitUntil { event.meetingState != .pending }
            #expect(event.meetingState == state)
            #expect(event.meetingURL?.absoluteString == url)
            #expect(CalendarEndpoint.methods == ["POST", "GET", "GET", "GET"])
            #expect(CalendarEndpoint.requests.last?.url.path() == "/calendar/v3/calendars/primary/events/event1")
        }

        @Test func theVideoEntryPointIsUsedWithoutAHangoutLink() async throws {
            addAccount("1", "a@example.com")
            CalendarEndpoint.install(.event(hasHangoutLink: false))
            try await create()
            let event = try #require(try events().first)
            #expect(event.meetingState == .ready)
            #expect(event.meetingURL?.absoluteString == "https://meet.google.com/abc-defg-hij")
        }

        private func addMeeting(
            _ id: String, from account: Account, endsIn seconds: TimeInterval = 3600,
            meetingState: CalendarEvent.MeetingState = .pending
        ) {
            container.mainContext.insert(
                CalendarEvent(
                    account: account, externalID: id, title: id, start: .now,
                    end: .now.addingTimeInterval(seconds), meetingState: meetingState))
        }

        @Test func pendingLinksAreCheckedAgainWithOneTokenPerAccount() async throws {
            let account = addAccount("1", "a@example.com")
            addMeeting("pending1", from: account)
            addMeeting("pending2", from: account)
            addMeeting("failed", from: account, meetingState: .failed)
            addMeeting("ended", from: account, endsIn: -60)
            var tokens = 0
            viewModel = makeViewModel { _, _ in
                tokens += 1
                return "token"
            }
            CalendarEndpoint.install(.event(), .event())
            await viewModel.checkPendingLinks()

            #expect(tokens == 1)
            #expect(Set(CalendarEndpoint.requests.map(\.url.lastPathComponent)) == ["pending1", "pending2"])
            #expect(try events().filter { $0.meetingState == .ready }.count == 2)
        }

        @Test func removingAnAccountWhileItsLinkIsPendingDoesNotBringItBack() async throws {
            let account = addAccount("1", "a@example.com")
            addMeeting("pending", from: account)
            try container.mainContext.save()
            let reply = HeldReply()
            CalendarEndpoint.install(.held(reply, .event()))
            let check = Task { await viewModel.checkPendingLinks() }
            try await reply.waitForRequest()
            container.mainContext.delete(account)
            try container.mainContext.save()
            reply.release()
            await check.value

            #expect(try events().isEmpty)
        }

        /// Gives up after 5 seconds.
        private func waitUntil(_ condition: () -> Bool) async throws {
            for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
            #expect(condition())
        }

        @Test func theLastAccountUsedIsRememberedWhileItWorks() async throws {
            addAccount("1", "a@example.com", state: .needsReconnect)
            addAccount("2", "b@example.com")
            let last = addAccount("3", "c@example.com")
            #expect(try sender(of: viewModel)?.email == "b@example.com")

            CalendarEndpoint.install(.event())
            viewModel.pickedAccountKey = last.key
            try await create()
            #expect(CalendarEndpoint.requests.map(\.authorization) == ["Bearer token-c@example.com"])
            #expect(try sender(of: makeViewModel())?.email == "c@example.com")

            // The next draft on the same view model must not be stuck with it either.
            last.state = .needsReconnect
            #expect(try sender(of: viewModel)?.email == "b@example.com")
        }

        @Test func creatingNeedsAnAccount() async throws {
            try await create()
            #expect(viewModel.errorMessage?.contains("No account") == true)
            #expect(CalendarEndpoint.requests.isEmpty)
        }

        /// The start can pass while the form is open.
        @Test func aDraftThatExpiredIsNotSent() async throws {
            addAccount("1", "a@example.com")
            viewModel.draft.day = DateComponents(year: 2020, month: 1, day: 1)
            try await create()
            #expect(viewModel.errorMessage?.contains("Check the details") == true)
            #expect(CalendarEndpoint.requests.isEmpty)
        }

        /// Text fields write back unchanged text when they get the focus.
        @Test func onlyARealEditClearsTheError() async throws {
            try await create()
            let title = viewModel.draft.title
            viewModel.draft.title = title
            #expect(viewModel.errorMessage != nil)

            viewModel.draft.title = "Edited"
            #expect(viewModel.errorMessage == nil)
        }

        @Test func pickedTimeZonesAreRemembered() {
            for city in ["Asia/Tokyo", "Asia/Seoul", "Europe/London", "Europe/Paris", "Asia/Seoul", "Asia/Dubai"] {
                viewModel.pickTimeZone(TimeZone(identifier: city)!)
            }
            #expect(viewModel.draft.timeZone.identifier == "Asia/Dubai")
            // After opening chrono again.
            #expect(makeViewModel().recentTimeZones.map(\.cityName) == ["Dubai", "Seoul", "Paris", "London"])
        }

        @Test func choosingAnotherSenderClearsTheError() async throws {
            addAccount("1", "a@example.com")
            let other = addAccount("2", "b@example.com")
            CalendarEndpoint.install(.error(429))
            try await create()
            #expect(viewModel.errorMessage != nil)

            viewModel.pickedAccountKey = other.key
            #expect(viewModel.errorMessage == nil)
        }

        @Test(arguments: [
            (CalendarEndpoint.Reply.error(403, reason: "rateLimitExceeded"), "too many requests"),
            (.error(429), "too many requests"),
            (.error(403, reason: "forbidden", message: "Not allowed."), "Not allowed."),
            (.failure(.notConnectedToInternet), "couldn't be reached"),
        ])
        func aRefusedMeetingKeepsTheDraft(reply: CalendarEndpoint.Reply, reason: String) async throws {
            addAccount("1", "a@example.com")
            let id = viewModel.draft.id
            CalendarEndpoint.install(reply, .event())
            try await create()
            #expect(viewModel.errorMessage?.contains(reason) == true)
            #expect(viewModel.draft.id == id)
            #expect(viewModel.state == .editing)
            #expect(try events().isEmpty)

            try await create()
            #expect(viewModel.errorMessage == nil)
            #expect(CalendarEndpoint.methods == ["POST", "POST"])
            #expect(try events().count == 1)
        }

        @Test func aRefusedSignInIsReportedAfterASecondTry() async throws {
            addAccount("1", "a@example.com")
            CalendarEndpoint.install(.error(401), .error(401))
            try await create()
            #expect(viewModel.errorMessage?.contains("didn't accept the sign-in") == true)
            #expect(viewModel.state == .editing)
            #expect(CalendarEndpoint.methods == ["POST", "POST"])
        }

        @Test(arguments: [
            CalendarEndpoint.Reply.failure(.timedOut), .failure(.networkConnectionLost), .error(503), .json(200, "{"),
        ])
        func anUnconfirmedMeetingIsLookedForBeforeCreatingIt(reply: CalendarEndpoint.Reply) async throws {
            addAccount("1", "a@example.com")
            let eventID = viewModel.draft.eventID
            CalendarEndpoint.install(reply, .failure(.timedOut), .event())
            try await create()
            #expect(viewModel.state == .unconfirmed)
            #expect(viewModel.errorMessage?.contains("couldn't confirm") == true)

            // The check itself can fail too.
            try await create()
            #expect(viewModel.state == .unconfirmed)

            try await create()
            #expect(viewModel.state == .editing)
            #expect(viewModel.errorMessage == nil)
            #expect(CalendarEndpoint.methods == ["POST", "GET", "GET"])
            #expect(CalendarEndpoint.requests.last?.url.lastPathComponent == eventID)
            #expect(try events().count == 1)
        }

        @Test func aMeetingGoogleNeverReceivedIsCreatedWithTheSameID() async throws {
            addAccount("1", "a@example.com")
            CalendarEndpoint.install(.failure(.timedOut), .error(404), .event())
            try await create()
            try await create()
            #expect(CalendarEndpoint.methods == ["POST", "GET", "POST"])
            // Parsed, because JSONEncoder doesn't keep the keys in a steady order.
            let sent = try [0, 2].map {
                try JSONSerialization.jsonObject(with: CalendarEndpoint.requests[$0].body) as? NSDictionary
            }
            #expect(sent[0] != nil)
            #expect(sent[0] == sent[1])
            #expect(try events().count == 1)
        }

        @Test func aTakenIDIsFetchedInsteadOfFailing() async throws {
            addAccount("1", "a@example.com")
            CalendarEndpoint.install(.error(409), .event())
            try await create()
            #expect(viewModel.errorMessage == nil)
            #expect(CalendarEndpoint.methods == ["POST", "GET"])
            #expect(try events().count == 1)
        }

        @Test func theDebugMenuLosesOneResponse() async throws {
            addAccount("1", "a@example.com")
            viewModel.losesNextResponse = true
            CalendarEndpoint.install(.event(), .event())
            try await create()
            #expect(viewModel.state == .unconfirmed)
            #expect(!viewModel.losesNextResponse)

            try await create()
            #expect(CalendarEndpoint.methods == ["POST", "GET"])
            #expect(try events().count == 1)
        }

        /// Asking another account would find nothing and create the meeting twice.
        @Test func onlyTheSameAccountCanSettleAnUnconfirmedMeeting() async throws {
            let account = addAccount("1", "a@example.com")
            addAccount("2", "b@example.com")
            CalendarEndpoint.install(.failure(.timedOut))
            try await create()
            container.mainContext.delete(account)
            try container.mainContext.save()

            try await create()
            #expect(CalendarEndpoint.methods == ["POST"])
            #expect(viewModel.errorMessage?.contains("discard the draft") == true)

            viewModel.discardDraft()
            #expect(viewModel.state == .editing)
            #expect(viewModel.errorMessage == nil)
            #expect(try sender(of: viewModel)?.email == "b@example.com")
        }

        @Test func anAccountGoogleRefusesIsNamed() async throws {
            addAccount("1", "a@example.com")
            viewModel = makeViewModel { account, _ in
                account.state = .needsReconnect
                throw URLError(.userAuthenticationRequired)
            }
            try await create()
            #expect(viewModel.errorMessage?.contains("a@example.com needs reconnecting") == true)
            #expect(CalendarEndpoint.requests.isEmpty)
        }

        @Test func nothingIsSentFromAnAccountRemovedBeforeSending() async throws {
            addAccount("1", "a@example.com")
            viewModel = makeViewModel { [container] account, _ in
                container.mainContext.delete(account)
                try container.mainContext.save()
                return "token"
            }
            let id = viewModel.draft.id
            try await create()
            #expect(viewModel.errorMessage?.contains("account was removed") == true)
            #expect(viewModel.state == .editing)
            #expect(viewModel.draft.id == id)
            #expect(CalendarEndpoint.requests.isEmpty)
        }

        @Test func aMeetingWhoseAccountWasRemovedWhileSendingIsReported() async throws {
            let account = addAccount("1", "a@example.com")
            try container.mainContext.save()
            let reply = HeldReply()
            CalendarEndpoint.install(.held(reply, .event()), .event())
            let creation = Task { try await create() }
            try await reply.waitForRequest()
            container.mainContext.delete(account)
            try container.mainContext.save()
            reply.release()
            try await creation.value
            #expect(viewModel.errorMessage?.contains("is in Google Calendar") == true)
            #expect(try events().isEmpty)

            // Connecting the account again saves the meeting without sending it twice.
            addAccount("1", "a@example.com")
            try await create()
            #expect(CalendarEndpoint.methods == ["POST", "GET"])
            #expect(viewModel.errorMessage == nil)
            #expect(try events().count == 1)
        }

        @Test func thePromptFillsInTheOtherFieldsAndStaysAsTyped() async {
            viewModel.discardDraft()
            viewModel.draft.prompt = "Retro  9am with budi@example.com"
            await viewModel.fillFromPrompt()
            #expect(viewModel.draft.prompt == "Retro  9am with budi@example.com")
            #expect(viewModel.draft.title == "Retro with budi@example.com")
            #expect(viewModel.draft.guests.isEmpty)
            #expect(viewModel.draft.time == DateComponents(hour: 9, minute: 0))
            #expect(viewModel.draft.day == nil)

            viewModel.draft.prompt = "Planning tomorrow"
            await viewModel.fillFromPrompt()
            #expect(viewModel.draft.title == "Planning")
            #expect(viewModel.draft.day != nil)
            #expect(viewModel.draft.time == nil)
        }

        private func type(_ prompt: String) async {
            viewModel.draft.prompt = prompt
            await viewModel.fillFromPrompt()
        }

        @Test func aManualTitleSurvivesLaterPrompts() async {
            viewModel.discardDraft()
            await type("Design sync tomorrow")
            viewModel.draft.setManualTitle("Design")

            // Even after the prompt has given the same title.
            await type("Design")
            await type("Design review at 14")
            viewModel.draft.restoreTitleIfCleared()
            #expect(viewModel.draft.title == "Design")
        }

        @Test func aClearedTitleComesBackWithoutChangingThePrompt() async {
            viewModel.discardDraft()
            await type("Design sync tomorrow")
            viewModel.draft.setManualTitle("Design")
            await type("Design review tomorrow")

            viewModel.draft.setManualTitle(" ")
            // Not at once, or another title couldn't be typed.
            #expect(viewModel.draft.title == " ")
            viewModel.draft.restoreTitleIfCleared()
            #expect(viewModel.draft.title == "Design review")
        }

        @Test func aNewDraftReadsTheSamePromptAgain() async {
            for _ in 1...2 {
                viewModel.discardDraft()
                viewModel.draft.prompt = "standup 9am"
                await viewModel.fillFromPrompt()
                #expect(viewModel.draft.time == DateComponents(hour: 9, minute: 0))
            }
        }

        /// Otherwise "tomorrow" would move when the form is opened again the next day.
        @Test func anUnchangedPromptIsNotReadAgain() async {
            let parser = PausedParser()
            viewModel = makeViewModel(parser: parser)
            viewModel.draft.prompt = "sync"
            let fill = Task { await viewModel.fillFromPrompt() }
            await parser.waitForRequests(1)
            parser.answer(0, EventParts())
            await fill.value
            await viewModel.fillFromPrompt()
            #expect(parser.requests.count == 1)
        }

        @Test func whatAParserInventsIsDropped() async {
            viewModel = makeViewModel(
                parser: StubParser { _ in
                    EventParts(day: "tomorrow", time: "9AM", duration: "2h", timeZone: "pst")
                })
            viewModel.discardDraft()
            viewModel.draft.prompt = "standup 9am"
            await viewModel.fillFromPrompt()
            #expect(viewModel.draft.day == nil)
            #expect(viewModel.draft.time == DateComponents(hour: 9, minute: 0))
            #expect(viewModel.draft.minutes == 60)
            #expect(viewModel.draft.timeZone == .current)
        }

        @Test func noParserCanReadWordsInsideAnAddress() async {
            viewModel = makeViewModel(parser: StubParser { _ in EventParts(day: "mon", time: "9am") })
            viewModel.discardDraft()
            viewModel.draft.prompt = "sync mon.9am@example.com"
            await viewModel.fillFromPrompt()
            #expect(viewModel.draft.day == nil)
            #expect(viewModel.draft.time == nil)
        }

        @Test func aFailingParserChangesNothingAndAllowsCreating() async throws {
            addAccount("1", "a@example.com")
            viewModel = makeViewModel(parser: StubParser { _ in throw URLError(.unknown) })
            viewModel.draft.prompt = "sync 9am"
            let draft = viewModel.draft
            await viewModel.fillFromPrompt()
            #expect(viewModel.draft == draft)

            CalendarEndpoint.install(.event())
            try await create()
            #expect(try events().count == 1)
        }

        @Test func aLateAnswerForAnOlderPromptIsIgnored() async {
            let parser = PausedParser()
            viewModel = makeViewModel(parser: parser)
            viewModel.discardDraft()
            viewModel.draft.prompt = "sync 9am"
            let old = Task { await viewModel.fillFromPrompt() }
            await parser.waitForRequests(1)
            viewModel.draft.prompt = "sync 10am"
            let new = Task { await viewModel.fillFromPrompt() }
            await parser.waitForRequests(2)

            parser.answer(1, EventParts(time: "10am"))
            await new.value
            parser.answer(0, EventParts(time: "9am"))
            await old.value
            #expect(viewModel.draft.time == DateComponents(hour: 10, minute: 0))
        }

        /// The day and time can still be the previous prompt's.
        @Test func nothingIsSentUntilThePromptIsRead() async throws {
            let account = addAccount("1", "a@example.com")
            let parser = PausedParser()
            viewModel = makeViewModel(parser: parser)
            viewModel.draft.prompt = "sync 9am"
            let fill = Task { await viewModel.fillFromPrompt() }
            await parser.waitForRequests(1)
            CalendarEndpoint.install(.event())
            await viewModel.create(from: account.key)
            #expect(CalendarEndpoint.requests.isEmpty)
            #expect(viewModel.state == .editing)

            parser.answer(0, EventParts(time: "9am"))
            await fill.value
            await viewModel.create(from: account.key)
            #expect(CalendarEndpoint.methods == ["POST"])
        }
    }
}

private struct StubParser: EventParser {
    let answer: @Sendable (String) async throws -> EventParts

    func parse(_ prompt: String) async throws -> EventParts { try await answer(prompt) }
}

/// Answers only when the test says so, in any order.
@MainActor
private final class PausedParser: EventParser {
    private(set) var requests: [CheckedContinuation<EventParts, Never>] = []

    func parse(_ prompt: String) async throws -> EventParts {
        await withCheckedContinuation { requests.append($0) }
    }

    func waitForRequests(_ count: Int) async {
        for _ in 0..<500 where requests.count < count { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(requests.count == count)
    }

    func answer(_ request: Int, _ parts: EventParts) { requests[request].resume(returning: parts) }
}
