import Foundation

struct GuestSuggestion: Equatable {
    let email: String
    /// From Apple Contacts, so nil without access. chrono saves only the email.
    var name: String?
    /// For where the full name is too long.
    var givenName: String?
    /// Only these can be removed from chrono.
    let isPastGuest: Bool
}

/// Decides who to offer as a guest, and in which order.
struct GuestSuggester {
    /// Newest first.
    let contacts: [Contact]
    let senderAccountKey: String?
    let people: AddressBook.People

    private static let matchLimit = 5
    private static let quickLimit = 4

    /// Who the typed text could mean: past guests, then people from Apple Contacts. The sending account's guests come
    /// first, and nobody who is already invited is offered.
    func matches(for draft: EventDraft) -> [GuestSuggestion] {
        guard !draft.typedGuest.isEmpty else { return [] }
        let search = AddressBook.SearchText(draft.typedGuest)
        // Lazy, so that nobody after the last match is looked at.
        let senderFirst = [true, false].lazy.flatMap { isSenders in
            contacts.lazy.filter { isFromSender($0) == isSenders }
        }
        var matches = pastGuests(in: senderFirst, except: draft.guests, matching: search, limit: Self.matchLimit)
        var seen = Set(draft.guests.map { $0.lowercased() } + matches.map(\.email))
        for email in people.list.lazy.map(\.email) {
            if matches.count == Self.matchLimit { break }
            guard let person = people.person(withEmail: email, matching: search), seen.insert(email).inserted
            else { continue }
            matches.append(GuestSuggestion(person, isPastGuest: false))
        }
        return matches
    }

    /// The match that Return adds before the user picks another. A full address stands for itself, because a longer one
    /// could be someone else's.
    static func preselected(from matches: [GuestSuggestion], for typed: String) -> GuestSuggestion? {
        EventDraft.isEmail(typed) ? matches.first { $0.email == typed.lowercased() } : matches.first
    }

    /// Who to offer before anything is typed: past guests often invited with these guests, then recent ones. The sending
    /// account's come first. People from Apple Contacts have no invites, so nobody there is more likely.
    func quickSuggestions(invitedWith guests: [String], pastInvites: [PastInvite]) -> [GuestSuggestion] {
        let guestEmails = Set(guests.map { $0.lowercased() })
        var sharedInviteCounts: [String: Int] = [:]
        for emails in pastInvites.map(\.guestEmails) where !guestEmails.isDisjoint(with: emails) {
            for email in emails { sharedInviteCounts[email, default: 0] += 1 }
        }
        let ranked = [true, false].flatMap { isSenders in
            contacts
                .filter { isFromSender($0) == isSenders }
                // Equal ones stay newest first, because sorting is stable.
                .sorted { sharedInviteCounts[$0.email, default: 0] > sharedInviteCounts[$1.email, default: 0] }
        }
        return pastGuests(in: ranked, except: guests, limit: Self.quickLimit)
    }

    private func isFromSender(_ contact: Contact) -> Bool { contact.account?.key == senderAccountKey }

    /// Each address once, stopping at the limit.
    private func pastGuests(
        in contacts: some Sequence<Contact>, except guests: [String], matching search: AddressBook.SearchText? = nil,
        limit: Int
    ) -> [GuestSuggestion] {
        var seen = Set(guests.map { $0.lowercased() })
        var suggestions: [GuestSuggestion] = []
        for contact in contacts {
            guard let person = people.person(withEmail: contact.email, matching: search),
                seen.insert(contact.email).inserted
            else { continue }
            suggestions.append(GuestSuggestion(person, isPastGuest: true))
            if suggestions.count == limit { break }
        }
        return suggestions
    }
}

extension GuestSuggestion {
    fileprivate init(_ person: AddressBook.Person, isPastGuest: Bool) {
        self.init(
            email: person.email, name: person.name.isEmpty ? nil : person.name,
            givenName: person.givenName.isEmpty ? nil : person.givenName, isPastGuest: isPastGuest)
    }
}
