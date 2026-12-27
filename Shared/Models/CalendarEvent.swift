import Foundation
import SwiftData

/// An event as Google last reported it.
@Model
final class CalendarEvent {
    #Index<CalendarEvent>([\.start])

    /// The account's key plus Google's event ID, because two accounts can hold the same event.
    @Attribute(.unique) private(set) var key: String
    var account: Account?
    var title: String
    /// Google can leave the times out of a cancelled event.
    var start: Date?
    var end: Date?
    var guests: [Guest]
    var state: State
    /// Nil if the event has no Meet link and none was requested.
    var meetState: MeetState?
    var meetURL: URL?
    var calendarURL: URL?

    init(
        account: Account, externalID: String, title: String, start: Date?, end: Date?, guests: [Guest] = [],
        state: State = .confirmed, meetState: MeetState? = nil, meetURL: URL? = nil, calendarURL: URL? = nil
    ) {
        key = Self.key(account, externalID)
        self.account = account
        self.title = title
        self.start = start
        self.end = end
        self.guests = guests
        self.state = state
        self.meetState = meetState
        self.meetURL = meetURL
        self.calendarURL = calendarURL
    }

    convenience init(account: Account, event: CalendarAPI.ProviderEvent) {
        self.init(
            account: account, externalID: event.id, title: event.summary ?? "(No title)",
            start: event.start?.date, end: event.end?.date,
            guests: (event.attendees ?? []).map {
                Guest(email: $0.email, response: $0.responseStatus.flatMap(Guest.Response.init) ?? .needsAction)
            },
            state: event.status.flatMap(State.init) ?? .confirmed, meetState: MeetState(event),
            meetURL: event.meetURL, calendarURL: event.htmlLink)
    }
}

extension CalendarEvent {
    /// Google calls this the event's status. Raw values are Google's, and are saved.
    enum State: String, Codable {
        case confirmed
        case tentative
        case cancelled
    }

    /// Raw values are saved, so don't rename them.
    enum MeetState: String, Codable {
        case pending
        case ready
        case failed

        /// Nil if Google neither has a link nor is making one, as when a Workspace turns Meet off.
        init?(_ event: CalendarAPI.ProviderEvent) {
            if event.meetURL != nil {
                self = .ready
                return
            }
            switch event.conferenceData?.createRequest?.status?.statusCode {
            case "pending": self = .pending
            case "failure": self = .failed
            default: return nil
            }
        }
    }

    struct Guest: Codable, Hashable {
        var email: String
        var response = Response.needsAction

        /// Raw values are Google's, and are saved.
        enum Response: String, Codable {
            case needsAction
            case accepted
            case declined
            case tentative
        }
    }

    static func key(_ account: Account, _ externalID: String) -> String {
        "\(account.key):\(externalID)"
    }

    /// Google's ID, the last part of `key`.
    var externalID: String { String(key[(key.lastIndex(of: ":").map(key.index(after:)) ?? key.startIndex)...]) }

    /// Meetings that ended before this are neither loaded nor listed.
    static func endTimeCutoff(at now: Date = .now) -> Date { now.addingTimeInterval(-24 * 60 * 60) }

    /// An account that can't sync keeps its saved meetings, so the list has to leave out the old ones itself.
    func isListed(at now: Date) -> Bool {
        guard let end else { return true }
        return end > Self.endTimeCutoff(at: now)
    }

    /// Soonest first. The key keeps meetings that start together in a steady order.
    static var bySoonest: FetchDescriptor<CalendarEvent> {
        FetchDescriptor(sortBy: [SortDescriptor(\.start), SortDescriptor(\.key)])
    }
}
