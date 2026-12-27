import Foundation
import SwiftData

/// An email address this account has invited.
@Model
final class Contact {
    /// For looking up one address in every account. Suggestions read every row, because they match only its start.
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

    /// Contacts whose email starts with `typed`, most recently invited first. None if it is empty.
    /// Has no limit, because the sender's contacts are moved to the front afterwards.
    static func descriptor(emailStartingWith typed: String) -> FetchDescriptor<Contact> {
        let start = typed.lowercased()
        return FetchDescriptor(
            predicate: #Predicate { !start.isEmpty && $0.email.starts(with: start) },
            sortBy: [SortDescriptor(\.lastInvitedAt, order: .reverse)])
    }
}
