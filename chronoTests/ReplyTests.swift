import Foundation
import SwiftData
import Testing

extension GoogleTests {
    /// Answering invitations, from the click to what is saved.
    @MainActor
    struct ReplyTests {
        /// Holds back one access token, so a sync and a reply can overlap. `HeldReply` holds back every request.
        @MainActor
        private final class TokenGate {
            private var isClosed = false
            private var waiting: CheckedContinuation<Void, Never>?

            /// Starts `work` and returns once it waits for its token.
            func hold(_ work: @escaping @MainActor () async -> Void) async -> Task<Void, Never> {
                isClosed = true
                let task = Task { await work() }
                while waiting == nil { await Task.yield() }
                return task
            }

            func getToken() async -> String {
                if isClosed {
                    isClosed = false
                    await withCheckedContinuation { waiting = $0 }
                }
                return "token"
            }

            func release() { waiting?.resume() }
        }

        private let container: ModelContainer
        private let account = Account(provider: .google, externalID: "1", email: "a@example.com")
        private let calendarSync: CalendarSyncService
        private let gate = TokenGate()

        init() throws {
            container = try ModelContainer(
                for: Account.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            container.mainContext.insert(account)
            let api = CalendarAPI(session: CalendarEndpoint.session())
            calendarSync = CalendarSyncService(container: container, api: api) { [gate] _, _ in await gate.getToken() }
            CalendarEndpoint.install()
        }

        private func addInvitation(
            _ id: String = "event1", seriesID: String? = nil, response: CalendarEvent.Guest.Response = .needsAction
        ) throws -> CalendarEvent {
            let event = CalendarEvent(
                account: account, externalID: id, title: "Sync", start: .now, end: .now.addingTimeInterval(1800),
                guests: [CalendarEvent.Guest(email: account.email, response: response)], isOrganizer: false,
                recurringEventID: seriesID, selfAttendeeEmail: account.email)
            container.mainContext.insert(event)
            try container.mainContext.save()
            return event
        }

        nonisolated private static let invitation = CalendarEndpoint.Reply.event(
            isCreatedByChrono: false, response: "needsAction")

        /// Google's copy of an invitation.
        private func google(_ id: String = "event1", answer response: String) -> CalendarEndpoint.Reply {
            .event(id: id, isCreatedByChrono: false, response: response)
        }

        /// Compares with requests that Google accepted.
        @Test(arguments: [
            // Google's copy, the request, the answer, the series, and the ID it must go to.
            ("invitation-with-comment", "standalone-reply-request", "accepted", nil, "chronorsvp1"),
            (
                "occurrence-reply-response", "occurrence-reply-request", "declined", nil,
                "chronorsvps1_20270109T140000Z"
            ),
            ("series", "series-reply-request", "accepted", "chronorsvps1", "chronorsvps1"),
        ])
        func aReplySendsOnlyYourAnswerAndKeepsItsComment(
            copy: String, request: String, answer: String, seriesID: String?, targetID: String
        ) async throws {
            let id = seriesID == nil ? targetID : "chronorsvps1_20270108T140000Z"
            let event = try addInvitation(id, seriesID: "chronorsvps1")
            CalendarEndpoint.install(try .recorded(copy), .json(200, "{}"), .page(), .page())
            let response = try #require(CalendarEvent.Guest.Response(rawValue: answer))
            await calendarSync.reply(response, to: event, for: seriesID == nil ? .thisMeeting : .everyMeeting)

            let requests = CalendarEndpoint.requests.prefix(2)
            #expect(requests.map(\.method) == ["GET", "PATCH"])
            #expect(requests.map(\.url.lastPathComponent) == [targetID, targetID])
            #expect(requests.last?.url.query() == "sendUpdates=all")
            let decode = { try JSONDecoder().decode(CalendarAPI.ReplyPayload.self, from: $0) }
            let expected = try decode(Data(contentsOf: Fixture.url(request, "json")))
            #expect(try decode(try #require(requests.last).body) == expected)
        }

        @Test func anAnswerStaysPendingWhileASyncBringsTheOldOne() async throws {
            let event = try addInvitation()
            let reply = await gate.hold { await calendarSync.reply(.accepted, to: event, for: .thisMeeting) }
            CalendarEndpoint.install(
                .page(), .page(google(answer: "needsAction")), google(answer: "needsAction"), .json(200, "{}"))
            await calendarSync.syncAccounts()
            #expect(event.ownResponse == .needsAction)
            #expect(event.pendingResponse(in: calendarSync.pendingReplies) == .accepted)

            gate.release()
            await reply.value
            #expect(event.ownResponse == .accepted)
            #expect(calendarSync.pendingReplies.isEmpty)
        }

        @Test func aSyncThatFinishesLastCannotBringBackTheOldAnswer() async throws {
            let event = try addInvitation()
            let sync = await gate.hold { await calendarSync.syncAccounts() }
            CalendarEndpoint.install(
                google(answer: "needsAction"), .json(200, "{}"), .page(), .page(google(answer: "needsAction")))
            let reply = Task { await calendarSync.reply(.accepted, to: event, for: .thisMeeting) }
            while CalendarEndpoint.methods.last != "PATCH" { try await Task.sleep(for: .milliseconds(5)) }
            gate.release()
            await sync.value
            await reply.value
            #expect(CalendarEndpoint.requests.count == 4)
            #expect(event.ownResponse == .accepted)
        }

        @Test func aSeriesTakesOneReplyAtATimeAndShowsItOnlyOnTheOpenMeeting() async throws {
            let first = try addInvitation("s_1", seriesID: "s")
            let second = try addInvitation("s_2", seriesID: "s", response: .declined)
            let held = HeldReply()
            CalendarEndpoint.install(
                google("s", answer: "needsAction"), .held(held, .json(200, "{}")), .page(),
                .page(google("s_1", answer: "accepted"), google("s_2", answer: "accepted")))
            let reply = Task { await calendarSync.reply(.accepted, to: first, for: .everyMeeting) }
            try await held.waitForRequest()
            #expect(second.pendingResponse(in: calendarSync.pendingReplies) == nil)
            await calendarSync.reply(.tentative, to: second, for: .thisMeeting)
            #expect(CalendarEndpoint.requests.count == 2)

            held.release()
            await reply.value
            // Also the one that had its own answer.
            #expect([first, second].map(\.ownResponse) == [.accepted, .accepted])
        }

        @Test func aFailedRefreshAfterASeriesReplyIsNoFailedReply() async throws {
            let event = try addInvitation("s_1", seriesID: "s")
            CalendarEndpoint.install(google("s", answer: "needsAction"), .json(200, "{}"), .error(500))
            await calendarSync.reply(.accepted, to: event, for: .everyMeeting)
            #expect(calendarSync.failedReplies.isEmpty)
            #expect(calendarSync.failedKeys == [account.key])
            #expect(calendarSync.pendingReplies.isEmpty)
            // Google confirmed the series, not this meeting.
            #expect(event.ownResponse == .needsAction)
        }

        /// Google's answers to reading the event and to changing it.
        @Test(arguments: [
            ([CalendarEndpoint.Reply.failure(.timedOut)], ReplyScope.thisMeeting, "wasn’t sent. Check your connection"),
            ([.error(500, message: "Backend error.")], .thisMeeting, "wasn’t sent. Backend error."),
            ([.error(404)], .thisMeeting, "wasn’t sent. You’re no longer invited"),
            ([.event()], .everyMeeting, "Try “Only this meeting”"),
            ([invitation, .failure(.notConnectedToInternet)], .thisMeeting, "wasn’t sent. Check your connection"),
            ([invitation, .failure(.timedOut)], .thisMeeting, "may have been sent"),
            ([invitation, .error(503)], .everyMeeting, "may have been sent"),
            ([invitation, .error(403, message: "Not allowed.")], .thisMeeting, "wasn’t sent. Not allowed."),
        ])
        func aFailedReplyKeepsTheLastAnswerAndSaysWhy(
            replies: [CalendarEndpoint.Reply], scope: ReplyScope, reason: String
        ) async throws {
            let event = try addInvitation(seriesID: "s", response: .tentative)
            CalendarEndpoint.install(replies + [Self.invitation, .json(200, "{}")])
            await calendarSync.reply(.accepted, to: event, for: scope)
            #expect(calendarSync.failedReplies[event.key]?.reason.contains(reason) == true)
            #expect(event.ownResponse == .tentative)
            #expect(calendarSync.pendingReplies.isEmpty)

            await calendarSync.reply(.accepted, to: event, for: .thisMeeting)
            #expect(calendarSync.failedReplies.isEmpty)
            #expect(event.ownResponse == .accepted)
        }

        @Test(arguments: [(ReplyScope.thisMeeting, true), (.everyMeeting, false)])
        func aSyncClearsTheErrorOnlyIfItShowsThatTheReplyArrived(scope: ReplyScope, isCleared: Bool) async throws {
            let event = try addInvitation(seriesID: "s")
            CalendarEndpoint.install(
                Self.invitation, .error(503), .page(), .page(Self.invitation), .page(),
                .page(google(answer: "accepted")))
            await calendarSync.reply(.accepted, to: event, for: scope)
            await calendarSync.syncAccounts()
            #expect(calendarSync.failedReplies.count == 1)
            await calendarSync.syncAccounts()
            #expect(event.ownResponse == .accepted)
            #expect(calendarSync.failedReplies.isEmpty == isCleared)
        }

        /// Reading the removed event would crash.
        @Test func theAccountCanGoWhileAReplyIsSent() async throws {
            let event = try addInvitation()
            let held = HeldReply()
            CalendarEndpoint.install(google(answer: "needsAction"), .held(held, .json(200, "{}")))
            let reply = Task { await calendarSync.reply(.accepted, to: event, for: .thisMeeting) }
            try await held.waitForRequest()
            container.mainContext.delete(account)
            try container.mainContext.save()
            held.release()
            await reply.value
            #expect(calendarSync.pendingReplies.isEmpty)
        }
    }
}
