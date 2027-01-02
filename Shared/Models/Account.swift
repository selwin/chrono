import Foundation
import SwiftData

/// Sign-in tokens live in the Keychain, never here.
@Model
final class Account {
    /// Such as `google:1234`, with the provider's permanent ID because an email can change.
    /// Also names the account's Keychain entry.
    @Attribute(.unique) private(set) var key: String
    /// Part of `key`, so it can't change either.
    private(set) var provider: Provider
    var email: String
    /// The last sign-in.
    var connectedAt: Date
    var state: State
    /// The provider's own code, such as `invalid_grant`, if it gave one.
    var errorCode: String?
    var errorDescription: String?
    @Relationship(deleteRule: .cascade, inverse: \CalendarEvent.account) var events: [CalendarEvent] = []
    /// When `events` were last up to date. Can be a few minutes early, because a sync without changes is rarely saved.
    var eventsLoadedAt: Date?
    /// When chrono last loaded all events in the sync window, not only the changes.
    var lastFullSyncAt: Date?
    /// Asks Google for only what changed since this was saved.
    var syncToken: String?
    @Relationship(deleteRule: .cascade, inverse: \Contact.account) var contacts: [Contact] = []
    @Relationship(deleteRule: .cascade, inverse: \PastInvite.account) var pastInvites: [PastInvite] = []

    init(provider: Provider, externalID: String, email: String) {
        key = Self.key(provider, externalID)
        self.provider = provider
        self.email = email
        connectedAt = .now
        state = .connected
    }
}

extension Account {
    /// Raw values are saved, so don't rename them.
    enum Provider: String, Codable {
        case google

        var name: String {
            switch self {
            case .google: "Google"
            }
        }
    }

    /// Raw values are saved, so don't rename them.
    enum State: String, Codable {
        case connected
        case needsReconnect
        /// The check itself failed, so the sign-in may still be fine.
        case checkFailed
    }

    /// Why a request failed. Pass nil if the account has been removed since.
    static func describe(_ error: any Error, for account: Account?) -> String {
        if let account, account.state == .needsReconnect { return "\(account.email) needs reconnecting in Settings." }
        // The account was removed or reconnected while its token was being refreshed.
        if error is CancellationError { return "The account changed meanwhile. Try again." }
        return error.localizedDescription
    }

    static func key(_ provider: Provider, _ externalID: String) -> String {
        "\(provider.rawValue):\(externalID)"
    }
}
