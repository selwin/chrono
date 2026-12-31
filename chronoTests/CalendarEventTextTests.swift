import Foundation
import Testing

@MainActor
struct CalendarEventTextTests {
    nonisolated private static let meetingURL = URL(string: "https://meet.google.com/abc-defg-hij")
    private let timeZone = TimeZone(identifier: "Asia/Jakarta")!
    /// Monday, 28 December 2026, 08:20 in Jakarta.
    private let now = Date(timeIntervalSince1970: 1_798_420_800)

    private func event(
        startsIn minutes: Double = 40, lasts length: Double = 30, guests: [CalendarEvent.Guest] = [],
        state: CalendarEvent.State = .confirmed, meetingState: CalendarEvent.MeetingState? = nil,
        meetingURL: URL? = nil
    ) -> CalendarEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return CalendarEvent(
            account: Account(provider: .google, externalID: "1", email: "selwin@example.com"), externalID: "1",
            title: "Sync", start: start, end: start.addingTimeInterval(length * 60), guests: guests, state: state,
            meetingState: meetingState, meetingURL: meetingURL)
    }

    @Test(arguments: [
        (-10, "now"), (0, "now"), (0.5, "in 1 min"), (39.5, "in 40 min"), (60, "in 1 h"), (120, "in 2 h"),
        (340, "in 5 h 40 min"), (939, "in 15 h 39 min"), (940, "tomorrow"), (2379, "tomorrow"),
    ])
    func countsDownToTheMeeting(minutes: Double, text: String) {
        #expect(event(startsIn: minutes).upNextText(at: now, in: timeZone) == "Up next, \(text)")
    }

    @Test func namesTheDayOfALaterMeeting() {
        let day = now.addingTimeInterval(2380 * 60).dayText(in: timeZone)
        #expect(event(startsIn: 2380).upNextText(at: now, in: timeZone) == "Up next, \(day)")
    }

    @Test(arguments: [("en_ID", "Monday, 28 Dec"), ("en_US", "Monday, Dec 28"), ("en_GB", "Monday 28 Dec")])
    func writesTheDayAsTheRegionDoes(region: String, text: String) {
        #expect(now.dayText(in: timeZone, locale: Locale(identifier: region)) == text)
    }

    @Test func showsWhenTheMeetingStartsAndEnds() {
        #expect(event().timeRangeText(in: timeZone) == "09:00 - 09:30")
    }

    @Test func namesTheLastDayOnlyWhenTheMeetingRunsPastMidnight() {
        let monday = now.dayText(in: timeZone)
        let tuesday = now.addingTimeInterval(24 * 60 * 60).dayText(in: timeZone)
        #expect(event().dayText(in: timeZone) == monday)
        #expect(event(startsIn: 900, lasts: 40).dayText(in: timeZone) == monday)
        #expect(event(startsIn: 900, lasts: 90).dayText(in: timeZone) == "\(monday) - \(tuesday)")
    }

    @Test func countsAcceptedGuestsOnceSomeoneReplies() throws {
        func count(_ responses: CalendarEvent.Guest.Response...) -> [Int]? {
            // Google can list the organizer too.
            let organizer = CalendarEvent.Guest(email: "Selwin@example.com", response: .accepted)
            let guests = responses.enumerated().map { index, response in
                CalendarEvent.Guest(email: "guest\(index)@example.com", response: response)
            }
            return event(guests: [organizer] + guests).replyCount().map { [$0.accepted, $0.total] }
        }
        #expect(count() == nil)
        #expect(count(.needsAction, .needsAction) == nil)
        #expect(count(.accepted, .tentative, .needsAction) == [1, 3])
        #expect(count(.declined, .declined) == [0, 2])

        // Your own answer to someone else's meeting counts too.
        let invitation = event(guests: [CalendarEvent.Guest(email: "selwin@example.com", response: .accepted)])
        invitation.isOrganizer = false
        invitation.selfAttendeeEmail = "selwin@example.com"
        let replies = try #require(invitation.replyCount())
        #expect(replies == (accepted: 1, total: 1))
    }

    @Test(arguments: [
        (CalendarEvent.MeetingState?.none, nil, nil),
        (.pending, nil, "Creating link…"),
        (.ready, meetingURL, "meet.google.com/abc-defg-hij"),
        (.failed, nil, "Google couldn't create a Meet link"),
    ])
    func showsTheLinkOrItsProgress(meetingState: CalendarEvent.MeetingState?, meetingURL: URL?, text: String?) {
        let event = event(meetingState: meetingState, meetingURL: meetingURL)
        #expect(event.linkText == text)
        #expect(event.joinURL == meetingURL)
        #expect(event.isCreatingLink == (meetingState == .pending))
    }

    @Test func aCancelledMeetingHasNoLink() {
        let ready = event(state: .cancelled, meetingState: .ready, meetingURL: Self.meetingURL)
        #expect(ready.linkText == nil)
        #expect(ready.joinURL == nil)
        #expect(!event(state: .cancelled, meetingState: .pending).isCreatingLink)
    }

    @Test func deletingNamesUpToFiveGuests() {
        func text(guests count: Int) -> String {
            event(guests: (0..<count).map { CalendarEvent.Guest(email: "\($0)@example.com") }).deletionText
        }
        #expect(text(guests: 0) == "This removes it from Google Calendar. chrono can’t undo it.")
        #expect(text(guests: 1) == "0@example.com will get a cancellation email.")
        #expect(
            text(guests: 3) == "0@example.com, 1@example.com and 2@example.com will get a cancellation email.")
        #expect(text(guests: 6).hasSuffix("4@example.com and 1 other will get a cancellation email."))
        #expect(text(guests: 9).hasSuffix("4@example.com and 4 others will get a cancellation email."))
    }

    @Test func deletingAnOccurrenceSaysTheOthersStay() {
        let event = event(guests: [CalendarEvent.Guest(email: "ana@example.com")])
        event.isRecurringOccurrence = true
        #expect(
            event.deletionText == "Only this occurrence is deleted. ana@example.com will get a cancellation email.")
    }

    @Test func filesTheNotesLinkToAreNotListedAgain() throws {
        func file(_ id: String?, _ url: String) throws -> CalendarEvent.Attachment {
            CalendarEvent.Attachment(title: "File", url: try #require(URL(string: url)), fileID: id)
        }
        let linked = [
            try file("doc1", "https://drive.google.com/open?id=doc1"), try file(nil, "https://example.com/a.pdf"),
        ]
        let other = try file("doc2", "https://docs.google.com/document/d/doc2/edit")
        let event = event()
        event.attachments = linked + [other]
        let notes = AttributedString(
            notes: #"<a href="https://docs.google.com/document/d/doc1/edit">Tasks</a> https://example.com/a.pdf"#)
        #expect(event.attachmentsNotLinked(in: notes) == [other])
        #expect(event.attachmentsNotLinked(in: nil) == linked + [other])

        let nearMatches = AttributedString(
            notes: "https://example.com/a.pdf.bak https://example.com/d/doc1 https://docs.google.com/document/d/doc12")
        #expect(event.attachmentsNotLinked(in: nearMatches) == linked + [other])
    }

    @Test func someoneElsesMeetingListsTheAccountAsAGuest() {
        let guests = ["boss@example.com", "selwin@example.com"].map { CalendarEvent.Guest(email: $0) }
        let event = event(guests: guests)
        event.isOrganizer = false
        event.organizerEmail = "Boss@example.com"
        #expect(event.organizer == "Boss@example.com")
        #expect(event.invitedGuests().map(\.email) == ["selwin@example.com"])

        event.organizerEmail = nil
        #expect(event.organizer == nil)
    }
}
