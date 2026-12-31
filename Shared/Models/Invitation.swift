import DeveloperToolsSupport
import Foundation

/// A meeting someone else organizes, and your answer to it.
extension CalendarEvent {
    /// Nil if Google marked no guest as you, such as when a group was invited.
    var ownResponse: Guest.Response? { guests.first { $0.email == selfAttendeeEmail }?.response }

    var isDeclined: Bool { !isOrganizer && ownResponse == .declined }

    /// Your answer, for as long as you can give or change it.
    func changeableResponse(at now: Date) -> Guest.Response? {
        guard !isOrganizer, state != .cancelled, let end, end > now else { return nil }
        return ownResponse
    }

    /// Whether to ask for an answer.
    func needsReply(at now: Date) -> Bool { changeableResponse(at: now) == .needsAction }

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
