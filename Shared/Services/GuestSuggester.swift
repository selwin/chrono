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

    private static let limit = 5

    /// Recent guests while no name or address is being typed. After that, matching past guests, then matching people
    /// from Apple Contacts. The sending account's guests come first, and each address is offered once.
    func suggestions(for draft: EventDraft) -> [GuestSuggestion] {
        let search = draft.guestPrefix.isEmpty ? nil : AddressBook.SearchText(draft.guestPrefix)
        // Includes `guestPrefix`, so an address typed in full isn't suggested. Longer ones that start with it are.
        var seen = Set(draft.guests.map { $0.lowercased() })
        var suggestions: [GuestSuggestion] = []

        for isFromSender in [true, false] {
            for contact in contacts where (contact.account?.key == senderAccountKey) == isFromSender {
                guard let person = people.person(withEmail: contact.email, matching: search),
                    seen.insert(contact.email).inserted
                else { continue }
                suggestions.append(GuestSuggestion(person, isPastGuest: true))
                if suggestions.count == Self.limit { return suggestions }
            }
        }
        // Without an invite date, nobody here is more likely than the others until something is typed.
        guard let search else { return suggestions }
        for email in people.list.map(\.email) {
            guard let person = people.person(withEmail: email, matching: search), seen.insert(email).inserted
            else { continue }
            suggestions.append(GuestSuggestion(person, isPastGuest: false))
            if suggestions.count == Self.limit { break }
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
