import DeveloperToolsSupport
import Foundation

/// An answer that Google hasn't confirmed yet.
struct PendingReply {
    /// The meeting it was given on, even if it is for the whole series.
    let eventKey: String
    let response: CalendarEvent.Guest.Response
}

/// An answer that Google refused, never got or didn't confirm.
struct FailedReply {
    let response: CalendarEvent.Guest.Response
    let scope: ReplyScope
    let reason: String
}

/// Which meetings an answer is for.
enum ReplyScope {
    case thisMeeting, everyMeeting
}

/// A meeting someone else organizes, and your answer to it. Pass a `pending` answer to use it instead of the saved one.
extension CalendarEvent {
    /// Nil if Google marked no guest as you, such as when a group was invited.
    var ownResponse: Guest.Response? { guests.first { $0.email == selfAttendeeEmail }?.response }

    /// The same for a whole series, because an answer to one of its meetings and one to all of them can conflict.
    /// Not always the ID that the reply goes to.
    var replyGroupKey: String {
        guard let account, let recurringEventID else { return key }
        return Self.key(account, recurringEventID)
    }

    /// `replies` are by `replyGroupKey`.
    func pendingResponse(in replies: [String: PendingReply]) -> Guest.Response? {
        guard let reply = replies[replyGroupKey], reply.eventKey == key else { return nil }
        return reply.response
    }

    func isDeclined(pending: Guest.Response? = nil) -> Bool { !isOrganizer && (pending ?? ownResponse) == .declined }

    /// Your answer, for as long as you can give or change it.
    func changeableResponse(at now: Date, in timeZone: TimeZone, pending: Guest.Response? = nil) -> Guest.Response? {
        guard !isOrganizer, state != .cancelled, let end = endDate(in: timeZone), end > now else { return nil }
        return pending ?? ownResponse
    }

    /// Whether to ask for an answer.
    func needsReply(at now: Date, in timeZone: TimeZone, pending: Guest.Response? = nil) -> Bool {
        changeableResponse(at: now, in: timeZone, pending: pending) == .needsAction
    }

    func setOwnResponse(_ response: Guest.Response) {
        guard let index = guests.firstIndex(where: { $0.email == selfAttendeeEmail }) else { return }
        guests[index].response = response
    }

    /// Meetings with the same `iCalUID`, such as a series, share a picture on every launch and every Mac.
    /// Uses the FNV-1a hash, because Swift's own gives a different result each time the app starts.
    var invitationPicture: ImageResource {
        let hash = (iCalUID ?? externalID).utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) {
            ($0 ^ UInt64($1)) &* 0x100_0000_01b3
        }
        return Self.invitationPictures[Int(hash % UInt64(Self.invitationPictures.count))]
    }

    /// Changing the order or the number changes the picture of existing meetings.
    private static let invitationPictures: [ImageResource] = [
        .Invitation.lakeMist, .Invitation.lakeDawn, .Invitation.lakeClear, .Invitation.lakeMoonlight,
        .Invitation.teaTerraces, .Invitation.pineForest, .Invitation.bamboo, .Invitation.seaOfClouds,
        .Invitation.islands, .Invitation.volcano, .Invitation.meadow, .Invitation.rain, .Invitation.snow,
        .Invitation.stars,
    ]
}
