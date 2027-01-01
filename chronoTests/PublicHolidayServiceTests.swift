import Foundation
import SwiftData
import Testing

extension GoogleTests {
    @MainActor
    struct PublicHolidayServiceTests {
        private let container: ModelContainer
        private let service: PublicHolidayService

        init() throws {
            container = try ModelContainer(
                for: PublicHoliday.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            service = PublicHolidayService(
                container: container, api: PublicHolidayAPI(session: CalendarEndpoint.session()))
        }

        /// A calendar with these holidays, by ID.
        private func calendar(_ titles: KeyValuePairs<String, String>, kind: String = "Public holiday")
            -> CalendarEndpoint.Reply
        {
            let events = titles.map { id, title in
                """
                BEGIN:VEVENT
                DTSTART;VALUE=DATE:20270101
                DTEND;VALUE=DATE:20270102
                UID:\(id)
                DESCRIPTION:\(kind)
                SUMMARY:\(title)
                END:VEVENT
                """
            }
            return .json(200, (["BEGIN:VCALENDAR"] + events + ["END:VCALENDAR"]).joined(separator: "\n"))
        }

        private func titles(_ regionCode: String) throws -> Set<String> {
            Set(try container.mainContext.holidays(in: regionCode).map(\.title))
        }

        @Test func updatingReplacesOnlyThatRegionsHolidays() async throws {
            CalendarEndpoint.install(
                calendar(["1": "New Year"]), calendar(["1": "New Year", "2": "Boxing Day"]),
                calendar(["1": "New Year’s Day", "3": "Coronation"]))
            try await service.updateHolidays(in: "SG")
            try await service.updateHolidays(in: "GB")
            try await service.updateHolidays(in: "GB")
            #expect(try titles("GB") == ["New Year’s Day", "Coronation"])
            #expect(try titles("SG") == ["New Year"])
        }

        @Test func aFailedUpdateKeepsTheSavedHolidays() async throws {
            CalendarEndpoint.install(
                calendar(["1": "New Year"]), .failure(.notConnectedToInternet), .json(500, "<html></html>"),
                .json(200, "BEGIN:VCALENDAR"), calendar(["1": "New Year"], kind: "Renamed by Google"))
            try await service.updateHolidays(in: "GB")
            for _ in 1...4 {
                await #expect(throws: (any Error).self) { try await service.updateHolidays(in: "GB") }
            }
            #expect(CalendarEndpoint.requests.count == 5)
            #expect(try titles("GB") == ["New Year"])
        }

        @Test func aCalendarWithAnIncompleteEventKeepsTheSavedHolidays() async throws {
            let partial = """
                BEGIN:VCALENDAR
                BEGIN:VEVENT
                DTSTART;VALUE=DATE:20270101
                DTEND;VALUE=DATE:20270102
                UID:1
                DESCRIPTION:Public holiday
                SUMMARY:New Year
                END:VEVENT
                BEGIN:VEVENT
                UID:2
                END:VCALENDAR
                """
            CalendarEndpoint.install(calendar(["1": "New Year", "2": "Boxing Day"]), .json(200, partial))
            try await service.updateHolidays(in: "GB")
            await #expect(throws: URLError.self) { try await service.updateHolidays(in: "GB") }
            #expect(try titles("GB") == ["New Year", "Boxing Day"])
        }

        @Test func eachRegionHasItsOwnCalendar() {
            func name(_ regionCode: String) -> String? {
                PublicHolidayAPI.calendarURL(for: regionCode)?.pathComponents.first { $0.hasPrefix("en.") }
            }
            #expect(name("TH") == "en.th#holiday@group.v.calendar.google.com")
            #expect(name("GB") == "en.uk#holiday@group.v.calendar.google.com")
            // Google uses Saudi Arabia's code for South Africa.
            #expect(name("ZA") == "en.sa#holiday@group.v.calendar.google.com")
            #expect(name("SA") == "en.saudiarabian#holiday@group.v.calendar.google.com")
            #expect(name("AQ") == nil)
        }
    }
}
