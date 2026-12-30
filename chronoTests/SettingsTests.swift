import Foundation
import Testing

@MainActor
struct SettingsTests {
    @Test func accountsStatusFollowsSetupThenSignInThenAccounts() {
        func status(clientID: String? = "id", isSigningIn: Bool = false, hasAccounts: Bool = true) -> AccountsStatus {
            AccountsStatus(clientID: clientID, isSigningIn: isSigningIn, hasAccounts: hasAccounts)
        }
        #expect(status() == .hasAccounts)
        #expect(status(hasAccounts: false) == .noAccounts)
        #expect(status(isSigningIn: true) == .signingIn(clientID: "id"))
        #expect(status(clientID: nil) == .notSetUp)
    }

    @Test func otherPartsShowOnlyWithAccounts() {
        #expect(AccountsStatus.hasAccounts.showsOtherParts)
        #expect(!AccountsStatus.noAccounts.showsOtherParts)
        #expect(!AccountsStatus.signingIn(clientID: "id").showsOtherParts)
        #expect(!AccountsStatus.notSetUp.showsOtherParts)
    }

    @Test func onlyAnAccountWithAProblemHasDetails() {
        let account = Account(provider: .google, externalID: "1", email: "budi@example.com")
        account.errorDescription = "Token has been expired or revoked."
        #expect(account.problemDetail == nil)
        account.state = .needsReconnect
        #expect(account.problemDetail == "Token has been expired or revoked.")
    }

    @Test func missingBrowserResolvesToDefault() {
        let browsers = JoinApp.Choices(
            defaultBrowserName: "Safari", apps: [JoinApp(bundleID: "com.apple.Safari", displayName: "Safari")])
        #expect(browsers.availableApp(for: "com.apple.Safari")?.bundleID == "com.apple.Safari")
        #expect(browsers.availableApp(for: "com.example.missing") == nil)
        #expect(browsers.availableApp(for: nil) == nil)
    }
}
