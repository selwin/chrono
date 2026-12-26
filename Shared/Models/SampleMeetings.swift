import Foundation
import SwiftData

/// Sample meetings use reserved email domains.
@MainActor
enum SampleMeetings {
    static func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer(
            for: Account.self, CalendarEvent.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        try reset(container.mainContext)
        return container
    }

    static func reset(_ context: ModelContext) throws {
        for account in try context.fetch(FetchDescriptor<Account>()) { context.delete(account) }
        // Saved before inserting, or the old and new meetings would share keys.
        try context.save()

        let work = Account(provider: .google, externalID: "sample-work", email: "you@example.com")
        let personal = Account(provider: .google, externalID: "sample-personal", email: "you@example.org")
        personal.state = .needsReconnect
        personal.eventsLoadedAt = Calendar.current.date(bySettingHour: 14, minute: 3, second: 0, of: .now)
        context.insert(work)
        context.insert(personal)

        let meetURL = URL(string: "https://meet.google.com/abc-defg-hij")
        let budi = CalendarEvent.Guest(email: "budi@example.com", response: .accepted)
        let dina = CalendarEvent.Guest(email: "dina@example.com")
        let ana = CalendarEvent.Guest(email: "ana@example.com", response: .declined)

        let sync = event("Project sync", from: work, day: 1, hour: 10, guests: [budi, dina])
        sync.meetState = .ready
        sync.meetURL = meetURL
        let crit = event("Design crit", from: work, day: 1, hour: 14, guests: [dina])
        crit.meetState = .pending
        let interview = event("Interview", from: work, day: 2, hour: 9, guests: [budi])
        interview.meetState = .failed
        let review = event("Budget review", from: work, day: 3, hour: 16, guests: [budi, ana])
        review.state = .cancelled
        let club = event("Book club", from: personal, day: 4, hour: 19, guests: [ana, budi])
        club.meetState = .ready
        club.meetURL = meetURL

        for event in [sync, crit, interview, review, club] { context.insert(event) }
        try context.save()
    }

    private static func event(
        _ title: String, from account: Account, day: Int, hour: Int, guests: [CalendarEvent.Guest]
    ) -> CalendarEvent {
        let today = Calendar.current.startOfDay(for: .now)
        let start = Calendar.current.date(byAdding: DateComponents(day: day, hour: hour), to: today)!
        return CalendarEvent(
            account: account, externalID: title, title: title, start: start, end: start.addingTimeInterval(1800),
            guests: guests, calendarURL: URL(string: "https://calendar.google.com/calendar/"))
    }
}
