import Contacts

/// Reads names and email addresses from Apple Contacts.
struct AddressBook: Sendable {
    /// One of someone's addresses. A person with two is listed twice.
    struct Person: Equatable, Sendable {
        /// Empty if their card has none.
        let name: String
        /// Empty if their card has none, such as a company's.
        var givenName = ""
        /// Lowercase, like `Contact.email`.
        let email: String
    }

    struct People: Equatable, Sendable {
        /// In Apple Contacts order.
        let list: [Person]
        /// Everyone with a name, by address, because several cards can share one.
        private let named: [String: [Person]]

        init(_ list: [Person] = []) {
            self.list = list
            named = Dictionary(grouping: list.filter { !$0.name.isEmpty }, by: \.email)
        }

        /// The first match among the cards with this address, or the first card if `search` is nil.
        /// Without a name if no card has one.
        func person(withEmail email: String, matching search: SearchText? = nil) -> Person? {
            let cards = named[email] ?? [Person(name: "", email: email)]
            guard let search else { return cards.first }
            return cards.first(where: search.matches)
        }
    }

    /// Offered instead of Apple Contacts, so previews never show real people.
    var samplePeople: People?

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
    @concurrent func loadPeople() async -> People {
        if let samplePeople { return samplePeople }
        // Reading without having asked could make macOS ask.
        guard access == .allowed else { return People() }
        let request = CNContactFetchRequest(keysToFetch: [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactGivenNameKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
        ])
        request.sortOrder = .userDefault
        var people: [Person] = []
        do {
            try CNContactStore().enumerateContacts(with: request) { contact, _ in
                people += Self.people(from: contact)
            }
        } catch {
            return People()
        }
        return People(people)
    }

    /// Leaves out addresses the Guests field would refuse.
    static func people(from contact: CNContact) -> [Person] {
        let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
        return contact.emailAddresses
            .map { ($0.value as String).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter(EventDraft.isEmail)
            .map { Person(name: name, givenName: contact.givenName, email: $0) }
    }
}

extension AddressBook {
    /// What is being typed, split into words once because it is compared with everyone.
    struct SearchText {
        private let emailStart: String
        private let words: [Substring]

        init(_ typed: String) {
            emailStart = typed.lowercased()
            words = Self.words(in: typed)
        }

        /// Whether the email starts with the text, or each typed word starts a word of the name.
        func matches(_ person: Person) -> Bool {
            guard !words.isEmpty else { return false }
            if person.email.hasPrefix(emailStart) { return true }
            let nameWords = Self.words(in: person.name)
            return words.allSatisfy { word in nameWords.contains { $0.hasPrefix(word) } }
        }

        /// Without case or accents, so "jose" finds "José".
        private static func words(in text: String) -> [Substring] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .split { $0.isWhitespace || $0 == "-" }
        }
    }
}
