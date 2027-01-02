import Foundation

/// Google Calendar's REST API, for the primary calendar of whichever account the access token belongs to.
struct CalendarAPI: Sendable {
    /// Marks the events chrono created. Renaming it would hide the existing ones.
    static let createdBy = "meeting-invite-app"

    var session = URLSession.shared

    /// Emails the guests.
    func createEvent(_ payload: EventPayload, accessToken: String) async -> CreateResult {
        let url = Self.eventsURL.appending(queryItems: [
            URLQueryItem(name: "conferenceDataVersion", value: "1"), URLQueryItem(name: "sendUpdates", value: "all"),
        ])
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONEncoder().encode(payload)
            return .created(try await send(request, accessToken: accessToken))
        } catch let response as ErrorResponse where response.status == 409 {
            // Google already has this ID, most likely from an earlier try.
            let existing = try? await getEvent(id: payload.id, accessToken: accessToken)
            return existing.map(CreateResult.created) ?? .unconfirmed(response)
        } catch let response as ErrorResponse {
            return response.status >= 500 ? .unconfirmed(response) : .notCreated(response)
        } catch let error as URLError where Self.unreachable.contains(error.code) {
            return .notCreated(nil)
        } catch {
            return .unconfirmed(nil)
        }
    }

    /// The request can't have reached Google.
    private static let unreachable: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
    ]

    /// Nil if the calendar doesn't have it.
    func getEvent(id: String, accessToken: String) async throws -> ProviderEvent? {
        do {
            return try await send(URLRequest(url: Self.eventsURL.appending(path: id)), accessToken: accessToken)
        } catch let response as ErrorResponse where response.status == 404 {
            return nil
        }
    }

    /// The events in `window`, and the one-off meetings chrono created after it. Can include cancelled ones.
    func listEvents(in window: Range<Date>, accessToken: String) async throws -> SyncReply {
        // Google compares `timeMin` with an event's end and `timeMax` with its start,
        // so an event that is running at the end of the window is in both answers.
        let later = try await listPages(
            [
                URLQueryItem(name: "privateExtendedProperty", value: "createdBy=\(Self.createdBy)"),
                URLQueryItem(name: "timeMin", value: window.upperBound.ISO8601Format()),
            ], accessToken: accessToken)
        let current = try await listPages(
            Self.syncQuery + [
                URLQueryItem(name: "timeMin", value: window.lowerBound.ISO8601Format()),
                URLQueryItem(name: "timeMax", value: window.upperBound.ISO8601Format()),
            ], accessToken: accessToken)
        let currentIDs = Set(current.events.map(\.id))
        // Without `singleEvents`, Google returns a repeating event with its first date, which can be long past,
        // and only the occurrences someone changed. All occurrences in the window are in `current`.
        let onlyLater = later.events.filter { !$0.isPartOfSeries && !currentIDs.contains($0.id) }
        // Not the other request's token, because Google allows no `privateExtendedProperty` with one.
        return SyncReply(
            events: onlyLater + current.events, syncToken: current.syncToken, timeZone: current.timeZone)
    }

    /// Only the events that changed since Google gave `syncToken`. They can be outside its window.
    func listChanges(since syncToken: String, accessToken: String) async throws -> SyncReply {
        try await listPages(
            Self.syncQuery + [URLQueryItem(name: "syncToken", value: syncToken)], accessToken: accessToken)
    }

    /// The options that a full sync's window request shares with the requests for changes, as Google asks. Only the
    /// dates differ, because Google doesn't accept them with a token.
    private static let syncQuery = [
        URLQueryItem(name: "singleEvents", value: "true"),
        // Google requires it with a token, to say which events are gone.
        URLQueryItem(name: "showDeleted", value: "true"),
        // The most Google allows, because a year of events would otherwise take many requests.
        URLQueryItem(name: "maxResults", value: "2500"),
    ]

    private func listPages(_ query: [URLQueryItem], accessToken: String) async throws -> SyncReply {
        let fields = "nextPageToken,nextSyncToken,timeZone,items(\(ProviderEvent.listResponseFields))"
        let url = Self.eventsURL.appending(queryItems: query + [URLQueryItem(name: "fields", value: fields)])
        var events: [ProviderEvent] = []
        var page: EventPage
        var pageItems: [URLQueryItem] = []
        repeat {
            page = try await send(URLRequest(url: url.appending(queryItems: pageItems)), accessToken: accessToken)
            // Google can send an empty page before the last one.
            events += page.items ?? []
            pageItems = [URLQueryItem(name: "pageToken", value: page.nextPageToken)]
        } while page.nextPageToken != nil
        return SyncReply(
            events: events, syncToken: page.nextSyncToken,
            timeZone: page.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current)
    }

    /// Emails the guests a cancellation. Succeeds if the event is already gone.
    func deleteEvent(id: String, accessToken: String) async throws {
        let url = Self.eventsURL.appending(path: id)
            .appending(queryItems: [URLQueryItem(name: "sendUpdates", value: "all")])
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        do {
            _ = try await data(for: request, accessToken: accessToken)
        } catch let response as ErrorResponse where [404, 410].contains(response.status) {
            return
        }
    }

    /// Changes only the account's own answer, to the meeting or series with this ID.
    func reply(_ response: CalendarEvent.Guest.Response, to id: String, accessToken: String) async throws {
        // Read first, because Google deletes the comment unless it is sent back.
        let event = try await getEvent(id: id, accessToken: accessToken)
        guard let you = event?.attendees?.first(where: { $0.isSelf == true }), let email = you.email else {
            throw ReplyError.notInvited
        }
        // Google documents "all" as notifying every guest. In tests with real accounts, it emailed the organizer and
        // no other guest, and the other values emailed nobody.
        let url = Self.eventsURL.appending(path: id)
            .appending(queryItems: [URLQueryItem(name: "sendUpdates", value: "all")])
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            ReplyPayload(attendees: [.init(email: email, responseStatus: response.rawValue, comment: you.comment)]))
        do {
            _ = try await data(for: request, accessToken: accessToken)
        } catch let response as ErrorResponse where response.status >= 500 {
            throw ReplyError.unconfirmed
        } catch let error as URLError where !Self.unreachable.contains(error.code) {
            throw ReplyError.unconfirmed
        }
    }

    private static let eventsURL = URL(string: "https://www.googleapis.com/calendar/v3/calendars/primary/events")!

    private func send<Reply: Decodable>(_ request: URLRequest, accessToken: String) async throws -> Reply {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Reply.self, from: try await data(for: request, accessToken: accessToken))
    }

    private func data(for request: URLRequest, accessToken: String) async throws -> Data {
        var request = request
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(status) else { throw ErrorResponse(status: status, body: data) }
        return data
    }
}

extension CalendarAPI {
    /// Every page together.
    struct SyncReply {
        let events: [ProviderEvent]
        /// For `listChanges`.
        let syncToken: String?
        /// The calendar's, which can differ from the Mac's.
        let timeZone: TimeZone
    }

    enum CreateResult {
        case created(ProviderEvent)
        /// Google refused it. Nil if the request never reached Google.
        case notCreated(ErrorResponse?)
        /// It may exist, so look for it before sending again. Nil if no readable reply came back.
        case unconfirmed(ErrorResponse?)
    }

    enum ReplyError: Error {
        /// Google has no such event, or you aren't one of its guests.
        case notInvited
        /// Google may have the reply.
        case unconfirmed
    }

    /// The JSON body of a reply, with Google's field names.
    struct ReplyPayload: Codable, Equatable {
        /// Without this, Google would remove the guests who aren't in `attendees`.
        var attendeesOmitted = true
        let attendees: [Attendee]

        struct Attendee: Codable, Equatable {
            let email: String
            let responseStatus: String
            let comment: String?
        }
    }

    private struct EventPage: Decodable {
        let items: [ProviderEvent]?
        let nextPageToken: String?
        /// Only on the last page.
        let nextSyncToken: String?
        let timeZone: String?
    }

    /// What `createEvent` sends for this draft. Nil while the draft has no day or time.
    static func getEventPayload(_ draft: EventDraft) -> EventPayload? {
        guard let start = draft.start, let end = draft.end else { return nil }
        return EventPayload(
            id: draft.eventID,
            summary: draft.trimmedTitle,
            start: .init(start, in: draft.timeZone),
            end: .init(end, in: draft.timeZone),
            attendees: draft.guests.map(EventPayload.Attendee.init),
            conferenceData: .init(createRequest: .init(requestId: draft.eventID)))
    }

    /// The JSON body of a create request, with Google's field names.
    struct EventPayload: Encodable {
        let id: String
        let summary: String
        let start: Time
        let end: Time
        let attendees: [Attendee]
        let extendedProperties = ExtendedProperties()
        let conferenceData: ConferenceData

        struct Time: Encodable {
            /// Includes the UTC offset, because a local time happens twice when clocks go back.
            let dateTime: String
            let timeZone: String

            init(_ date: Date, in timeZone: TimeZone) {
                dateTime = date.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone))
                self.timeZone = timeZone.identifier
            }
        }

        struct Attendee: Encodable {
            let email: String
        }

        struct ExtendedProperties: Encodable {
            let `private` = ["createdBy": CalendarAPI.createdBy]
        }

        struct ConferenceData: Encodable {
            let createRequest: CreateRequest
        }

        struct CreateRequest: Encodable {
            let requestId: String
            let conferenceSolutionKey = ["type": "hangoutsMeet"]
        }
    }
}

extension CalendarAPI {
    /// Any reply from Google other than success.
    struct ErrorResponse: LocalizedError {
        let status: Int
        /// Google's own code and message, if it gave them.
        let reason: String?
        let message: String?

        init(status: Int, body: Data) {
            self.status = status
            let error = try? JSONDecoder().decode(ErrorBody.self, from: body).error
            reason = error?.errors?.first?.reason
            message = error?.message
        }

        var isRateLimit: Bool {
            status == 429 || status == 403 && ["rateLimitExceeded", "userRateLimitExceeded"].contains(reason)
        }

        var errorDescription: String? {
            if isRateLimit { return "Google is getting too many requests. Wait a minute, then try again." }
            if status == 401 { return "Google didn't accept the sign-in. Try again, or reconnect the account." }
            return message ?? "Google Calendar replied with error \(status)."
        }
    }

    private struct ErrorBody: Decodable {
        let error: Details

        struct Details: Decodable {
            let message: String?
            let errors: [Reason]?
        }

        struct Reason: Decodable {
            let reason: String?
        }
    }
}
