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

    @Test func lastSyncIsTheOldestOfTheChosenCountries() throws {
        let noon = try #require(PlainDay.startOfDay("2027-01-02", in: .gmt)).addingTimeInterval(12 * 60 * 60)
        let holidays = [("SG", 0.0), ("ID", -1), ("JP", -2)].map { code, hours in
            PublicHoliday(
                regionCode: code, externalID: "1", title: "New Year", day: "2028-01-01", notes: "",
                downloadedAt: noon.addingTimeInterval(hours * 60 * 60))
        }
        func text(_ codes: String...) -> String? {
            holidays.lastSyncText(
                for: codes.compactMap(Country.withCode), in: .gmt, locale: Locale(identifier: "en_GB"))
        }
        // Japan isn't chosen, so its older sync doesn't count.
        #expect(text("SG", "ID") == "Synced 2 Jan, 11:00")
        #expect(text("GB") == nil)
    }
}
