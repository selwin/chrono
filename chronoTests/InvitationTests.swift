import Foundation
import Testing

@MainActor
struct InvitationTests {
    private let account = Account(provider: .google, externalID: "1", email: "a@example.com")
    private let now = Date(timeIntervalSince1970: 1_798_420_800)

    /// Someone else's meeting that starts now and lasts 30 minutes, with one other guest who accepted.
    private func invitation(_ response: CalendarEvent.Guest.Response) -> CalendarEvent {
        CalendarEvent(
            account: account, externalID: "1", title: "Sync", start: now, end: now.addingTimeInterval(1800),
            guests: [
                CalendarEvent.Guest(email: "ana@example.com", response: .accepted),
                CalendarEvent.Guest(email: "a@example.com", response: response),
            ],
            isOrganizer: false, organizerEmail: "boss@example.com", selfAttendeeEmail: "a@example.com")
    }

    @Test(arguments: [
        (CalendarEvent.Guest.Response.needsAction, true, false), (.accepted, false, false),
        (.tentative, false, false), (.declined, false, true),
    ])
    func yourAnswerDecidesWhetherToAskAndIfYouDeclined(
        response: CalendarEvent.Guest.Response, needsReply: Bool, isDeclined: Bool
    ) {
        let event = invitation(response)
        #expect(event.needsReply(at: now) == needsReply)
        #expect(event.isDeclined == isDeclined)
    }

    @Test func onlyAnInvitationThatCanStillBeAnsweredNeedsAReply() {
        let ending = invitation(.needsAction)
        #expect(ending.needsReply(at: now.addingTimeInterval(1799)))
        #expect(!ending.needsReply(at: now.addingTimeInterval(1800)))

        let cancelled = invitation(.needsAction)
        cancelled.state = .cancelled
        #expect(!cancelled.needsReply(at: now))

        // Such as when a group was invited, or the meeting was saved before chrono kept this.
        let unmarked = invitation(.needsAction)
        unmarked.selfAttendeeEmail = nil
        #expect(!unmarked.needsReply(at: now))
    }

    @Test(arguments: [CalendarEvent.Guest.Response.needsAction, .declined])
    func yourOwnMeetingIsNoInvitation(response: CalendarEvent.Guest.Response) {
        let event = invitation(response)
        event.isOrganizer = true
        #expect(!event.needsReply(at: now) && !event.isDeclined)
    }

    @Test func youComeFirstInTheGuests() {
        let event = invitation(.needsAction)
        #expect(event.invitedGuests.map(\.email) == ["a@example.com", "ana@example.com"])
        event.selfAttendeeEmail = nil
        #expect(event.invitedGuests.map(\.email) == ["ana@example.com", "a@example.com"])
    }
}
