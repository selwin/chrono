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
    /// Nil means a meeting, saved by an older version and not synced since. Without the optional, reading one crashes.
    var kind: Kind?
    /// Nil for an all-day event. To cover those too, use `startDate(in:)` and `endDate(in:)`.
    var start: Date?
    var end: Date?
    var isAllDay: Bool = false
    /// The days of an all-day event, as in `PlainDay`. Nil if saved by an older version and not synced since. `start` and
    /// `end` are then midnight where the Mac was when it synced.
    var firstDay: String?
    /// The same as `firstDay` if it lasts one day.
    var lastDay: String?
    var guests: [Guest]
    var state: State
    /// Whether `meetingURL` is ready, unlike `state`, which is about the event itself.
    /// Nil if there is no link and none was requested.
    var meetingState: MeetingState?
    /// The link to join, whichever service it is for.
    var meetingURL: URL?
    var calendarURL: URL?
    // Both are true for meetings saved before these existed, because chrono had created them all.
    var isCreatedByChrono: Bool = true
    var isOrganizer: Bool = true
    var organizerEmail: String?
    /// One occurrence of a repeating event.
    var isRecurringOccurrence: Bool = false
    /// The series' Google ID, for replying to all of it. Set for the same meetings as `isRecurringOccurrence`,
    /// but nil if saved by an older version and not synced since.
    var recurringEventID: String?
    /// The guest Google marked as this account. Your answer is that guest's.
    var selfAttendeeEmail: String?
    /// The same for every occurrence of a series, and in every guest's calendar.
    var iCalUID: String?
    /// What Google calls the description, as it sent it. Can contain HTML.
    var notes: String?
    var attachments: [Attachment] = []

    init(
        account: Account, externalID: String, title: String, kind: Kind = .meeting, start: Date? = nil,
        end: Date? = nil, firstDay: String? = nil, lastDay: String? = nil, guests: [Guest] = [],
        state: State = .confirmed, meetingState: MeetingState? = nil, meetingURL: URL? = nil,
        calendarURL: URL? = nil, isCreatedByChrono: Bool = true, isOrganizer: Bool = true,
        organizerEmail: String? = nil, isRecurringOccurrence: Bool = false,
        recurringEventID: String? = nil, selfAttendeeEmail: String? = nil, iCalUID: String? = nil,
        notes: String? = nil, attachments: [Attachment] = []
    ) {
        key = Self.key(account, externalID)
        self.account = account
        self.title = title
        self.kind = kind
        self.start = start
        self.end = end
        isAllDay = firstDay != nil
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.guests = guests
        self.state = state
        self.meetingState = meetingState
        self.meetingURL = meetingURL
        self.calendarURL = calendarURL
        self.isCreatedByChrono = isCreatedByChrono
        self.isOrganizer = isOrganizer
        self.organizerEmail = organizerEmail
        self.isRecurringOccurrence = isRecurringOccurrence
        self.recurringEventID = recurringEventID
        self.selfAttendeeEmail = selfAttendeeEmail
        self.iCalUID = iCalUID
        self.notes = notes
        self.attachments = attachments
    }
}

extension CalendarEvent {
    /// Not Google's `eventType`, which doesn't tell meetings from other events. Raw values are saved.
    enum Kind: String, Codable {
        case meeting
        case birthday
        /// Everything else, such as an appointment, a flight or focus time.
        case other
    }

    /// Google calls this the event's status. Raw values are Google's, and are saved.
    enum State: String, Codable {
        case confirmed
        case tentative
        /// Only on events saved by an older version, until the next sync removes them.
        case cancelled
    }

    /// Raw values are saved, so don't rename them.
    enum MeetingState: String, Codable {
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

    /// A file added to the event, usually from Google Drive.
    struct Attachment: Codable, Hashable {
        var title: String
        var url: URL
        /// Google Drive file ID.
        var fileID: String?
    }

    static func key(_ account: Account, _ externalID: String) -> String {
        "\(account.key):\(externalID)"
    }

    /// When it starts. For an all-day event, when its first day begins in `timeZone`.
    func startDate(in timeZone: TimeZone) -> Date? {
        firstDay.flatMap { PlainDay.startOfDay($0, in: timeZone) } ?? start
    }

    /// When it ends. For an all-day event, when the day after its last one begins in `timeZone`.
    func endDate(in timeZone: TimeZone) -> Date? {
        lastDay.flatMap { PlainDay.startOfDay(after: $0, in: timeZone) } ?? end
    }

    /// Deleting someone else's meeting would only remove it from this calendar.
    var canDelete: Bool { isOrganizer }

    /// Google's ID, the last part of `key`.
    var externalID: String { String(key[(key.lastIndex(of: ":").map(key.index(after:)) ?? key.startIndex)...]) }

    /// How far ahead events are loaded, except one-off meetings made in chrono. A year, so every birthday is included.
    static func syncWindowEnd(at now: Date = .now) -> Date {
        Calendar.gregorian(in: .gmt).date(byAdding: .year, value: 1, to: now) ?? now
    }

    /// Meetings that ended before this are neither loaded nor listed.
    static func syncWindowStart(at now: Date = .now) -> Date { now.addingTimeInterval(-24 * 60 * 60) }

    /// An account that can't sync keeps its saved meetings, so the list has to leave out the old ones itself.
    static func isListed(endingAt end: Date?, at now: Date) -> Bool {
        guard let end else { return true }
        return end > syncWindowStart(at: now)
    }

    /// Soonest first, after the all-day events, which have no `start`. The key keeps meetings that start together in a
    /// steady order.
    static var bySoonest: FetchDescriptor<CalendarEvent> {
        FetchDescriptor(sortBy: [SortDescriptor(\.start), SortDescriptor(\.firstDay), SortDescriptor(\.key)])
    }
}
