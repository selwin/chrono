import Foundation
import Synchronization

/// Stands in for Google Calendar and keeps every request.
/// Shared by every test, so suites using it belong in `GoogleTests`.
final class CalendarEndpoint: StubEndpoint {
    struct Request {
        let method: String
        let url: URL
        let authorization: String?
        let body: Data
    }

    enum Reply: Sendable {
        case json(Int, String)
        case failure(URLError.Code)
        /// Waits until the test releases it.
        indirect case held(HeldReply, Reply)
    }

    private struct State {
        var replies: [Reply] = []
        var requests: [Request] = []
    }

    private static let state = Mutex(State())

    static var requests: [Request] { state.withLock { $0.requests } }
    static var methods: [String] { requests.map(\.method) }
    static var queries: [[String: String]] {
        requests.map { request in
            let items = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }
    }

    /// Used in order. Any request after them fails.
    static func install(_ replies: Reply...) { install(replies) }

    static func install(_ replies: [Reply]) {
        state.withLock { $0 = State(replies: replies) }
    }

    override static func reply(to request: URLRequest, body: Data) throws -> (status: Int, body: Data) {
        var reply = state.withLock { state -> Reply? in
            state.requests.append(
                Request(
                    method: request.httpMethod ?? "", url: request.url!,
                    authorization: request.value(forHTTPHeaderField: "Authorization"), body: body))
            return state.replies.isEmpty ? nil : state.replies.removeFirst()
        }
        if case .held(let held, let heldReply) = reply {
            held.hold()
            reply = heldReply
        }
        switch reply {
        case .json(let status, let json): return (status, Data(json.utf8))
        case .failure(let code): throw URLError(code)
        case .held, nil: throw URLError(.resourceUnavailable)
        }
    }
}

extension CalendarEndpoint.Reply {
    /// Google's reply for an event. `meet` is the link's status code, or nil if none was requested.
    /// Someone else organizes it unless chrono created it. `response` is the account's own, if it is a guest.
    static func event(
        id: String = "event1", title: String = "Sync", meet: String? = "success", hasHangoutLink: Bool = true,
        isCreatedByChrono: Bool = true, response: String? = nil,
        start: Date = Date(timeIntervalSince1970: 1_798_700_400)
    ) -> Self {
        let url = "https://meet.google.com/abc-defg-hij"
        let link = meet == "success" && hasHangoutLink ? #""hangoutLink": "\#(url)","# : ""
        let entryPoints =
            meet == "success"
            ? #", "entryPoints": [{"entryPointType": "phone", "uri": "tel:+1-555-0100"}, "#
                + #"{"entryPointType": "video", "uri": "\#(url)"}]"# : ""
        let conference =
            meet.map {
                #""conferenceData": {"createRequest": {"status": {"statusCode": "\#($0)"}}\#(entryPoints)},"#
            } ?? ""
        let origin =
            isCreatedByChrono
            ? #""organizer": {"email": "a@example.com", "self": true}, "#
                + #""extendedProperties": {"private": {"createdBy": "meeting-invite-app"}},"#
            : #""organizer": {"email": "boss@example.com"},"#
        let me =
            response.map { #", {"email": "a@example.com", "self": true, "responseStatus": "\#($0)"}"# } ?? ""
        return .json(
            200,
            """
            {
              "id": "\(id)", "status": "confirmed", "summary": "\(title)", \(link) \(conference) \(origin)
              "htmlLink": "https://www.google.com/calendar/event?eid=1",
              "start": {"dateTime": "\(start.ISO8601Format())", "timeZone": "Asia/Jakarta"},
              "end": {"dateTime": "\((start + 1800).ISO8601Format())", "timeZone": "Asia/Jakarta"},
              "attendees": [{"email": "ana@example.com", "responseStatus": "accepted"}\(me)]
            }
            """)
    }

    /// One page of a list. Each item is an `event` reply or `cancelled`.
    /// Google sends the sync token only on the last page.
    static func page(
        _ items: Self..., next: String? = nil, syncToken: String? = nil, timeZone: String = "Asia/Jakarta"
    ) -> Self {
        let bodies = items.compactMap { item in
            if case .json(_, let body) = item { body } else { nil }
        }
        let token =
            (next.map { #", "nextPageToken": "\#($0)""# } ?? "")
            + (syncToken.map { #", "nextSyncToken": "\#($0)""# } ?? "")
        return .json(200, #"{"timeZone": "\#(timeZone)", "items": [\#(bodies.joined(separator: ","))]\#(token)}"#)
    }

    /// With only the fields Google guarantees.
    static func cancelled(id: String) -> Self {
        .json(200, #"{"id": "\#(id)", "status": "cancelled"}"#)
    }

    static func error(_ status: Int, reason: String = "", message: String = "") -> Self {
        .json(
            status,
            #"{"error": {"code": \#(status), "message": "\#(message)", "errors": [{"reason": "\#(reason)"}]}}"#)
    }
}
