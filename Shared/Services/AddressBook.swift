import Contacts

/// Reads names and email addresses from Apple Contacts.
struct AddressBook: Sendable {
    /// One of someone's addresses. A person with two is listed twice.
    struct Person: Equatable, Sendable {
        /// Empty if their card has none.
        let name: String
        /// Lowercase, like `Contact.email`.
        let email: String
    }

    enum Access {
        case notAsked
        case allowed
        /// macOS won't ask again. Only System Settings can change it.
        case refused
    }

    var access: Access {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined: .notAsked
        case .authorized: .allowed
        default: .refused
        }
    }

    /// macOS shows its question only the first time. Read `access` for the answer.
    func requestAccess() async {
        _ = try? await CNContactStore().requestAccess(for: .contacts)
    }

    /// Everyone with an email address. Empty without access, or if Contacts can't be read.
    /// Concurrent, because reading waits for the whole list.
    @concurrent func loadPeople() async -> [Person] {
        // Reading without having asked could make macOS ask.
        guard access == .allowed else { return [] }
        let request = CNContactFetchRequest(keysToFetch: [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactEmailAddressesKey as CNKeyDescriptor,
        ])
        request.sortOrder = .userDefault
        var people: [Person] = []
        do {
            try CNContactStore().enumerateContacts(with: request) { contact, _ in
                people += Self.people(from: contact)
            }
        } catch {
            return []
        }
        return people
    }

    /// Leaves out addresses the Guests field would refuse.
    static func people(from contact: CNContact) -> [Person] {
        let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
        return contact.emailAddresses
            .map { ($0.value as String).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter(EventDraft.isEmail)
            .map { Person(name: name, email: $0) }
    }
}

extension AddressBook.Person {
    /// Whether the email starts with `typed`, or each typed word starts a word of the name.
    func matches(_ typed: String) -> Bool {
        let typedWords = Self.words(in: typed)
        guard !typedWords.isEmpty else { return false }
        if email.hasPrefix(typed.lowercased()) { return true }
        let nameWords = Self.words(in: name)
        return typedWords.allSatisfy { typedWord in nameWords.contains { $0.hasPrefix(typedWord) } }
    }

    /// Without case or accents, so "jose" finds "José".
    private static func words(in text: String) -> [Substring] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { $0.isWhitespace || $0 == "-" }
    }
}
