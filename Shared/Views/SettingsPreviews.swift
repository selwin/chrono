#if DEBUG
    import SwiftData
    import SwiftUI

    /// The Settings window in each of its states.
    struct SettingsPreview: View {
        enum State: CaseIterable {
            case severalAccounts, manyAccounts, noAccounts, waitingForSignIn, signInFailed, confirmRemove, notSetUp
            case contactsAllowed, contactsOff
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
                contactsAccess: contactsAccess, preferredBundleID: $preferredBundleID,
                confirmingRemove: state == .confirmRemove ? accounts[2] : nil
            )
            .modelContainer(container)
        }

        private var contactsAccess: AddressBook.Access {
            switch state {
            case .contactsAllowed: .allowed
            case .contactsOff: .refused
            default: .notAsked
            }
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
#endif
