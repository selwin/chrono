import SwiftData
import SwiftUI

/// Connects `SettingsScreen` to the rest of the app.
struct SettingsView: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    let publicHolidays: PublicHolidayService
    @Query(sort: \Account.email) private var accounts: [Account]
    @Query private var savedHolidays: [PublicHoliday]
    /// Nil means the default browser.
    @AppStorage(JoinApp.preferredBundleIDKey) private var preferredBundleID: String?
    @State private var browsers = JoinApp.Choices()
    @State private var contactsAccess: AddressBook.Access
    /// The countries that the last click on the refresh button couldn't download.
    @State private var refreshFailures: [Country] = []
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
        let holidays = savedHolidays.filter { $0.modelContext != nil }
        SettingsScreen(
            status: AccountsStatus(
                clientID: auth.client?.id, isSigningIn: auth.isSigningIn, hasAccounts: !accounts.isEmpty),
            accounts: accounts, errorMessage: auth.errorMessage, browsers: browsers, contactsAccess: contactsAccess,
            chosenCountries: publicHolidays.chosenCountries, downloadStates: publicHolidays.downloadStates,
            holidaySource: publicHolidays.source,
            lastHolidaySyncText: holidays.lastSyncText(for: publicHolidays.chosenCountries),
            isDownloadingHolidays: publicHolidays.isDownloading,
            refreshFailureMessage: refreshFailureMessage, preferredBundleID: $preferredBundleID,
            actions: SettingsScreen.Actions(
                connect: { account in Task { await auth.connect(reconnecting: account) } },
                cancelConnect: auth.cancelConnect, remove: auth.remove, changeContactsAccess: changeContactsAccess,
                toggleCountry: toggleCountry, retryDownloads: retryDownloads, changeHolidaySource: changeHolidaySource,
                refreshHolidays: refreshHolidays,
                close: { dismiss() })
        )
        .task { await auth.checkAccounts() }
        // Either may have changed in another app meanwhile, and a closed Settings window keeps its state.
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { if scenePhase == .active { refresh() } }
        // Out of date once anything is downloaded again, such as by the daily refresh.
        .onChange(of: publicHolidays.isDownloading) { if publicHolidays.isDownloading { refreshFailures = [] } }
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
            announceFailures()
        }
    }

    private func changeHolidaySource(to source: PublicHolidaySource) {
        // Not inside the task, so that the menu is up to date at once.
        guard let downloads = publicHolidays.changeSource(to: source) else { return }
        Task {
            await downloads.value
            announceFailures()
        }
    }

    private func refreshHolidays() {
        Task {
            refreshFailures = await publicHolidays.refreshNow()
            announceFailure(of: refreshFailures)
        }
    }

    /// Leaves out countries without upcoming holidays, because their failure already has a row of its own.
    private var refreshFailureMessage: String? {
        CountryList.failureText(
            for: refreshFailures.filter {
                publicHolidays.chosenCountries.contains($0) && publicHolidays.downloadStates[$0.code] == nil
            })
    }

    private func announceFailures() {
        announceFailure(
            of: publicHolidays.chosenCountries.filter { publicHolidays.downloadStates[$0.code] == .failed })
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
