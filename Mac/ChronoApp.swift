import SwiftData
import SwiftUI

@main
struct ChronoApp: App {
    private let container: ModelContainer
    private let calendarSync: CalendarSyncService
    @State private var auth: GoogleAuth
    @State private var meetingsViewModel: MeetingsViewModel
    @State private var newMeeting: NewMeetingViewModel
    #if DEBUG
        private let sampleContainer: ModelContainer
        @State private var showsSampleData = false
    #endif

    init() {
        do {
            container = try AccountStore.openContainer()
            #if DEBUG
                sampleContainer = try SampleMeetings.makeContainer()
            #endif
        } catch {
            fatalError("Couldn't open chrono's database: \(error)")
        }
        // Renaming this service would lose every saved account's sign-in.
        let keychain = AccountKeychain(service: "com.selwin.chrono.account")
        let store = AccountStore(container: container, keychain: keychain)
        let auth = GoogleAuth(client: GoogleClient(info: Bundle.main.infoDictionary ?? [:]), store: store) {
            client, email in
            // The browser is in front when sign-in ends.
            defer { NSApp.activate() }
            return try await BrowserSignIn().signIn(client, email: email)
        }
        self.auth = auth
        calendarSync = CalendarSyncService(container: container, getAccessToken: auth.refreshAccessToken)
        meetingsViewModel = MeetingsViewModel(container: container, getAccessToken: auth.refreshAccessToken)
        newMeeting = NewMeetingViewModel(container: container, getAccessToken: auth.refreshAccessToken)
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
    }

    @ViewBuilder private var meetings: some View {
        #if DEBUG
            if showsSampleData {
                MeetingsView(
                    auth: auth, viewModel: meetingsViewModel, newMeeting: newMeeting, calendarSync: calendarSync,
                    container: container,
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
            auth: auth, viewModel: meetingsViewModel, newMeeting: newMeeting, calendarSync: calendarSync,
            container: container,
            copy: Clipboard.copy
        )
        .modelContainer(container)
    }
}
