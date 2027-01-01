import SwiftData
import SwiftUI

/// Connects `SettingsScreen` to the rest of the app.
struct SettingsView: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    let publicHolidays: PublicHolidayService
    @Query(sort: \Account.email) private var accounts: [Account]
    /// Nil means the default browser.
    @AppStorage(JoinApp.preferredBundleIDKey) private var preferredBundleID: String?
    @State private var browsers = JoinApp.Choices()
    @State private var contactsAccess: AddressBook.Access
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    init(auth: GoogleAuth, addressBook: AddressBook, publicHolidays: PublicHolidayService) {
        self.auth = auth
        self.addressBook = addressBook
        self.publicHolidays = publicHolidays
        _contactsAccess = State(initialValue: addressBook.access)
    }

    var body: some View {
        // A redraw can come after SwiftData removes a model, and reading it then crashes.
        let accounts = accounts.filter { $0.modelContext != nil }
        SettingsScreen(
            status: AccountsStatus(
                clientID: auth.client?.id, isSigningIn: auth.isSigningIn, hasAccounts: !accounts.isEmpty),
            accounts: accounts, errorMessage: auth.errorMessage, browsers: browsers, contactsAccess: contactsAccess,
            chosenCountries: publicHolidays.chosenCountries, downloadStates: publicHolidays.downloadStates,
            preferredBundleID: $preferredBundleID,
            actions: SettingsScreen.Actions(
                connect: { account in Task { await auth.connect(reconnecting: account) } },
                cancelConnect: auth.cancelConnect, remove: auth.remove, changeContactsAccess: changeContactsAccess,
                toggleCountry: toggleCountry, retryDownloads: retryDownloads, close: { dismiss() })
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

    private func toggleCountry(_ country: Country) {
        // Not inside the task, so that the list is up to date at once.
        guard let download = publicHolidays.toggle(country) else { return }
        Task {
            await download.value
            if publicHolidays.downloadStates[country.code] == .failed { announceFailure(of: [country]) }
        }
    }

    private func retryDownloads() {
        Task {
            await publicHolidays.retryFailedDownloads()
            announceFailure(
                of: publicHolidays.chosenCountries.filter { publicHolidays.downloadStates[$0.code] == .failed })
        }
    }

    private func announceFailure(of countries: [Country]) {
        guard let text = CountryList.failureText(for: countries) else { return }
        AccessibilityNotification.Announcement(text).post()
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
