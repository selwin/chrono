#if DEBUG
    import Foundation
    import SwiftData

    /// Sample meetings use reserved email domains.
    @MainActor
    enum SampleMeetings {
        static func makeContainer() throws -> ModelContainer {
            let container = try ModelContainer(
                for: Account.self, PublicHoliday.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            try reset(container.mainContext)
            return container
        }

        static func reset(_ context: ModelContext) throws {
            for account in try context.fetch(FetchDescriptor<Account>()) { context.delete(account) }
            for holiday in try context.fetch(FetchDescriptor<PublicHoliday>()) { context.delete(holiday) }
            // Saved before inserting, or the old and new meetings would share keys.
            try context.save()

            let work = Account(provider: .google, externalID: "sample-work", email: "you@example.com")
            let personal = Account(provider: .google, externalID: "sample-personal", email: "you@example.org")
            personal.state = .needsReconnect
            personal.eventsLoadedAt = Calendar.current.date(bySettingHour: 14, minute: 3, second: 0, of: .now)
            context.insert(work)
            context.insert(personal)

            let meetingURL = URL(string: "https://meet.google.com/abc-defg-hij")
            let budi = CalendarEvent.Guest(email: "budi@example.com", response: .accepted)
            let dina = CalendarEvent.Guest(email: "dina@example.com")
            let ana = CalendarEvent.Guest(email: "ana@example.com", response: .declined)

            let retro = event("Retro", from: work, day: -1, hour: 23, guests: [budi, dina])
            let crit = event("Design crit", from: work, day: 0, hour: 9, guests: [budi])
            // Always up next, whenever the samples are made.
            crit.start = Date.now.addingTimeInterval(40 * 60)
            crit.end = crit.start?.addingTimeInterval(1800)
            let review = event("Year-end review", from: work, day: 2, hour: 10, guests: [dina])
            let interview = event("Interview", from: work, day: 2, hour: 15, guests: [budi])
            let vendor = event("Vendor catch-up", from: work, day: 3, hour: 16, guests: [budi, ana])
            let planning = event("Planning", from: work, day: 4, hour: 11, guests: [budi, dina, ana])
            let club = event("Book club", from: personal, day: 5, hour: 19, guests: [ana, budi])
            let unanswered = CalendarEvent.Guest(email: work.email)
            let declined = CalendarEvent.Guest(email: work.email, response: .declined)
            let roadmap = event("Roadmap review", from: work, day: 1, hour: 14, guests: [budi, unanswered, dina])
            let townHall = event("Town hall", from: work, day: 1, hour: 17, guests: [budi, declined, dina])
            let huddles = [2, 3].map { day in
                event(
                    "Morning huddle", from: work, day: day, hour: 8, guests: [budi, unanswered, dina],
                    id: "huddle-\(day)")
            }
            for huddle in huddles {
                huddle.isRecurringOccurrence = true
                huddle.recurringEventID = "huddle"
            }
            for event in [roadmap, townHall] + huddles {
                event.isCreatedByChrono = false
                event.isOrganizer = false
                event.organizerEmail = "fajar@example.com"
                event.selfAttendeeEmail = work.email
            }
            for event in [retro, crit, vendor, club, roadmap, townHall] + huddles {
                event.meetingState = .ready
                event.meetingURL = meetingURL
            }
            review.meetingState = .pending
            interview.meetingState = .failed
            vendor.state = .cancelled
            crit.notes =
                #"Bring your <a href="https://example.com/sketches">sketches</a>.<ul><li>Icons</li><li>Colors</li></ul>"#
            crit.attachments = [
                CalendarEvent.Attachment(title: "Brand guide", url: URL(string: "https://example.com/brand.pdf")!)
            ]

            let dentist = event("Dentist", from: personal, day: 1, hour: 11, kind: .other)
            // One row, because it is in both accounts.
            let birthdays = [personal, work].map { account in
                event("Dina’s birthday", from: account, day: 1, hour: 0, kind: .birthday, lastingDays: 1)
            }
            // Already running, and ends tomorrow.
            let offsite = event("Team offsite", from: work, day: -1, hour: 0, guests: [budi, dina], lastingDays: 3)

            let others = [dentist, offsite] + birthdays
            for event in [retro, crit, review, interview, vendor, planning, club, roadmap, townHall] + huddles + others
            {
                context.insert(event)
            }
            for holiday in holidays(from: PlainDay.text(for: .now, in: .current)) { context.insert(holiday) }
            try context.save()
        }

        /// About a year of holidays in Indonesia and Singapore, starting in four days.
        private static func holidays(from today: String) -> [PublicHoliday] {
            func holiday(_ title: String, _ codes: [String], _ day: Int) -> [PublicHoliday] {
                guard let date = PlainDay.adding(day, to: today) else { return [] }
                return codes.map { code in
                    PublicHoliday(
                        regionCode: code, externalID: "\(title) \(day)", title: title, firstDay: date,
                        lastDay: date, notes: "Public holiday", downloadedAt: .now)
                }
            }
            return [
                holiday("New Year’s Day", ["ID", "SG"], 4), holiday("Isra Mikraj", ["ID"], 8),
                holiday("Chinese New Year", ["ID", "SG"], 40), holiday("Chinese New Year", ["SG"], 41),
                holiday("Chinese New Year", ["SG"], 42),
                holiday("Bali’s Day of Silence and Hindu New Year (Nyepi)", ["ID"], 70),
                holiday("Eid al-Fitr", ["ID", "SG"], 72), holiday("Eid al-Fitr", ["ID"], 73),
                holiday("Good Friday", ["ID", "SG"], 88), holiday("Labor Day", ["ID", "SG"], 124),
                holiday("Ascension Day", ["ID"], 129), holiday("Eid al-Adha", ["ID", "SG"], 140),
                holiday("Vesak", ["ID", "SG"], 143), holiday("Pancasila Day", ["ID"], 155),
                holiday("National Day", ["SG"], 224), holiday("Independence Day", ["ID"], 232),
                holiday("Deepavali", ["SG"], 304), holiday("Christmas", ["ID", "SG"], 362),
            ]
            .flatMap(\.self)
        }

        private static func event(
            _ title: String, from account: Account, day: Int, hour: Int, kind: CalendarEvent.Kind = .meeting,
            guests: [CalendarEvent.Guest] = [], id: String? = nil, lastingDays days: Int? = nil
        ) -> CalendarEvent {
            let today = Calendar.current.startOfDay(for: .now)
            let start = Calendar.current.date(byAdding: DateComponents(day: day, hour: hour), to: today)!
            let firstDay = days.map { _ in PlainDay.text(for: start, in: .current) }
            let lastDay = days.flatMap { days in firstDay.flatMap { PlainDay.adding(days - 1, to: $0) } }
            return CalendarEvent(
                account: account, externalID: id ?? title, title: title, kind: kind,
                start: days == nil ? start : nil, end: days == nil ? start.addingTimeInterval(1800) : nil,
                firstDay: firstDay, lastDay: lastDay, guests: guests,
                calendarURL: URL(string: "https://calendar.google.com/calendar/"))
        }
    }
#endif
