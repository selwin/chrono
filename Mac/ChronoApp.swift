import SwiftData
import SwiftUI

@main
struct ChronoApp: App {
    private let container: ModelContainer
    private let sampleContainer: ModelContainer
    @State private var auth: GoogleAuth
    @State private var composer: MeetingComposer

    init() {
        do {
            container = try AccountStore.openContainer()
            sampleContainer = try SampleMeetings.makeContainer()
        } catch {
            fatalError("Couldn't open chrono's database: \(error)")
        }
        composer = MeetingComposer(container: sampleContainer)
        // Renaming this service would lose every saved account's sign-in.
        let keychain = AccountKeychain(service: "com.selwin.chrono.account")
        let store = AccountStore(container: container, keychain: keychain)
        auth = GoogleAuth(client: GoogleClient(info: Bundle.main.infoDictionary ?? [:]), store: store) {
            client, email in
            // The browser is in front when sign-in ends.
            defer { NSApp.activate() }
            return try await BrowserSignIn().signIn(client, email: email)
        }
    }

    var body: some Scene {
        WindowGroup {
            MeetingsView(auth: auth, composer: composer, accountsContainer: container, copy: Clipboard.copy)
                .frame(minWidth: 520, minHeight: 360)
        }
        .modelContainer(sampleContainer)
        .defaultSize(width: 600, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {}
            #if DEBUG
                CommandMenu("Debug") {
                    Button("Reset Sample Meetings") { try? SampleMeetings.reset(sampleContainer.mainContext) }
                }
            #endif
        }
    }
}
