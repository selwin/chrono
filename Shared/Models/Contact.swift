import Foundation
import SwiftData

/// An email address this account has invited.
@Model
final class Contact {
    /// For looking up one address in every account. Suggestions read every row, because they also match names.
    #Index<Contact>([\.email])

    /// The account's key plus `email`, so inviting someone again updates their contact.
    @Attribute(.unique) private(set) var key: String
    var account: Account?
    /// Lowercase, because searches are case-sensitive. Part of `key`, so it can't change either.
    private(set) var email: String
    /// The first invite.
    private(set) var createdAt: Date
    var lastInvitedAt: Date

    init(account: Account, email: String, invitedAt: Date = .now) {
        key = Self.key(account, email)
        self.account = account
        self.email = email.lowercased()
        createdAt = invitedAt
        lastInvitedAt = invitedAt
    }
}

extension Contact {
    static func key(_ account: Account, _ email: String) -> String {
        "\(account.key):\(email.lowercased())"
    }
}
