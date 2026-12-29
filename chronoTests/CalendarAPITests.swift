import Foundation
import Testing

extension GoogleTests {
    struct CalendarAPITests {
        private let api = CalendarAPI(session: CalendarEndpoint.session())

        private func payload(zone: String, day: DateComponents, hour: Int) throws -> CalendarAPI.EventPayload {
            var draft = EventDraft()
            draft.title = " Sync "
            draft.guestText = "ana@example.com"
            draft.day = day
            draft.time = DateComponents(hour: hour, minute: 30)
            draft.timeZone = try #require(TimeZone(identifier: zone))
            return try #require(CalendarAPI.getEventPayload(draft))
        }

        @Test func createSendsTheWholeMeeting() async throws {
            CalendarEndpoint.install(.event())
            let payload = try payload(
                zone: "Asia/Jakarta", day: DateComponents(year: 2026, month: 12, day: 31), hour: 14)
            _ = await api.createEvent(payload, accessToken: "token")

            let request = try #require(CalendarEndpoint.requests.first)
            #expect(request.method == "POST")
            #expect(
                request.url.absoluteString
                    == "https://www.googleapis.com/calendar/v3/calendars/primary/events"
                    + "?conferenceDataVersion=1&sendUpdates=all")
            #expect(request.authorization == "Bearer token")
            #expect(payload.id.wholeMatch(of: /[a-v0-9]{32}/) != nil)
            let expected: NSDictionary = [
                "id": payload.id,
                "summary": "Sync",
                "start": ["dateTime": "2026-12-31T14:30:00+07:00", "timeZone": "Asia/Jakarta"],
                "end": ["dateTime": "2026-12-31T15:00:00+07:00", "timeZone": "Asia/Jakarta"],
                "attendees": [["email": "ana@example.com"]],
                "extendedProperties": ["private": ["createdBy": "meeting-invite-app"]],
                "conferenceData": [
                    "createRequest": [
                        "requestId": payload.id, "conferenceSolutionKey": ["type": "hangoutsMeet"],
                    ]
                ],
            ]
            #expect(try JSONSerialization.jsonObject(with: request.body) as? NSDictionary == expected)
        }

        @Test func theChosenEndIsSent() throws {
            var draft = EventDraft()
            draft.day = DateComponents(year: 2026, month: 12, day: 31)
            draft.time = DateComponents(hour: 14, minute: 30)
            draft.timeZone = try #require(TimeZone(identifier: "Asia/Jakarta"))
            draft.endDay = DateComponents(year: 2027, month: 1, day: 1)
            draft.endTime = DateComponents(hour: 9, minute: 5)
            #expect(CalendarAPI.getEventPayload(draft)?.end.dateTime == "2027-01-01T09:05:00+07:00")
        }

        @Test(arguments: [
            (CalendarEndpoint.Reply.error(400), false, Int?(400)),
            (.failure(.notConnectedToInternet), false, nil),
            (.error(503), true, 503),
            (.failure(.timedOut), true, nil),
            (.json(200, "{"), true, nil),
            // The stub then fails the lookup.
            (.error(409), true, 409),
        ])
        func aFailedCreateSaysWhetherTheEventMayExist(
            reply: CalendarEndpoint.Reply, mayExist: Bool, status: Int?
        ) async throws {
            CalendarEndpoint.install(reply)
            let payload = try payload(
                zone: "Asia/Jakarta", day: DateComponents(year: 2026, month: 12, day: 31), hour: 14)
            switch await api.createEvent(payload, accessToken: "token") {
            case .created: Issue.record("Nothing was created")
            case .notCreated(let response): #expect(!mayExist && response?.status == status)
            case .unconfirmed(let response): #expect(mayExist && response?.status == status)
            }
        }

        @Test func deleteTellsTheGuests() async throws {
            CalendarEndpoint.install(.json(204, ""))
            try await api.deleteEvent(id: "event1", accessToken: "token")

            let request = try #require(CalendarEndpoint.requests.first)
            #expect(request.method == "DELETE")
            #expect(
                request.url.absoluteString
                    == "https://www.googleapis.com/calendar/v3/calendars/primary/events/event1?sendUpdates=all")
            #expect(request.authorization == "Bearer token")
        }

        private func listEvents() async throws -> [ProviderEvent] {
            let start = Date(timeIntervalSince1970: 1_798_675_200)
            return try await api.listEvents(from: start, to: start.addingTimeInterval(86400), accessToken: "token")
        }

        private func queries() -> [[String: String]] {
            CalendarEndpoint.requests.map { request in
                let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
            }
        }

        @Test func listAsksForEverythingInTheWindowAndOnlyItsOwnEventsAfterIt() async throws {
            CalendarEndpoint.install(.page(.event(id: "later")), .page(.event(id: "current")))
            #expect(try await listEvents().map(\.id) == ["later", "current"])
            #expect(
                queries() == [
                    [
                        "privateExtendedProperty": "createdBy=meeting-invite-app", "showDeleted": "true",
                        "timeMin": "2027-01-01T00:00:00Z",
                    ],
                    [
                        "singleEvents": "true", "showDeleted": "true", "timeMin": "2026-12-31T00:00:00Z",
                        "timeMax": "2027-01-01T00:00:00Z",
                    ],
                ])
        }

        @Test func listReadsEveryPage() async throws {
            CalendarEndpoint.install(
                .page(), .page(.event(id: "a"), next: "2"), .page(next: "3"), .page(.cancelled(id: "b")))
            let events = try await listEvents()
            #expect(events.map(\.id) == ["a", "b"])
            #expect(events.map(\.isCancelled) == [false, true])
            #expect(queries().map { $0["pageToken"] } == [nil, nil, "2", "3"])
            #expect(queries().dropFirst().allSatisfy { $0["singleEvents"] == "true" })
        }

        /// Google returns an event that is running at the end of the window both times.
        @Test func anEventInBothAnswersIsListedOnceAsLastReported() async throws {
            CalendarEndpoint.install(.page(.event(title: "Old")), .page(.event(title: "New")))
            #expect(try await listEvents().map(\.summary) == ["New"])
        }

        /// After the window, Google returns the repeating event itself and the occurrences someone changed.
        @Test func repeatingEventsAreListedOnlyInTheWindow() async throws {
            CalendarEndpoint.install(
                .page(
                    .json(200, #"{"id": "series", "recurrence": ["RRULE:FREQ=WEEKLY"]}"#),
                    .json(200, #"{"id": "series_9", "recurringEventId": "series"}"#)),
                .page(.json(200, #"{"id": "series_1", "recurringEventId": "series"}"#)))
            #expect(try await listEvents().map(\.id) == ["series_1"])
        }

        @Test func onlySecureLinksAreUsed() async throws {
            func event(_ url: String) -> CalendarEndpoint.Reply {
                let entry = #"{"entryPointType": "video", "uri": "\#(url)"}"#
                return .json(200, #"{"id": "a", "conferenceData": {"entryPoints": [\#(entry)]}}"#)
            }
            CalendarEndpoint.install(
                .page(), .page(event("https://example.com/room"), event("file:///Applications/Calculator.app")))
            #expect(
                try await listEvents().map(\.meetingURL) == [URL(string: "https://example.com/room"), nil])
        }

        /// One that can't be read would make the whole load fail.
        @Test func anAllDayEventStartsAtMidnight() async throws {
            CalendarEndpoint.install(
                .page(),
                .page(.json(200, #"{"id": "a", "start": {"date": "2026-12-31"}, "end": {"date": "2027-01-01"}}"#)))
            let events = try await listEvents()
            let midnight = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 31))
            #expect(events.first?.start?.date == midnight)
            #expect(events.first?.isAllDay == true)
        }

        /// New York's clocks go back from 02:00 to 01:00 on 1 November 2026, so 01:00 happens twice.
        @Test func theEndKeepsItsPlaceWhenClocksGoBack() throws {
            let payload = try payload(
                zone: "America/New_York", day: DateComponents(year: 2026, month: 11, day: 1), hour: 1)
            #expect(payload.start.dateTime == "2026-11-01T01:30:00-04:00")
            #expect(payload.end.dateTime == "2026-11-01T01:00:00-05:00")
        }
    }
}
