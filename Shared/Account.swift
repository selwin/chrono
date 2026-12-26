import Foundation
import SwiftData

/// Raw values are saved, so don't rename them.
enum AccountType: String, Codable {
    case google

    var name: String {
        switch self {
        case .google: "Google"
        }
    }
}

/// Raw values are saved, so don't rename them.
enum AccountState: String, Codable {
    case connected
    case needsReconnect
    /// The check itself failed, so the sign-in may still be fine.
    case checkFailed
}

/// Sign-in tokens live in the Keychain, never here.
@Model
final class Account {
    /// Such as `google:1234`, with the service's permanent ID because an email can change.
    /// Also names the account's Keychain entry.
    @Attribute(.unique) private(set) var key: String
    var type: AccountType
    var email: String
    /// The last sign-in. Nil for accounts connected before this was saved.
    var connectedAt: Date?

    var state: AccountState {
        get { AccountState(rawValue: savedState) ?? .connected }
        set { savedState = newValue.rawValue }
    }
    /// Text, because SwiftData crashes reading an enum field that was added after the account was saved.
    private var savedState = AccountState.connected.rawValue
    /// The service's own code, such as `invalid_grant`, if it gave one.
    var errorCode: String?
    var errorDescription: String?

    init(type: AccountType, externalID: String, email: String) {
        key = Self.key(type, externalID)
        self.type = type
        self.email = email
        connectedAt = .now
    }

    static func key(_ type: AccountType, _ externalID: String) -> String {
        "\(type.rawValue):\(externalID)"
    }
}
