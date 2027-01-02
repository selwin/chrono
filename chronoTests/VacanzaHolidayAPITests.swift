import Foundation
import Testing

extension GoogleTests {
    struct VacanzaHolidayAPITests {
        private let api = VacanzaHolidayAPI(session: CalendarEndpoint.session())
        private let indonesia = Country.withCode("ID")!
        private let newYear = CalendarEndpoint.Reply.json(200, #"[{"date": "2027-01-01", "name": "New Year's Day"}]"#)

        private func holiday(_ day: String, _ title: String) -> ProviderHoliday {
            ProviderHoliday(id: "\(day) \(title)", title: title, date: day, notes: "")
        }

        @Test func holidaysOnTheSameDayAreSeparate() async throws {
            CalendarEndpoint.install(
                .json(
                    200,
                    """
                    [{"date": "2028-01-26", "name": "Chinese New Year (estimated); Hari Raya Puasa (estimated)"},
                     {"date": "2028-04-14", "name": "Good Friday"}]
                    """))
            #expect(
                try await api.listHolidays(in: Country.withCode("SG")!) == [
                    holiday("2028-01-26", "Chinese New Year (estimated)"),
                    holiday("2028-01-26", "Hari Raya Puasa (estimated)"),
                    holiday("2028-04-14", "Good Friday"),
                ])
            #expect(
                CalendarEndpoint.requests.map(\.url.absoluteString)
                    == ["https://vacanza.github.io/holidays/downloads/ics/countries/SG/ALL_en_US_public.json"])
        }

        @Test func indonesiaIncludesJointHolidays() async throws {
            CalendarEndpoint.install(
                newYear, .json(200, #"[{"date": "2027-12-24", "name": "Christmas Joint Holiday"}]"#))
            #expect(
                try await api.listHolidays(in: indonesia)
                    == [holiday("2027-01-01", "New Year's Day"), holiday("2027-12-24", "Christmas Joint Holiday")])
            #expect(
                CalendarEndpoint.requests.map(\.url.lastPathComponent)
                    == ["ALL_en_US_public.json", "ALL_en_US_government.json"])
        }

        /// Saving only some of them would remove the others.
        @Test(arguments: [
            CalendarEndpoint.Reply.json(404, "<html></html>"), .json(200, "[]"), .json(200, #"[{"date": "2027-12-24""#),
            .json(200, #"[{"date": "2027-02-30", "name": "Impossible"}]"#),
        ])
        func aFileThatCantBeReadFailsTheWholeDownload(reply: CalendarEndpoint.Reply) async {
            CalendarEndpoint.install(newYear, reply)
            await #expect(throws: (any Error).self) { try await api.listHolidays(in: indonesia) }
            #expect(CalendarEndpoint.requests.count == 2)
        }
    }
}
