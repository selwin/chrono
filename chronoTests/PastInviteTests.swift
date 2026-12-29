import Foundation
import SwiftData
import Testing

@MainActor
struct PastInviteTests {
    private let container: ModelContainer
    private let account = Account(provider: .google, externalID: "1", email: "a@example.com")
    private let otherAccount = Account(provider: .google, externalID: "2", email: "b@example.com")

    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(
            for: Account.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        context.insert(account)
        context.insert(otherAccount)
    }

    private func addInvite(
        _ key: String, from account: Account, guests: [String] = ["ana@example.com"], confirmedAt: Date = .now
    ) {
        context.insert(
            PastInvite(
                account: account, meetingKey: key, title: "Sync", guestEmails: guests, startsAt: .now,
                confirmedAt: confirmedAt))
    }

    /// Read back from the database, by key.
    private func savedGuests() throws -> [String: [String]] {
        let invites = try ModelContext(container).fetch(FetchDescriptor<PastInvite>())
        return Dictionary(uniqueKeysWithValues: invites.map { ($0.key, $0.guestEmails) })
    }

    @Test func removingAnAccountRemovesItsInvites() throws {
        addInvite("removed", from: account)
        addInvite("kept", from: otherAccount)
        try context.save()

        context.delete(account)
        try context.save()
        #expect(try savedGuests().keys.sorted() == ["kept"])
    }

    @Test func onlyInvitesBeforeTheCutoffAreDeleted() throws {
        let cutoff = Date(timeIntervalSince1970: 1_798_261_200)
        addInvite("before", from: account, confirmedAt: cutoff.addingTimeInterval(-1))
        addInvite("at", from: account, confirmedAt: cutoff)
        addInvite("after", from: account, confirmedAt: cutoff.addingTimeInterval(1))
        try context.save()

        try context.deletePastInvites(before: cutoff)
        #expect(try savedGuests().keys.sorted() == ["after", "at"])
    }

    @Test func forgettingAGuestRemovesThemFromEveryAccount() throws {
        for (account, email) in [
            (account, "ana@example.com"), (otherAccount, "ana@example.com"), (account, "andi@example.com"),
        ] {
            context.insert(Contact(account: account, email: email))
        }
        addInvite("alone", from: account)
        addInvite("with another", from: otherAccount, guests: ["ana@example.com", "andi@example.com"])
        try context.save()

        try context.forgetGuest("Ana@example.com")

        let savedEmails = try ModelContext(container).fetch(FetchDescriptor<Contact>()).map(\.email)
        #expect(savedEmails == ["andi@example.com"])
        #expect(try savedGuests() == ["with another": ["andi@example.com"]])
    }
}
