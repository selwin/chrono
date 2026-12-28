import Foundation
import Testing

@MainActor
struct CalendarEventTextTests {
    nonisolated private static let meetURL = URL(string: "https://meet.google.com/abc-defg-hij")
    private let timeZone = TimeZone(identifier: "Asia/Jakarta")!
    /// Monday, 28 December 2026, 08:20 in Jakarta.
    private let now = Date(timeIntervalSince1970: 1_798_420_800)

    private func event(
        startsIn minutes: Double = 40, lasts length: Double = 30, guests: [CalendarEvent.Guest] = [],
        state: CalendarEvent.State = .confirmed, meetState: CalendarEvent.MeetState? = nil, meetURL: URL? = nil
    ) -> CalendarEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return CalendarEvent(
            account: Account(provider: .google, externalID: "1", email: "selwin@example.com"), externalID: "1",
            title: "Sync", start: start, end: start.addingTimeInterval(length * 60), guests: guests, state: state,
            meetState: meetState, meetURL: meetURL)
    }

    @Test(arguments: [
        (-10, "now"), (0, "now"), (0.5, "in 1 min"), (39.5, "in 40 min"), (60, "in 1 h"), (120, "in 2 h"),
        (340, "in 5 h 40 min"), (939, "in 15 h 39 min"), (940, "tomorrow"), (2379, "tomorrow"),
        (2380, "Wednesday, 30 December"), (14740, "Thursday, 7 January"),
    ])
    func countsDownToTheMeeting(minutes: Double, text: String) {
        #expect(event(startsIn: minutes).upNextText(at: now, in: timeZone) == "Up next, \(text)")
    }

    @Test func showsWhenTheMeetingStartsAndEnds() {
        #expect(event().timeRangeText(in: timeZone) == "09:00 - 09:30")
    }

    @Test func namesTheLastDayOnlyWhenTheMeetingRunsPastMidnight() {
        #expect(event().dayText(in: timeZone) == "Monday, 28 December")
        #expect(event(startsIn: 900, lasts: 40).dayText(in: timeZone) == "Monday, 28 December")
        #expect(
            event(startsIn: 900, lasts: 90).dayText(in: timeZone) == "Monday, 28 December - Tuesday, 29 December")
    }

    @Test func countsAcceptedGuestsOnceSomeoneReplies() throws {
        func count(_ responses: CalendarEvent.Guest.Response...) -> [Int]? {
            // Google can list the organizer too.
            let organizer = CalendarEvent.Guest(email: "Selwin@example.com", response: .accepted)
            let guests = responses.enumerated().map { index, response in
                CalendarEvent.Guest(email: "guest\(index)@example.com", response: response)
            }
            return event(guests: [organizer] + guests).replyCount.map { [$0.accepted, $0.total] }
        }
        #expect(count() == nil)
        #expect(count(.needsAction, .needsAction) == nil)
        #expect(count(.accepted, .tentative, .needsAction) == [1, 3])
        #expect(count(.declined, .declined) == [0, 2])
    }

    @Test(arguments: [
        (CalendarEvent.MeetState?.none, nil, nil),
        (.pending, nil, "Creating link…"),
        (.ready, meetURL, "meet.google.com/abc-defg-hij"),
        (.failed, nil, "Google couldn't create a Meet link"),
    ])
    func showsTheLinkOrItsProgress(meetState: CalendarEvent.MeetState?, meetURL: URL?, text: String?) {
        let event = event(meetState: meetState, meetURL: meetURL)
        #expect(event.linkText == text)
        #expect(event.joinURL == meetURL)
        #expect(event.isCreatingLink == (meetState == .pending))
    }

    @Test func aCancelledMeetingHasNoLink() {
        let ready = event(state: .cancelled, meetState: .ready, meetURL: Self.meetURL)
        #expect(ready.linkText == nil)
        #expect(ready.joinURL == nil)
        #expect(!event(state: .cancelled, meetState: .pending).isCreatingLink)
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
}
