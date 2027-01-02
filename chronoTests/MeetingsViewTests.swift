import AppKit
import SwiftData
import SwiftUI
import Testing

@MainActor
struct MeetingsViewTests {
    /// Reading a deleted model crashes, so this fails by crashing.
    @Test func removingAccountsWhileTheirMeetingsAreShownDoesNotCrash() async throws {
        let container = try SampleMeetings.makeContainer()
        let defaultsName = "chronoTests.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: defaultsName) }
        let accountService = AccountService(
            container: container, keychain: AccountKeychain(service: "com.selwin.chronoTests"))
        let auth = GoogleAuth(client: nil, accountService: accountService) { _, _ in throw CancellationError() }
        let view = MeetingsView(
            auth: auth, addressBook: AddressBook(),
            viewModel: MeetingsViewModel(container: container) { _, _ in throw CancellationError() },
            newMeeting: NewMeetingViewModel(container: container) { _, _ in throw CancellationError() },
            calendarSync: CalendarSyncService(container: container) { _, _ in throw CancellationError() },
            publicHolidays: PublicHolidayService(
                container: container, defaults: UserDefaults(suiteName: defaultsName)!, regionCode: nil),
            isSample: true)
        let window = show(NSHostingView(rootView: view.modelContainer(container)))
        defer { window.close() }

        // Each pause gives SwiftUI time to draw.
        try await Task.sleep(for: .milliseconds(500))
        try SampleMeetings.reset(container.mainContext)
        try await Task.sleep(for: .milliseconds(500))
    }

    @Test func aFailedDeleteCanOnlyBeRetriedWhileItsMeetingExists() async throws {
        let container = try SampleMeetings.makeContainer()
        let event = try #require(try container.mainContext.fetch(CalendarEvent.bySoonest).first)
        let failedDelete = MeetingsViewModel.FailedDelete(key: event.key, title: event.title, reason: "Not allowed.")
        var isDismissed = false
        func screen(_ events: [CalendarEvent]) -> MeetingsScreen {
            MeetingsScreen(
                events: events, accounts: [], now: .now, failedDelete: failedDelete,
                actions: .init(dismissFailedDelete: { isDismissed = true }))
        }
        let content = NSHostingView(rootView: screen([event]))
        let window = show(content)
        let windowWithoutMeeting = show(NSHostingView(rootView: screen([])))
        defer { for window in [window, windowWithoutMeeting] { window.close() } }
        try await Task.sleep(for: .milliseconds(500))
        #expect(alertButtons(in: window) == ["Cancel", "Try again"])
        #expect(alertButtons(in: windowWithoutMeeting) == ["Cancel"])
        #expect(!isDismissed)

        // Removed while the alert is open.
        content.rootView = screen([])
        try await Task.sleep(for: .milliseconds(500))
        #expect(isDismissed)
    }

    /// A sync can cancel a meeting while an alert about deleting it is open.
    @Test func deleteAlertsCloseOnceTheirMeetingIsCancelled() async throws {
        let container = try SampleMeetings.makeContainer()
        let event = try #require(try container.mainContext.fetch(CalendarEvent.bySoonest).first)
        var isDismissed = false
        let confirming = show(
            NSHostingView(
                rootView: MeetingsScreen(events: [event], accounts: [], now: .now, confirmingDelete: event)))
        let retrying = show(
            NSHostingView(
                rootView: MeetingsScreen(
                    events: [event], accounts: [], now: .now,
                    failedDelete: .init(key: event.key, title: event.title, reason: "Not allowed."),
                    actions: .init(dismissFailedDelete: { isDismissed = true }))))
        defer { for window in [confirming, retrying] { window.close() } }
        try await Task.sleep(for: .milliseconds(500))
        #expect(alertButtons(in: confirming) == ["Cancel", "Delete"])
        #expect(alertButtons(in: retrying) == ["Cancel", "Try again"])

        event.state = .cancelled
        try await Task.sleep(for: .milliseconds(500))
        #expect(alertButtons(in: confirming).isEmpty)
        #expect(isDismissed)
    }

    private func show(_ content: NSView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.orderBack(nil)
        return window
    }

    private func alertButtons(in window: NSWindow) -> [String] {
        func titles(_ view: NSView) -> [String] {
            (view as? NSButton).map { [$0.title] } ?? view.subviews.flatMap(titles)
        }
        return window.attachedSheet?.contentView.map(titles)?.sorted() ?? []
    }
}
