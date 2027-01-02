#if DEBUG
    import SwiftData
    import SwiftUI

    /// The Settings window in each of its states.
    struct SettingsPreview: View {
        enum State: CaseIterable {
            case severalAccounts, manyAccounts, noAccounts, waitingForSignIn, signInFailed, confirmRemove, notSetUp
            case contactsAllowed, contactsOff
            case threeCountries, noCountries, longCountryNames, downloadFailed, downloadsFailed, retryingDownload
            case refreshingHolidays, refreshFailed
        }

        private let state: State
        private let container: ModelContainer
        private let accounts: [Account]
        @SwiftUI.State private var preferredBundleID: String?

        init(_ state: State) {
            self.state = state
            do {
                container = try ModelContainer(
                    for: Account.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            } catch {
                fatalError("Couldn't make the preview's database: \(error)")
            }
            var emails = ["selwin@example.com", "selwin.home@example.net", "studio@example.org"]
            if state == .manyAccounts { emails += (1...9).map { "team\($0)@example.org" } }
            accounts = emails.map {
                Account(provider: .google, externalID: $0, email: $0)
            }
            for account in accounts { container.mainContext.insert(account) }
            if state == .severalAccounts {
                (accounts[1].state, accounts[1].errorDescription) = (.checkFailed, "Google’s server had a problem.")
                (accounts[2].state, accounts[2].errorDescription) = (
                    .needsReconnect, "Token has been expired or revoked."
                )
            }
        }

        var body: some View {
            SettingsScreen(
                status: AccountsStatus(
                    clientID: state == .notSetUp ? nil : "482019375561-chrono.apps.googleusercontent.com",
                    isSigningIn: state == .waitingForSignIn, hasAccounts: state != .noAccounts),
                accounts: accounts,
                errorMessage: state == .signInFailed
                    ? .init(
                        text: "Google didn’t finish signing you in. Try connecting the account again.",
                        detail: "The request timed out.") : nil,
                browsers: JoinApp.Choices(
                    defaultBrowserName: "Safari",
                    apps: [
                        JoinApp(bundleID: "org.mozilla.firefox", displayName: "Firefox"),
                        JoinApp(bundleID: "com.google.Chrome", displayName: "Google Chrome"),
                        JoinApp(bundleID: "com.apple.Safari", displayName: "Safari"),
                    ]),
                contactsAccess: contactsAccess, chosenCountries: countryCodes.compactMap(Country.withCode),
                downloadStates: downloadStates, holidaySource: .vacanza,
                lastHolidaySyncText: state == .noCountries ? nil : "Synced 2 Jan, 16:49",
                isDownloadingHolidays: state == .refreshingHolidays || state == .retryingDownload,
                refreshFailureMessage: state == .refreshFailed ? "Couldn’t download holidays in Singapore" : nil,
                preferredBundleID: $preferredBundleID,
                confirmingRemove: state == .confirmRemove ? accounts[2] : nil
            )
            .modelContainer(container)
        }

        private var countryCodes: [String] {
            switch state {
            case .noCountries: []
            case .longCountryNames: ["VC", "MP"]
            case .threeCountries, .downloadFailed, .downloadsFailed, .retryingDownload: ["ID", "SG", "JP"]
            default: ["ID", "SG"]
            }
        }

        private var downloadStates: [String: PublicHolidayService.DownloadState] {
            switch state {
            case .downloadFailed: ["JP": .failed]
            case .downloadsFailed: ["SG": .failed, "JP": .failed]
            case .retryingDownload: ["JP": .retryingSlowly]
            default: [:]
            }
        }

        private var contactsAccess: AddressBook.Access {
            switch state {
            case .contactsAllowed: .allowed
            case .contactsOff: .refused
            default: .notAsked
            }
        }
    }

    /// The list of countries in each of its states.
    struct CountryChoicesPreview: View {
        @State var codes = ["ID", "SG"]
        var downloadStates: [String: PublicHolidayService.DownloadState] = [:]
        var searchText = ""

        var body: some View {
            CountryChoices(
                chosen: codes.compactMap(Country.withCode), downloadStates: downloadStates, searchText: searchText,
                toggle: { country in
                    if codes.contains(country.code) {
                        codes.removeAll { $0 == country.code }
                    } else {
                        codes.append(country.code)
                    }
                }, close: {})
        }
    }

    #Preview("Several accounts") { SettingsPreview(.severalAccounts) }
    #Preview("Many accounts") { SettingsPreview(.manyAccounts) }
    #Preview("No accounts") { SettingsPreview(.noAccounts) }
    #Preview("Waiting for sign-in") { SettingsPreview(.waitingForSignIn) }
    #Preview("Sign-in failed") { SettingsPreview(.signInFailed) }
    #Preview("Confirm remove") { SettingsPreview(.confirmRemove) }
    #Preview("Sign-in not set up") { SettingsPreview(.notSetUp) }
    #Preview("Contacts allowed") { SettingsPreview(.contactsAllowed) }
    #Preview("Contacts turned off") { SettingsPreview(.contactsOff) }
    #Preview("Three countries") { SettingsPreview(.threeCountries) }
    #Preview("No countries") { SettingsPreview(.noCountries) }
    #Preview("Long country names") { SettingsPreview(.longCountryNames) }
    #Preview("Download failed") { SettingsPreview(.downloadFailed) }
    #Preview("Two downloads failed") { SettingsPreview(.downloadsFailed) }
    #Preview("Trying again") { SettingsPreview(.retryingDownload) }
    #Preview("Refreshing holidays") { SettingsPreview(.refreshingHolidays) }
    #Preview("Couldn't refresh holidays") { SettingsPreview(.refreshFailed) }
    #Preview("Choosing countries") { CountryChoicesPreview() }
    #Preview("Choosing the first country") { CountryChoicesPreview(codes: []) }
    #Preview("Searching countries") { CountryChoicesPreview(searchText: "kor") }
    #Preview("No country found") { CountryChoicesPreview(searchText: "atlantis") }
    #Preview("Downloading") {
        CountryChoicesPreview(codes: ["ID", "SG", "JP"], downloadStates: ["JP": .downloading], searchText: "jap")
    }
    #Preview("Download failed, in the list") {
        CountryChoicesPreview(codes: ["ID", "SG", "JP"], downloadStates: ["JP": .failed])
    }
#endif
