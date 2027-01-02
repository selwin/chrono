import Foundation

/// An event as Google returns it, with only the fields chrono uses. Google leaves out empty ones.
struct ProviderEvent: Decodable {
    let id: String
    let status: String?
    let eventType: String?
    let summary: String?
    /// Can contain HTML.
    let description: String?
    let attachments: [Attachment]?
    /// Google can leave the times out of a cancelled event.
    let start: Time?
    let end: Time?
    let organizer: Organizer?
    let attendees: [Attendee]?
    let htmlLink: URL?
    let hangoutLink: URL?
    let conferenceData: ConferenceData?
    let extendedProperties: ExtendedProperties?
    /// Set on the repeating event itself.
    let recurrence: [String]?
    /// Set on each occurrence of a repeating event.
    let recurringEventId: String?
    let iCalUID: String?

    /// What `listResponseFields` asks for. A new property doesn't compile until it has a case here.
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id, status, eventType, summary, description, attachments, start, end, organizer, attendees, htmlLink
        case hangoutLink, conferenceData, extendedProperties, recurrence, recurringEventId, iCalUID
    }

    /// The fields of each event in a list. Google leaves out the others.
    static let listResponseFields = CodingKeys.allCases.map(\.rawValue).joined(separator: ",")

    var isCancelled: Bool { status == "cancelled" }
    var isCreatedByChrono: Bool { extendedProperties?.private?["createdBy"] == CalendarAPI.createdBy }
    var isDeclined: Bool { attendees?.contains { $0.isSelf == true && $0.responseStatus == "declined" } == true }
    var isAllDay: Bool { start?.date != nil }
    /// A repeating event or one of its occurrences.
    var isPartOfSeries: Bool { recurrence?.isEmpty == false || recurringEventId != nil }

    /// The link to join, from Google or the conference service it was added with.
    var meetingURL: URL? {
        let url = hangoutLink ?? conferenceData?.entryPoints?.first { $0.entryPointType == "video" }?.uri
        // Someone else may have made the event, so don't open just anything.
        return url?.scheme?.lowercased() == "https" ? url : nil
    }

    struct Time: Decodable {
        /// The day, for an all-day event. The end is the day after the last one.
        let date: String?
        let dateTime: Date?

        /// For an all-day event, when `date` begins in `timeZone`.
        func moment(in timeZone: TimeZone) -> Date? {
            dateTime ?? date.flatMap { PlainDay.startOfDay($0, in: timeZone) }
        }
    }

    struct Organizer: Decodable {
        let email: String?
        /// The account being synced is the organizer.
        let isSelf: Bool?

        private enum CodingKeys: String, CodingKey {
            case email
            case isSelf = "self"
        }
    }

    struct Attendee: Decodable {
        let email: String?
        let responseStatus: String?
        /// A note left with the answer.
        let comment: String?
        /// This is the account being synced.
        let isSelf: Bool?
        /// A meeting room or equipment.
        let resource: Bool?

        private enum CodingKeys: String, CodingKey {
            case email, responseStatus, comment, resource
            case isSelf = "self"
        }
    }

    struct Attachment: Decodable {
        /// Not a `URL`, because one that can't be read would make the whole load fail.
        let fileUrl: String?
        let title: String?
        /// Only files in Google Drive have one.
        let fileId: String?
    }

    struct ExtendedProperties: Decodable {
        let `private`: [String: String]?
    }

    struct ConferenceData: Decodable {
        let createRequest: CreateRequest?
        let entryPoints: [EntryPoint]?
    }

    struct EntryPoint: Decodable {
        let entryPointType: String?
        let uri: URL?
    }

    struct CreateRequest: Decodable {
        let status: Status?
    }

    struct Status: Decodable {
        let statusCode: String
    }
}

/// Turns Google's events into saved ones, so the model doesn't need to know Google's format.
extension ProviderEvent {
    /// Not inserted, so the caller decides whether to save it.
    func makeCalendarEvent(for account: Account) -> CalendarEvent {
        let event = CalendarEvent(account: account, externalID: id, title: "")
        update(event)
        return event
    }

    /// Changes only the fields that differ. Saving thousands of unchanged events would freeze the app for seconds.
    func update(_ event: CalendarEvent) {
        func set<Value: Equatable>(_ field: ReferenceWritableKeyPath<CalendarEvent, Value>, _ value: Value) {
            if event[keyPath: field] != value { event[keyPath: field] = value }
        }
        set(\.title, summary ?? "(No title)")
        set(\.kind, kind)
        set(\.start, start?.dateTime)
        set(\.end, end?.dateTime)
        set(\.isAllDay, isAllDay)
        set(\.firstDay, start?.date)
        set(\.lastDay, end?.date.flatMap { PlainDay.adding(-1, to: $0) } ?? start?.date)
        set(\.guests, (attendees ?? []).filter { $0.resource != true }.compactMap(\.guest))
        set(\.state, status.flatMap(CalendarEvent.State.init) ?? .confirmed)
        set(\.meetingState, meetingState)
        set(\.meetingURL, meetingURL)
        set(\.calendarURL, htmlLink)
        set(\.isCreatedByChrono, isCreatedByChrono)
        set(\.isOrganizer, organizer?.isSelf == true)
        set(\.organizerEmail, organizer?.email)
        set(\.isRecurringOccurrence, recurringEventId != nil)
        set(\.recurringEventID, recurringEventId)
        set(\.selfAttendeeEmail, attendees?.first { $0.isSelf == true }?.email)
        set(\.iCalUID, iCalUID)
        set(\.notes, description)
        set(\.attachments, (attachments ?? []).compactMap(\.saved))
    }

    /// Whether a full sync would return it. `timeZone` is the calendar's, which Google uses for all-day events.
    func isInSyncWindow(_ window: Range<Date>, in timeZone: TimeZone) -> Bool {
        if let end = end?.moment(in: timeZone), end <= window.lowerBound { return false }
        // A one-off meeting made in chrono can be any time ahead.
        if isCreatedByChrono, !isPartOfSeries { return true }
        return start?.moment(in: timeZone).map { $0 < window.upperBound } ?? true
    }

    /// Google's type is "default" for meetings and for most other events.
    private var kind: CalendarEvent.Kind {
        if eventType == "birthday" { return .birthday }
        // chrono makes only meetings, even if nobody is invited and Google couldn't make the link.
        if isCreatedByChrono { return .meeting }
        let hasOtherGuests = attendees?.contains { $0.isSelf != true && $0.resource != true } == true
        // A link that Google is still making counts, or the event would change kind once it arrives.
        let hasLink = [.ready, .pending].contains(meetingState)
        return hasOtherGuests || hasLink ? .meeting : .other
    }

    /// Nil if Google neither has a link nor is making one, as when a Workspace turns Meet off.
    var meetingState: CalendarEvent.MeetingState? {
        if meetingURL != nil { return .ready }
        return switch conferenceData?.createRequest?.status?.statusCode {
        case "pending": .pending
        case "failure": .failed
        default: nil
        }
    }
}

extension ProviderEvent.Attachment {
    fileprivate var saved: CalendarEvent.Attachment? {
        // Someone else may have made the event, so don't open just anything.
        guard let url = fileUrl.flatMap(URL.init(string:)), url.scheme?.lowercased() == "https" else { return nil }
        return CalendarEvent.Attachment(
            title: title ?? "Attachment", url: url, fileID: fileId?.isEmpty == false ? fileId : nil)
    }
}

extension ProviderEvent.Attendee {
    fileprivate var guest: CalendarEvent.Guest? {
        email.map {
            CalendarEvent.Guest(
                email: $0, response: responseStatus.flatMap(CalendarEvent.Guest.Response.init) ?? .needsAction)
        }
    }
}
