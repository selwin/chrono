import SwiftData
import SwiftUI

@main
struct ChronoApp: App {
    private let container: ModelContainer
    @State private var auth: GoogleAuth

    init() {
        do {
            container = try AccountStore.openContainer()
        } catch {
            fatalError("Couldn't open chrono's database: \(error)")
        }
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
            AccountsView(auth: auth).frame(minWidth: 420, minHeight: 300)
        }
        .modelContainer(container)
        .defaultSize(width: 480, height: 360)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
