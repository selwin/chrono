import Foundation
import Testing

struct EventDraftTests {
    private let now = Date(timeIntervalSince1970: 1_798_261_200)  // Sat, 26 Dec 2026, 13:00 in Shanghai.
    private var draft = EventDraft()

    /// Starts valid: an hour from `now`.
    init() throws {
        draft.title = "Sync"
        draft.guestText = "budi@example.com"
        draft.day = DateComponents(year: 2026, month: 12, day: 26)
        draft.time = DateComponents(hour: 14, minute: 0)
        draft.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
    }

    @Test mutating func onlyGuestsAreOptional() {
        #expect(draft.errors(now: now).isEmpty)

        draft.guestText = ""
        #expect(draft.errors(now: now).isEmpty)

        draft.title = "  "
        draft.day = nil
        draft.time = nil
        #expect(draft.errors(now: now) == [.missingTitle, .missingDay, .missingTime])
    }

    @Test mutating func guestsMustBeEmailAddresses() {
        draft.guestText = "budi@example.com, budi, ana@example, <dina@example.com>, ana..lee@example.com"
        #expect(draft.errors(now: now) == [.invalidGuests])
        #expect(draft.invalidGuests == ["budi", "ana@example", "<dina@example.com>", "ana..lee@example.com"])
    }

    /// Create stays disabled either way, because `errors` counts the unfinished one.
    @Test(arguments: [("an", []), ("budi, an", ["budi"]), ("an, an", ["an"]), ("an,", ["an"]), ("budi san", [])])
    mutating func anUnfinishedGuestIsNotCalledInvalidYet(typed: String, invalid: [String]) {
        draft.guestText = typed
        #expect(draft.invalidFinishedGuests == invalid)
        #expect(draft.errors(now: now) == [.invalidGuests])
    }

    @Test mutating func guestsAreSplitAndListedOnce() {
        draft.guestText = "budi@example.com, ana@example.com;dina@example.com\nBudi@Example.com,"
        #expect(draft.guests == ["budi@example.com", "ana@example.com", "dina@example.com"])
    }

    private func contacts(from id: String, _ emails: String...) -> [Contact] {
        let account = Account(provider: .google, externalID: id, email: "\(id)@example.com")
        return emails.map { Contact(account: account, email: $0) }
    }

    private func suggestedEmails(
        newestFirst: [Contact], preferredAccountKey: String? = nil, people: [AddressBook.Person] = []
    ) -> [String] {
        draft.guestSuggestions(newestFirst: newestFirst, preferredAccountKey: preferredAccountKey, people: people)
            .map(\.email)
    }

    @Test mutating func theSendersGuestsAreSuggestedFirstAndEachOnce() {
        let matches =
            contacts(from: "1", "a1@example.com", "a2@example.com")
            + contacts(from: "2", "a3@example.com", "a1@example.com", "a4@example.com")
        draft.guestText = "a"
        #expect(
            suggestedEmails(newestFirst: matches, preferredAccountKey: "google:2")
                == ["a3@example.com", "a1@example.com", "a4@example.com", "a2@example.com"])
    }

    /// The repeated address doesn't use up a place, and the sender's oldest contact still gets one.
    @Test mutating func onlyTheFirstFiveGuestsAreSuggested() {
        let matches =
            contacts(
                from: "1", "a1@example.com", "a2@example.com", "a3@example.com", "a4@example.com", "a5@example.com")
            + contacts(from: "2", "a1@example.com", "a6@example.com")
        draft.guestText = "a"
        #expect(
            suggestedEmails(newestFirst: matches, preferredAccountKey: "google:2")
                == ["a1@example.com", "a6@example.com", "a2@example.com", "a3@example.com", "a4@example.com"])
    }

    @Test mutating func guestsAlreadyInTheFieldAreNotSuggested() {
        let ana = contacts(from: "1", "ana@example.com")
        let andi = contacts(from: "1", "andi@example.com")
        draft.guestText = "Ana@example.com, an"
        #expect(suggestedEmails(newestFirst: ana + andi) == ["andi@example.com"])

        // Typed in full, so there is nothing left to complete.
        draft.guestText = "ana@example.com"
        #expect(suggestedEmails(newestFirst: ana).isEmpty)
    }

    /// Someone who is also a past guest is offered once, as a past guest.
    @Test mutating func peopleAreSuggestedAfterPastGuests() {
        let people = [
            AddressBook.Person(name: "Ana Lee", email: "lee@example.com"),
            AddressBook.Person(name: "Ana Lee", email: "ana@example.com"),
            AddressBook.Person(name: "", email: "ana@work.example"),
            AddressBook.Person(name: "Budi", email: "budi@example.com"),
        ]
        draft.guestText = "ana"
        #expect(
            draft.guestSuggestions(
                newestFirst: contacts(from: "1", "ana@example.com"), preferredAccountKey: nil, people: people)
                == [
                    .init(email: "ana@example.com", isPastGuest: true),
                    .init(email: "lee@example.com", name: "Ana Lee", isPastGuest: false),
                    .init(email: "ana@work.example", isPastGuest: false),
                ])

        let fivePastGuests = contacts(
            from: "1", "ana1@example.com", "ana2@example.com", "ana3@example.com", "ana4@example.com",
            "ana5@example.com")
        #expect(suggestedEmails(newestFirst: fivePastGuests, people: people) == fivePastGuests.map(\.email))
    }

    @Test(arguments: [
        ("an", "ana@example.com, "),
        ("budi@example.com,an", "budi@example.com,ana@example.com, "),
        ("budi@example.com; an", "budi@example.com; ana@example.com, "),
        ("budi@example.com an", "budi@example.com ana@example.com, "),
        ("budi@example.com, ana le", "budi@example.com, ana@example.com, "),
        ("budi@example.com ana le", "budi@example.com ana@example.com, "),
    ])
    mutating func pickingAGuestReplacesOnlyWhatIsBeingTyped(typed: String, completed: String) {
        draft.guestText = typed
        #expect(draft.guestText(completedWith: "ana@example.com") == completed)
    }

    @Test(arguments: [
        ("", ""), ("An", "An"), ("budi@example.com, an", "an"), ("budi@example.com, ", ""),
        ("budi san", "budi san"), ("budi ", "budi"), ("budi@example.com ana le", "ana le"), ("budi@example.com ", ""),
        ("ana budi@example.com", "ana budi@example.com"),
    ])
    mutating func onlyTheTextAfterTheLastFinishedGuestIsMatched(typed: String, prefix: String) {
        draft.guestText = typed
        #expect(draft.guestPrefix == prefix)
    }

    @Test mutating func theTimeZoneDecidesWhetherTheStartHasPassed() throws {
        #expect(draft.start == now.addingTimeInterval(3600))

        // 14:00 in Auckland was hours ago.
        draft.timeZone = try #require(TimeZone(identifier: "Pacific/Auckland"))
        #expect(draft.errors(now: now) == [.startsInPast])
    }

    /// New York's clocks go from 02:00 to 03:00 on 14 March 2027.
    @Test(arguments: [(1, false), (2, true), (3, false)])
    mutating func aTimeSkippedByDaylightSavingIsRefused(hour: Int, isSkipped: Bool) throws {
        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        draft.day = DateComponents(year: 2027, month: 3, day: 14)
        draft.time = DateComponents(hour: hour, minute: 30)
        #expect(draft.errors(now: now) == (isSkipped ? [.skippedTime] : []))

        // Only the hour and minute matter, whatever else the components carry.
        draft.time?.timeZone = draft.timeZone
        #expect(draft.errors(now: now) == (isSkipped ? [.skippedTime] : []))
    }
}
