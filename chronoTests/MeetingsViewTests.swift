import AppKit
import SwiftData
import SwiftUI
import Testing

@MainActor
struct MeetingsViewTests {
    nonisolated private static let meetURL = URL(string: "https://meet.google.com/abc-defg-hij")

    private func event(
        account: Account = Account(provider: .google, externalID: "1", email: "budi@example.com"),
        state: CalendarEvent.State = .confirmed, meetState: CalendarEvent.MeetState? = nil, meetURL: URL? = nil
    ) -> CalendarEvent {
        CalendarEvent(
            account: account, externalID: "1", title: "Sync", start: .now, end: .now, state: state,
            meetState: meetState, meetURL: meetURL)
    }

    @Test(arguments: [
        (CalendarEvent.MeetState?.none, nil, "No Meet link"),
        (.pending, nil, "Creating link…"),
        (.ready, meetURL, "meet.google.com/abc-defg-hij"),
        (.failed, nil, "Google couldn't create a Meet link"),
    ])
    func showsTheMeetLinksState(meetState: CalendarEvent.MeetState?, meetURL: URL?, text: String) {
        #expect(event(meetState: meetState, meetURL: meetURL).meetingStateText == text)
    }

    @Test func cancelledReplacesTheMeetLinksState() {
        let cancelled = event(state: .cancelled, meetState: .ready, meetURL: Self.meetURL)
        #expect(cancelled.meetingStateText == "Cancelled")
    }

    @Test func showsTheLastLoadOnlyWhileTheAccountHasAnError() {
        let account = Account(provider: .google, externalID: "1", email: "budi@example.com")
        let event = event(account: account)
        account.eventsLoadedAt = .now
        #expect(event.lastLoadedText == nil)

        account.state = .needsReconnect
        #expect(event.lastLoadedText?.hasPrefix("Last loaded ") == true)

        account.eventsLoadedAt = nil
        #expect(event.lastLoadedText == nil)
    }

    /// Reading a deleted model crashes, so this fails by crashing.
    @Test func removingAccountsWhileTheirMeetingsAreShownDoesNotCrash() async throws {
        let container = try SampleMeetings.makeContainer()
        let accountService = AccountService(
            container: container, keychain: AccountKeychain(service: "com.selwin.chronoTests"))
        let auth = GoogleAuth(client: nil, accountService: accountService) { _, _ in throw CancellationError() }
        let view = MeetingsView(
            auth: auth, addressBook: AddressBook(),
            viewModel: MeetingsViewModel(container: container) { _, _ in throw CancellationError() },
            newMeeting: NewMeetingViewModel(container: container) { _, _ in throw CancellationError() },
            calendarSync: CalendarSyncService(container: container) { _, _ in throw CancellationError() },
            container: container, isSample: true
        ) { _ in }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 700), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.modelContainer(container))
        window.orderBack(nil)
        defer { window.close() }

        // Each pause gives SwiftUI time to draw.
        try await Task.sleep(for: .milliseconds(500))
        try SampleMeetings.reset(container.mainContext)
        try await Task.sleep(for: .milliseconds(500))
    }
}
