import Foundation
import SwiftData
import Testing

@MainActor
struct MeetingComposerTests {
    private let container: ModelContainer
    private let composer: MeetingComposer

    init() throws {
        container = try ModelContainer(
            for: Account.self, CalendarEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        composer = MeetingComposer(container: container)
        composer.draft.title = " Sync "
        composer.draft.guestText = "ana@example.com"
        let tomorrow = Date.now.addingTimeInterval(86400)
        composer.draft.day = composer.draft.calendar.dateComponents([.year, .month, .day], from: tomorrow)
        composer.draft.time = DateComponents(hour: 14, minute: 0)
    }

    private func addAccount(_ id: String, _ email: String, state: Account.State = .connected) {
        let account = Account(provider: .google, externalID: id, email: email)
        account.state = state
        container.mainContext.insert(account)
    }

    private func events() throws -> [CalendarEvent] {
        try container.mainContext.fetch(CalendarEvent.bySoonest)
    }

    @Test func createSavesTheMeetingAndStartsANewDraft() throws {
        addAccount("1", "a@example.com")
        let draft = composer.draft

        try #require(composer.create())
        let event = try #require(try events().first)
        #expect(event.title == "Sync")
        #expect(event.start == draft.start)
        #expect(event.end == draft.end)
        #expect(event.guests == [CalendarEvent.Guest(email: "ana@example.com")])
        #expect(composer.draft.title.isEmpty)
        #expect(composer.draft.id != draft.id)
    }

    @Test func senderIsTheFirstConnectedAccount() {
        addAccount("1", "a@example.com", state: .needsReconnect)
        addAccount("2", "c@example.com")
        addAccount("3", "b@example.com")
        #expect(composer.sender?.email == "b@example.com")
    }

    @Test func createNeedsAConnectedAccount() throws {
        let id = composer.draft.id
        #expect(!composer.create())
        #expect(composer.errorMessage == "There is no connected sample account.")
        #expect(composer.draft.id == id)
        #expect(try events().isEmpty)
    }

    /// The start can pass while the form is open.
    @Test func createChecksTheDraftAgain() throws {
        addAccount("1", "a@example.com")
        let id = composer.draft.id
        composer.draft.day = DateComponents(year: 2020, month: 1, day: 1)
        #expect(!composer.create())
        #expect(composer.errorMessage?.contains("Check the details") == true)
        #expect(composer.draft.id == id)
        #expect(try events().isEmpty)
    }

    @Test func editingTheDraftClearsTheCreationError() {
        #expect(!composer.create())
        #expect(composer.errorMessage != nil)

        composer.draft.title = "Edited"
        #expect(composer.errorMessage == nil)
    }
}
