import Foundation
import SwiftData
import Testing

@MainActor
struct ContactTests {
    private let container: ModelContainer
    private let account = Account(provider: .google, externalID: "1", email: "a@example.com")

    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(
            for: Account.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        context.insert(account)
    }

    @Test func matchesTheStartOfTheEmailNewestFirst() throws {
        for (day, email) in ["ana@example.com", "budi@example.com", "Andi@example.com", "dina@ana.example"].enumerated()
        {
            context.insert(
                Contact(account: account, email: email, invitedAt: Date(timeIntervalSince1970: Double(day) * 86400)))
        }
        try context.save()

        #expect(
            try context.fetch(Contact.descriptor(emailStartingWith: "An")).map(\.email) == [
                "andi@example.com", "ana@example.com",
            ])
        #expect(
            try context.fetch(Contact.descriptor(emailStartingWith: "ana@example.com")).map(\.email) == [
                "ana@example.com"
            ])
        #expect(try context.fetch(Contact.descriptor(emailStartingWith: "")).isEmpty)
    }

    @Test func removingAnAddressRemovesItFromEveryAccount() throws {
        let otherAccount = Account(provider: .google, externalID: "2", email: "b@example.com")
        context.insert(otherAccount)
        for (account, email) in [
            (account, "ana@example.com"), (otherAccount, "ana@example.com"), (account, "andi@example.com"),
        ] {
            context.insert(Contact(account: account, email: email))
        }
        try context.save()

        try context.deleteContacts(withEmail: "ana@example.com")

        let storedEmails = try ModelContext(container).fetch(FetchDescriptor<Contact>()).map(\.email)
        #expect(storedEmails == ["andi@example.com"])
    }
}
