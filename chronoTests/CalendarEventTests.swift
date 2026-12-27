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
            for: Account.self, CalendarEvent.self,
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
        #expect(try context.fetch(CalendarEvent.bySoonest).map(\.title) == ["a", "b", "later"])
    }

    @Test func meetingsLeaveTheListADayAfterTheyEnd() {
        let end = Date.now
        let event = CalendarEvent(account: account, externalID: "1", title: "Sync", start: end, end: end)
        let day: TimeInterval = 24 * 60 * 60
        #expect(event.isListed(at: end.addingTimeInterval(day - 1)))
        #expect(!event.isListed(at: end.addingTimeInterval(day + 1)))

        // Google can leave the times out of a cancelled event.
        event.end = nil
        #expect(event.isListed(at: end.addingTimeInterval(day + 1)))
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
