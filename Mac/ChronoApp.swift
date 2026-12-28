import SwiftData
import SwiftUI

@main
struct ChronoApp: App {
    private let container: ModelContainer
    private let calendarSync: CalendarSyncService
    private let addressBook = AddressBook()
    @State private var auth: GoogleAuth
    @State private var meetingsViewModel: MeetingsViewModel
    @State private var newMeeting: NewMeetingViewModel
    #if DEBUG
        private let sampleContainer: ModelContainer
        @State private var showsSampleData = false
    #endif

    init() {
        do {
            container = try AccountService.openContainer()
            #if DEBUG
                sampleContainer = try SampleMeetings.makeContainer()
            #endif
        } catch {
            fatalError("Couldn't open chrono's database: \(error)")
        }
        // Renaming this service would lose every saved account's sign-in.
        let keychain = AccountKeychain(service: "com.selwin.chrono.account")
        let accountService = AccountService(container: container, keychain: keychain)
        let auth = GoogleAuth(
            client: GoogleClient(info: Bundle.main.infoDictionary ?? [:]), accountService: accountService
        ) {
            client, email in
            // The browser is in front when sign-in ends.
            defer { NSApp.activate() }
            return try await BrowserSignIn().signIn(client, email: email)
        }
        self.auth = auth
        let calendarSync = CalendarSyncService(container: container, getAccessToken: auth.getAccessToken)
        self.calendarSync = calendarSync
        meetingsViewModel = MeetingsViewModel(container: container, getAccessToken: auth.getAccessToken)
        newMeeting = NewMeetingViewModel(
            container: container, onCreate: { accountKey in Task { await calendarSync.syncAgain(accountKey) } },
            getAccessToken: auth.getAccessToken)
    }

    var body: some Scene {
        WindowGroup {
            meetings.frame(minWidth: 520, minHeight: 360)
        }
        .defaultSize(width: 600, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {}
            #if DEBUG
                CommandMenu("Debug") {
                    Toggle("Lose Next Response", isOn: $newMeeting.losesNextResponse)
                    Divider()
                    Toggle("Sample Data", isOn: $showsSampleData)
                    Button("Reset Sample Meetings") { try? SampleMeetings.reset(sampleContainer.mainContext) }
                }
            #endif
        }
        Settings {
            AccountsView(auth: auth, addressBook: addressBook)
                .frame(minWidth: 480, minHeight: 360)
                // Settings windows can't be resized by default.
                .windowResizeBehavior(.enabled)
                .modelContainer(container)
        }
        .defaultSize(width: 480, height: 360)
    }

    @ViewBuilder private var meetings: some View {
        #if DEBUG
            if showsSampleData {
                MeetingsView(
                    auth: auth, addressBook: addressBook, viewModel: meetingsViewModel, newMeeting: newMeeting,
                    calendarSync: calendarSync, container: container,
                    isSample: true, copy: Clipboard.copy
                )
                .modelContainer(sampleContainer)
            } else {
                realMeetings
            }
        #else
            realMeetings
        #endif
    }

    private var realMeetings: some View {
        MeetingsView(
            auth: auth, addressBook: addressBook, viewModel: meetingsViewModel, newMeeting: newMeeting,
            calendarSync: calendarSync, container: container,
            copy: Clipboard.copy
        )
        .modelContainer(container)
        .task {
            let activations = NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification)
            for await _ in activations { await calendarSync.syncAccounts() }
        }
    }
}
