import Foundation
import SwiftData

/// An event as Google last reported it.
@Model
final class CalendarEvent {
    /// The account's key plus Google's event ID, because two accounts can hold the same event.
    @Attribute(.unique) private(set) var key: String
    var account: Account?
    var title: String
    var start: Date
    var end: Date
    var guests: [Guest]
    var state: State
    /// Nil if the event has no Meet link and none was requested.
    var meetState: MeetState?
    var meetURL: URL?
    var calendarURL: URL?

    init(
        account: Account, externalID: String, title: String, start: Date, end: Date, guests: [Guest] = [],
        state: State = .confirmed, meetState: MeetState? = nil, meetURL: URL? = nil, calendarURL: URL? = nil
    ) {
        key = "\(account.key):\(externalID)"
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

    /// Soonest first. The key keeps meetings that start together in a steady order.
    static var bySoonest: FetchDescriptor<CalendarEvent> {
        FetchDescriptor(sortBy: [SortDescriptor(\.start), SortDescriptor(\.key)])
    }
}
