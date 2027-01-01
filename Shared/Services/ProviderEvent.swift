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

    var isCancelled: Bool { status == "cancelled" }
    var isCreatedByChrono: Bool { extendedProperties?.private?["createdBy"] == CalendarAPI.createdBy }
    var isDeclined: Bool { attendees?.contains { $0.isSelf == true && $0.responseStatus == "declined" } == true }
    var isAllDay: Bool { start?.isAllDay == true }
    /// A repeating event or one of its occurrences.
    var isPartOfSeries: Bool { recurrence?.isEmpty == false || recurringEventId != nil }

    /// The link to join, from Google or the conference service it was added with.
    var meetingURL: URL? {
        let url = hangoutLink ?? conferenceData?.entryPoints?.first { $0.entryPointType == "video" }?.uri
        // Someone else may have made the event, so don't open just anything.
        return url?.scheme?.lowercased() == "https" ? url : nil
    }

    struct Time: Decodable {
        /// An all-day event has only a day, read as midnight in the Mac's time zone.
        let date: Date
        let isAllDay: Bool

        private enum CodingKeys: CodingKey {
            case date
            case dateTime
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let dateTime = try container.decodeIfPresent(Date.self, forKey: .dateTime) {
                date = dateTime
                isAllDay = false
            } else {
                let day = try container.decode(String.self, forKey: .date)
                date = try Date(day, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
                isAllDay = true
            }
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
        CalendarEvent(
            account: account, externalID: id, title: summary ?? "(No title)", kind: kind,
            start: start?.date, end: end?.date, isAllDay: isAllDay,
            guests: (attendees ?? []).filter { $0.resource != true }.compactMap(\.guest),
            state: status.flatMap(CalendarEvent.State.init) ?? .confirmed,
            meetingState: meetingState, meetingURL: meetingURL, calendarURL: htmlLink,
            isCreatedByChrono: isCreatedByChrono, isOrganizer: organizer?.isSelf == true,
            organizerEmail: organizer?.email, isRecurringOccurrence: recurringEventId != nil,
            recurringEventID: recurringEventId, selfAttendeeEmail: attendees?.first { $0.isSelf == true }?.email,
            iCalUID: iCalUID, notes: description, attachments: (attachments ?? []).compactMap(\.saved))
    }

    /// Google's type is "default" for meetings and for most other events.
    private var kind: CalendarEvent.Kind {
        if eventType == "birthday" { return .birthday }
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
