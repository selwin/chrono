import Foundation
import SwiftData

@MainActor
final class AccountStore {
    private let container: ModelContainer
    private let keychain: AccountKeychain

    init(container: ModelContainer, keychain: AccountKeychain) {
        self.container = container
        self.keychain = keychain
    }

    /// SwiftData's default file is shared by every app outside the sandbox.
    static let defaultURL = URL.applicationSupportDirectory.appending(path: "com.selwin.chrono/chrono.store")

    static func openContainer(at url: URL = defaultURL) throws -> ModelContainer {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try ModelContainer(
            for: Account.self, CalendarEvent.self, configurations: ModelConfiguration(url: url))
    }

    /// Updates an existing account itself, because inserting another with the same key
    /// would reset its other fields.
    func save(provider: Account.Provider, externalID: String, email: String, tokens: Data) throws {
        let key = Account.key(provider, externalID)
        try keychain.save(tokens, for: key)
        if let account = try account(key) {
            account.email = email
            account.connectedAt = .now
            account.state = .connected
            account.errorCode = nil
            account.errorDescription = nil
        } else {
            context.insert(Account(provider: provider, externalID: externalID, email: email))
        }
        try saveContext()
    }

    func account(_ key: String) throws -> Account? {
        try context.fetch(FetchDescriptor(predicate: #Predicate { $0.key == key })).first
    }

    func accounts(of provider: Account.Provider) throws -> [Account] {
        try context.fetch(FetchDescriptor(predicate: #Predicate { $0.provider == provider }))
    }

    func setState(
        _ state: Account.State, errorCode: String? = nil, errorDescription: String? = nil, for account: Account
    ) throws {
        guard (account.state, account.errorCode, account.errorDescription) != (state, errorCode, errorDescription)
        else { return }
        account.state = state
        account.errorCode = errorCode
        account.errorDescription = errorDescription
        try saveContext()
    }

    func tokens(for account: Account) throws -> Data? {
        try keychain.tokens(for: account.key)
    }

    func saveTokens(_ tokens: Data, for account: Account) throws {
        try keychain.save(tokens, for: account.key)
    }

    /// Deletes the tokens first, so if macOS refuses, the account stays listed.
    func remove(_ account: Account) throws {
        try keychain.delete(account.key)
        context.delete(account)
        try saveContext()
    }

    private var context: ModelContext { container.mainContext }

    private func saveContext() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
