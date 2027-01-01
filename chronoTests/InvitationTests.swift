import DeveloperToolsSupport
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
        #expect(event.needsReply(at: now, in: .gmt) == needsReply)
        #expect(event.isDeclined() == isDeclined)
    }

    @Test func onlyAnInvitationThatCanStillBeAnsweredNeedsAReply() {
        let ending = invitation(.needsAction)
        #expect(ending.needsReply(at: now.addingTimeInterval(1799), in: .gmt))
        #expect(!ending.needsReply(at: now.addingTimeInterval(1800), in: .gmt))

        // An answer can be changed for as long.
        ending.setOwnResponse(.accepted)
        #expect(ending.changeableResponse(at: now.addingTimeInterval(1799), in: .gmt) == .accepted)
        #expect(ending.changeableResponse(at: now.addingTimeInterval(1800), in: .gmt) == nil)

        // An all-day one until its last day ends where you are.
        let allDay = invitation(.needsAction)
        (allDay.start, allDay.end, allDay.firstDay, allDay.lastDay) = (nil, nil, "2026-12-28", "2026-12-28")
        #expect(allDay.needsReply(at: now, in: .gmt))
        let kiritimati = TimeZone(secondsFromGMT: 14 * 60 * 60)!
        #expect(!allDay.needsReply(at: now.addingTimeInterval(9 * 60 * 60), in: kiritimati))

        let cancelled = invitation(.needsAction)
        cancelled.state = .cancelled
        #expect(!cancelled.needsReply(at: now, in: .gmt))

        // Such as when a group was invited, or the meeting was saved before chrono kept this.
        let unmarked = invitation(.needsAction)
        unmarked.selfAttendeeEmail = nil
        #expect(!unmarked.needsReply(at: now, in: .gmt))
    }

    @Test(arguments: [CalendarEvent.Guest.Response.needsAction, .declined])
    func yourOwnMeetingIsNoInvitation(response: CalendarEvent.Guest.Response) {
        let event = invitation(response)
        event.isOrganizer = true
        #expect(!event.needsReply(at: now, in: .gmt) && !event.isDeclined())
    }

    @Test func answeringChangesOnlyYourOwnAnswer() {
        let event = invitation(.needsAction)
        event.setOwnResponse(.tentative)
        #expect(event.guests.map(\.response) == [.accepted, .tentative])
    }

    @Test func aPendingAnswerIsShownInsteadOfTheSavedOne() {
        let event = invitation(.needsAction)
        #expect(!event.needsReply(at: now, in: .gmt, pending: .declined))
        #expect(event.isDeclined(pending: .declined))
        #expect(event.invitedGuests(pending: .declined).map(\.response) == [.declined, .accepted])

        let list = EventList(
            [event], pendingReplies: [event.replyGroupKey: PendingReply(eventKey: event.key, response: .declined)],
            now: now, timeZone: .gmt)
        #expect(list.upNext == nil)
    }

    /// Worked out separately, so a change in the hash or the order is noticed.
    @Test(arguments: [
        ("chronorsvp1@google.com", ImageResource.Invitation.lakeClear),
        ("chronorsvps1@google.com", .Invitation.rain),
        ("040000008200E00074C5B7101A82E008", .Invitation.bamboo),
        ("réunion@example.com", .Invitation.rain),
        ("huddle-8@example.com", .Invitation.stars),
    ])
    func calendarUIDSelectsExpectedPicture(iCalUID: String, picture: ImageResource) {
        let event = invitation(.needsAction)
        event.iCalUID = iCalUID
        #expect(event.invitationPicture == picture)
    }

    @Test func youComeFirstInTheGuests() {
        let event = invitation(.needsAction)
        #expect(event.invitedGuests().map(\.email) == ["a@example.com", "ana@example.com"])
        event.selfAttendeeEmail = nil
        #expect(event.invitedGuests().map(\.email) == ["ana@example.com", "a@example.com"])
    }
}
