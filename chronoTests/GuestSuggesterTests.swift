import Testing

struct GuestSuggesterTests {
    private func contacts(from id: String, _ emails: String...) -> [Contact] {
        let account = Account(provider: .google, externalID: id, email: "\(id)@example.com")
        return emails.map { Contact(account: account, email: $0) }
    }

    /// Quick suggestions for a blank field, and matches for anything else.
    private func suggestions(
        for guestText: String, guests: [String] = [], contacts: [Contact], sender: String? = nil,
        people: [AddressBook.Person] = [], pastInvites: [PastInvite] = []
    ) -> [GuestSuggestion] {
        var draft = EventDraft()
        for guest in guests { draft.addGuest(guest) }
        draft.guestText = guestText
        let suggester = GuestSuggester(contacts: contacts, senderAccountKey: sender, people: .init(people))
        return guestText.isEmpty
            ? suggester.quickSuggestions(invitedWith: guests, pastInvites: pastInvites) : suggester.matches(for: draft)
    }

    private func emails(
        for guestText: String, guests: [String] = [], contacts: [Contact], sender: String? = nil,
        people: [AddressBook.Person] = [], pastInvites: [PastInvite] = []
    ) -> [String] {
        suggestions(
            for: guestText, guests: guests, contacts: contacts, sender: sender, people: people,
            pastInvites: pastInvites
        ).map(\.email)
    }

    @Test(arguments: ["", "a"])
    func theSendersGuestsComeFirstAndEachOnce(typed: String) {
        let contacts =
            contacts(from: "1", "a1@example.com", "a2@example.com")
            + contacts(from: "2", "a3@example.com", "a1@example.com", "a4@example.com")
        #expect(
            emails(for: typed, contacts: contacts, sender: "google:2")
                == ["a3@example.com", "a1@example.com", "a4@example.com", "a2@example.com"])
    }

    /// The repeated address doesn't use up a place, and the sender's oldest contact still gets one.
    @Test(arguments: [("", 4), ("a", 5)])
    func onlyAFewAreSuggested(typed: String, limit: Int) {
        let contacts =
            contacts(
                from: "1", "a1@example.com", "a2@example.com", "a3@example.com", "a4@example.com", "a5@example.com")
            + contacts(from: "2", "a1@example.com", "a6@example.com")
        let expected = ["a1@example.com", "a6@example.com", "a2@example.com", "a3@example.com", "a4@example.com"]
        #expect(emails(for: typed, contacts: contacts, sender: "google:2") == Array(expected.prefix(limit)))
    }

    @Test func aBlankFieldOffersOnlyPastGuests() {
        let people = [
            AddressBook.Person(name: "Budi Santoso", givenName: "Budi", email: "budi@example.com"),
            AddressBook.Person(name: "Dina", email: "dina@example.com"),
        ]
        let contacts = contacts(from: "1", "budi@example.com", "ana@example.com")
        #expect(
            suggestions(for: "", contacts: contacts, people: people) == [
                .init(email: "budi@example.com", name: "Budi Santoso", givenName: "Budi", isPastGuest: true),
                .init(email: "ana@example.com", isPastGuest: true),
            ])
    }

    @Test func peopleInvitedWithTheGuestsComeFirst() {
        let account = Account(provider: .google, externalID: "1", email: "1@example.com")
        let emails = [
            "ana@example.com", "budi@example.com", "dina@example.com", "maya@example.com", "rani@example.com",
        ]
        let contacts = emails.map { Contact(account: account, email: $0) }
        let invites = [
            ["budi@example.com", "rani@example.com", "maya@example.com"], ["budi@example.com", "rani@example.com"],
            ["dina@example.com", "ana@example.com"],
        ].enumerated().map { index, guests in
            PastInvite(
                account: account, meetingKey: "\(index)", title: "Sync", guestEmails: guests, startsAt: .now,
                confirmedAt: .now)
        }
        #expect(
            self.emails(
                for: "", guests: ["Budi@example.com"], contacts: contacts, sender: account.key, pastInvites: invites)
                == ["rani@example.com", "maya@example.com", "ana@example.com", "dina@example.com"])
    }

    @Test(arguments: [("", ["andi@example.com", "budi@example.com"]), ("an", ["andi@example.com"])])
    func invitedGuestsAreNotSuggested(typed: String, expected: [String]) {
        let contacts = contacts(from: "1", "ana@example.com", "andi@example.com", "budi@example.com")
        #expect(emails(for: typed, guests: ["Ana@example.com"], contacts: contacts) == expected)
    }

    /// Return must not turn a full address into a longer one that someone else has.
    @Test(arguments: [
        ("an", "ana@example.com.au"), ("Ana@example.com", "ana@example.com"), ("ana@example.co", nil),
    ])
    func aFullAddressPreselectsOnlyItself(typed: String, preselected: String?) {
        let matches = suggestions(for: typed, contacts: contacts(from: "1", "ana@example.com.au", "ana@example.com"))
        #expect(matches.count == 2)
        #expect(GuestSuggester.preselected(from: matches, for: typed)?.email == preselected)
    }

    @Test func aPastGuestIsFoundByNameBeforeOtherPeople() {
        let people = [
            AddressBook.Person(name: "Budi Hartono", email: "hartono@example.com"),
            AddressBook.Person(name: "Budi Santoso", email: "bsantoso@example.com"),
        ]
        let contacts = contacts(from: "1", "ana@example.com", "bsantoso@example.com")
        #expect(
            emails(for: "budi", contacts: contacts, people: people) == ["bsantoso@example.com", "hartono@example.com"])
    }

    @Test func aPastGuestIsFoundByAnyNameForTheirAddress() {
        let people = [
            AddressBook.Person(name: "Office Lead", email: "lead@example.com"),
            AddressBook.Person(name: "Budi Santoso", email: "shared@example.com"),
            AddressBook.Person(name: "Office", email: "shared@example.com"),
        ]
        #expect(
            suggestions(for: "office", contacts: contacts(from: "1", "shared@example.com"), people: people) == [
                .init(email: "shared@example.com", name: "Office", isPastGuest: true),
                .init(email: "lead@example.com", name: "Office Lead", isPastGuest: false),
            ])
    }

    /// Someone who is also a past guest is offered once, as a past guest.
    @Test func peopleFillThePlacesAfterPastGuests() {
        let people = [
            AddressBook.Person(name: "Ana Lee", email: "lee@example.com"),
            AddressBook.Person(name: "Ana Lee", email: "ana@example.com"),
            AddressBook.Person(name: "", email: "ana@work.example"),
            AddressBook.Person(name: "Budi", email: "budi@example.com"),
        ]
        #expect(
            suggestions(for: "ana", contacts: contacts(from: "1", "ana@example.com"), people: people) == [
                .init(email: "ana@example.com", name: "Ana Lee", isPastGuest: true),
                .init(email: "lee@example.com", name: "Ana Lee", isPastGuest: false),
                .init(email: "ana@work.example", isPastGuest: false),
            ])

        let fivePastGuests = contacts(
            from: "1", "ana1@example.com", "ana2@example.com", "ana3@example.com", "ana4@example.com",
            "ana5@example.com")
        #expect(emails(for: "ana", contacts: fivePastGuests, people: people) == fivePastGuests.map(\.email))
    }
}
