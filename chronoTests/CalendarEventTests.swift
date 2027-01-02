import Foundation
import SwiftData
import Testing

@MainActor
struct CalendarEventTests {
    private let container: ModelContainer
    private let account = Account(provider: .google, externalID: "1", email: "budi@example.com")
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(
            for: Account.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        context.insert(account)
    }

    private func addEvent(_ id: String, start: Date = .now) {
        context.insert(
            CalendarEvent(
                account: account, externalID: id, title: id, start: start, end: start.addingTimeInterval(1800)))
    }

    @Test func soonestMeetingComesFirst() throws {
        let now = Date.now
        addEvent("later", start: now.addingTimeInterval(60))
        addEvent("b", start: now)
        addEvent("a", start: now)
        for (id, day) in [("tomorrow", "2026-12-29"), ("today", "2026-12-28")] {
            context.insert(CalendarEvent(account: account, externalID: id, title: id, firstDay: day, lastDay: day))
        }
        #expect(
            try context.fetch(CalendarEvent.bySoonest).map(\.title) == ["today", "tomorrow", "a", "b", "later"])
    }

    @Test func meetingsLeaveTheListADayAfterTheyEnd() {
        let end = Date.now
        let day: TimeInterval = 24 * 60 * 60
        #expect(CalendarEvent.isListed(endingAt: end, at: end.addingTimeInterval(day - 1)))
        #expect(!CalendarEvent.isListed(endingAt: end, at: end.addingTimeInterval(day + 1)))

        #expect(CalendarEvent.isListed(endingAt: nil, at: end))
    }

    @Test func removingAnAccountRemovesOnlyItsMeetings() throws {
        let other = Account(provider: .google, externalID: "2", email: "ana@example.com")
        context.insert(other)
        addEvent("mine")
        context.insert(CalendarEvent(account: other, externalID: "1", title: "theirs", start: .now, end: .now))
        try context.save()

        context.delete(account)
        try context.save()
        #expect(try context.fetch(CalendarEvent.bySoonest).map(\.title) == ["theirs"])
    }

    /// The file has sample meetings, saved just before `selfAttendeeEmail` was added.
    @Test func aDatabaseFromAnOlderVersionCanStillBeRead() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "chrono.store")
        try FileManager.default.copyItem(at: Fixture.url("before-replies", "store"), to: url)

        let oldContainer = try AccountService.openContainer(at: url)
        // Reading a context's models crashes once its container is gone.
        defer { withExtendedLifetime(oldContainer) {} }
        let context = oldContainer.mainContext
        let events = try context.fetch(CalendarEvent.bySoonest)
        #expect(
            events.map(\.title) == [
                "Retro", "Design crit", "Year-end review", "Interview", "Vendor catch-up", "Planning", "Book club",
            ])
        #expect(events.allSatisfy { !$0.guests.isEmpty && $0.account != nil })
        #expect(events.allSatisfy { $0.selfAttendeeEmail == nil && $0.recurringEventID == nil && $0.iCalUID == nil })
        #expect(events.allSatisfy { $0.kind == nil && !$0.isAllDay && $0.firstDay == nil })
        let crit = try #require(events.first { $0.title == "Design crit" })
        #expect(crit.attachments.map(\.title) == ["Brand guide"])
        #expect(events.map(\.isRecurringOccurrence) == [false, false, false, false, false, true, false])
        let accounts = try context.fetch(FetchDescriptor<Account>())
        #expect(accounts.count == 2)
        #expect(accounts.allSatisfy { $0.syncToken == nil && $0.lastFullSyncAt == nil })
        #expect(try context.fetch(FetchDescriptor<Contact>()).map(\.email) == ["budi@example.com"])
        #expect(try context.fetch(FetchDescriptor<PastInvite>()).map(\.guestEmails) == [["budi@example.com"]])
    }

    @Test func resettingRestoresDeletedSampleMeetings() throws {
        let sampleContainer = try SampleMeetings.makeContainer()
        let samples = sampleContainer.mainContext
        let titles = try samples.fetch(CalendarEvent.bySoonest).map(\.title)
        for event in try samples.fetch(CalendarEvent.bySoonest).prefix(2) { samples.delete(event) }
        try samples.save()
        try SampleMeetings.reset(samples)
        #expect(try samples.fetch(CalendarEvent.bySoonest).map(\.title) == titles)
    }
}
