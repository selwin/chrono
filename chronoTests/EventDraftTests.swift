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
        #expect(draft.errors(now: now) == (isSkipped ? [.missingStart] : []))

        // Only the hour and minute matter, whatever else the components carry.
        let timeZone = draft.timeZone
        draft.time?.timeZone = timeZone
        #expect(draft.errors(now: now) == (isSkipped ? [.missingStart] : []))
    }

    private func clock(_ hour: Int, _ minute: Int = 0) -> DateComponents { DateComponents(hour: hour, minute: minute) }

    @Test mutating func movingTheStartKeepsTheLength() {
        draft.endTime = clock(15, 30)
        #expect(draft.minutes == 90)

        draft.moveStart(day: draft.day, time: clock(23))
        #expect(draft.endDay == DateComponents(year: 2026, month: 12, day: 27))
        #expect(draft.endTime == clock(0, 30))

        draft.moveStart(day: DateComponents(year: 2026, month: 12, day: 31), time: draft.time)
        #expect(draft.endDay == DateComponents(year: 2027, month: 1, day: 1))
        #expect(draft.endTime == clock(0, 30))
        #expect(draft.errors(now: now).isEmpty)
    }

    /// New York's clocks go from 02:00 to 03:00 on 14 March 2027.
    @Test(arguments: [(14, 10, 12), (15, 1, 3)])
    mutating func movingTheStartOffAClockChangeKeepsTheLength(day: Int, startHour: Int, endHour: Int) throws {
        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        draft.day = DateComponents(year: 2027, month: 3, day: 14)
        draft.time = clock(1)
        draft.endTime = clock(4)
        #expect(draft.minutes == 120)

        draft.moveStart(day: DateComponents(year: 2027, month: 3, day: day), time: clock(startHour))
        #expect(draft.minutes == 120)
        #expect(draft.endTime == clock(endHour))
    }

    @Test mutating func theEndCanBeOnALaterDay() {
        draft.endDay = DateComponents(year: 2026, month: 12, day: 28)
        #expect(draft.endTime == clock(15))
        #expect(draft.end == draft.start?.addingTimeInterval(49 * 60 * 60))
    }

    @Test mutating func anEndThatIsNotAfterTheStartIsRefusedUntilEitherMoves() {
        for end in [clock(14), clock(13)] {
            draft.endTime = end
            #expect(draft.errors(now: now) == [.endsBeforeStart])
            #expect(draft.endTime == end)
        }

        // The end stays, and once it is valid its length is kept again.
        draft.moveStart(day: draft.day, time: clock(12, 30))
        #expect(draft.endTime == clock(13))
        #expect(draft.minutes == 30)
        draft.moveStart(day: draft.day, time: clock(16))
        #expect(draft.endTime == clock(16, 30))
    }

    @Test mutating func thereIsNoEndWithoutAStart() {
        draft.time = nil
        draft.endTime = clock(17)
        #expect(draft.endDay == nil)
        #expect(draft.endTime == nil)

        draft.time = clock(14)
        #expect(draft.endTime == clock(15))
    }

    /// New York's clocks go from 02:00 to 03:00 on 14 March 2027.
    @Test mutating func anEndSkippedByDaylightSavingIsRefused() throws {
        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        draft.day = DateComponents(year: 2027, month: 3, day: 14)
        draft.time = clock(1, 30)
        // An hour later the clock shows 03:30, which exists.
        #expect(draft.endTime == clock(3, 30))
        #expect(draft.errors(now: now).isEmpty)

        draft.endTime = clock(2, 30)
        let errors = draft.errors(now: now)
        #expect(errors == [.missingEnd])
        #expect(
            draft.timeErrorText(errors)
                == "02:30 doesn't exist in New York on this day, because clocks go forward.")

        #expect(draft.endTimeChoices.prefix(3).map(\.time) == [clock(1, 45), clock(3), clock(3, 15)])
        #expect(draft.endTimeChoices.prefix(3).map(\.minutes) == [15, 30, 45])
    }

    @Test mutating func endTimesAreOfferedAfterTheStart() {
        #expect(draft.endTimeChoices.first?.time == clock(14, 15))
        #expect(draft.endTimeChoices.last?.time == clock(23, 45))

        draft.endDay = DateComponents(year: 2026, month: 12, day: 27)
        #expect(draft.endTimeChoices.first?.time == clock(0))
        #expect(draft.endTimeChoices.first?.minutes == 600)
    }

    @Test mutating func theFooterSaysWhatToFixOrWhatCreateDoes() {
        func note() -> String? { draft.footerNote(draft.errors(now: now)) }
        #expect(note() == "Emails 1 guest")
        draft.guestText = "budi@example.com, ana@example.com"
        #expect(note() == "Emails 2 guests")
        draft.guestText = "budi@example.com, an"
        #expect(note() == "Finish adding the guest")
        draft.guestText = "budi, "
        #expect(note() == "Fix the guest's address")
        draft.guestText = ""
        #expect(note() == "Sends no emails")

        draft.endTime = clock(13)
        #expect(note() == "Choose a later end")
        draft.endTime = clock(15)
        draft.moveStart(day: draft.day, time: clock(9))
        #expect(note() == "Choose another time")

        draft.time = nil
        #expect(note() == nil)
    }

    @Test mutating func theTimeZoneTextFollowsTheChosenDay() throws {
        #expect(draft.timeZoneText(now: now) == "GMT+8")

        draft.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        #expect(draft.timeZoneText(now: now) == "GMT+0")
        draft.day = DateComponents(year: 2027, month: 7, day: 1)
        #expect(draft.timeZoneText(now: now) == "GMT+1")
    }

    @Test mutating func onlyAnotherYearIsShown() throws {
        #expect(try #require(draft.startDayText(now: now)).contains("2026") == false)
        draft.day = DateComponents(year: 2027, month: 3, day: 28)
        #expect(try #require(draft.startDayText(now: now)).contains("2027"))
    }
}
