import SwiftData
import SwiftUI

/// Connects `SettingsScreen` to the rest of the app.
struct SettingsView: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    @Query(sort: \Account.email) private var accounts: [Account]
    /// Nil means the default browser.
    @AppStorage(JoinApp.preferredBundleIDKey) private var preferredBundleID: String?
    @State private var browsers = JoinApp.Choices()
    @State private var contactsAccess: AddressBook.Access
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    init(auth: GoogleAuth, addressBook: AddressBook) {
        self.auth = auth
        self.addressBook = addressBook
        _contactsAccess = State(initialValue: addressBook.access)
    }

    var body: some View {
        // A redraw can come after SwiftData removes a model, and reading it then crashes.
        let accounts = accounts.filter { $0.modelContext != nil }
        SettingsScreen(
            status: AccountsStatus(
                clientID: auth.client?.id, isSigningIn: auth.isSigningIn, hasAccounts: !accounts.isEmpty),
            accounts: accounts, errorMessage: auth.errorMessage, browsers: browsers, contactsAccess: contactsAccess,
            preferredBundleID: $preferredBundleID,
            actions: SettingsScreen.Actions(
                connect: { account in Task { await auth.connect(reconnecting: account) } },
                cancelConnect: auth.cancelConnect, remove: auth.remove, changeContactsAccess: changeContactsAccess,
                close: { dismiss() })
        )
        .task { await auth.checkAccounts() }
        // Either may have changed in another app meanwhile, and a closed Settings window keeps its state.
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { if scenePhase == .active { refresh() } }
        .onChange(of: auth.errorMessage) { _, error in
            if let error { AccessibilityNotification.Announcement(error.text).post() }
        }
        .onChange(of: accounts.map(\.connectedAt).max()) { old, new in
            // Removing an account can only make this earlier.
            guard let new, new > old ?? .distantPast else { return }
            AccessibilityNotification.Announcement("Google account connected").post()
        }
    }

    private func refresh() {
        browsers = MeetingLinkOpener.choices()
        contactsAccess = addressBook.access
    }

    private func changeContactsAccess() {
        if contactsAccess == .notAsked {
            Task {
                await addressBook.requestAccess()
                contactsAccess = addressBook.access
            }
        } else if let url = URL(
            string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Contacts")
        {
            openURL(url)
        }
    }
}
