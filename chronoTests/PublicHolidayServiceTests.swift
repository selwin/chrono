import Foundation
import SwiftData
import Testing

extension GoogleTests {
    @MainActor
    final class PublicHolidayServiceTests {
        private let container: ModelContainer
        private let defaultsName = "chronoTests.\(UUID())"
        private let japan = Country.withCode("JP")!
        private let singapore = Country.withCode("SG")!
        private let unitedKingdom = Country.withCode("GB")!

        init() throws {
            container = try ModelContainer(
                for: PublicHoliday.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }

        isolated deinit { UserDefaults().removePersistentDomain(forName: defaultsName) }

        /// Starts without a chosen country, unless one was saved before or `region` has holidays.
        private func makeService(region: String? = nil) -> PublicHolidayService {
            PublicHolidayService(
                container: container, api: PublicHolidayAPI(session: CalendarEndpoint.session()),
                defaults: UserDefaults(suiteName: defaultsName)!, regionCode: region, progressDelay: .zero)
        }

        /// A calendar with these holidays, by ID. They are a month away, so they are always saved.
        private func calendar(_ titles: KeyValuePairs<String, String>, kind: String = "Public holiday")
            -> CalendarEndpoint.Reply
        {
            let day = PlainDay.text(for: .now.addingTimeInterval(30 * 24 * 60 * 60), in: .current)
            return calendar(titles.map { event(id: $0, $1, kind: kind, from: day, to: day) })
        }

        private func calendar(_ events: [String]) -> CalendarEndpoint.Reply {
            .json(200, (["BEGIN:VCALENDAR"] + events + ["END:VCALENDAR"]).joined(separator: "\n"))
        }

        /// `lastDay` is included, unlike in Google's file.
        private func event(
            id: String, _ title: String, kind: String = "Public holiday", from firstDay: String, to lastDay: String
        ) -> String {
            """
            BEGIN:VEVENT
            DTSTART;VALUE=DATE:\(firstDay.replacing("-", with: ""))
            DTEND;VALUE=DATE:\(PlainDay.adding(1, to: lastDay)!.replacing("-", with: ""))
            UID:\(id)
            DESCRIPTION:\(kind)
            SUMMARY:\(title)
            END:VEVENT
            """
        }

        private func titles(_ regionCode: String) throws -> Set<String> {
            Set(try container.mainContext.holidays(in: regionCode).map(\.title))
        }

        /// Progress is shown by a task of its own, so this waits for it.
        private func waitForState(
            _ state: PublicHolidayService.DownloadState, of country: Country, in service: PublicHolidayService
        ) async throws {
            for _ in 1...200 where service.downloadStates[country.code] != state {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(service.downloadStates[country.code] == state)
        }

        private func refresh(_ service: PublicHolidayService, afterDays days: Double) async {
            await service.refreshHolidays(at: .now.addingTimeInterval(days * 24 * 60 * 60))
        }

        // MARK: Choosing

        @Test func theFirstTimeChoosesTheMacsRegion() {
            #expect(makeService(region: "ID").chosenCountries.map(\.code) == ["ID"])
            // After that, the Mac's region doesn't matter.
            #expect(makeService(region: "SG").chosenCountries.map(\.code) == ["ID"])
        }

        @Test func aRegionWithoutACalendarChoosesNothing() {
            #expect(makeService(region: "AQ").chosenCountries.isEmpty)
            #expect(makeService(region: "ID").chosenCountries.isEmpty)
        }

        @Test func removingEveryCountryIsRemembered() {
            makeService(region: "ID").toggle(Country.withCode("ID")!)
            #expect(makeService(region: "ID").chosenCountries.isEmpty)
        }

        @Test func countriesKeepTheirOrderAndUnknownOnesAreIgnored() {
            UserDefaults(suiteName: defaultsName)!
                .set(["SG", "XX", "GB"], forKey: PublicHolidayService.chosenCodesKey)
            #expect(makeService().chosenCountries == [singapore, unitedKingdom])
        }

        @Test func removingACountryKeepsTheHolidaysOfOthers() async throws {
            CalendarEndpoint.install(calendar(["1": "New Year"]), calendar(["1": "New Year’s Day"]))
            let service = makeService()
            await service.toggle(singapore)?.value
            await service.toggle(unitedKingdom)?.value
            #expect(try titles("SG") == ["New Year"])
            #expect(try titles("GB") == ["New Year’s Day"])

            service.toggle(singapore)
            #expect(service.chosenCountries == [unitedKingdom])
            #expect(try titles("SG").isEmpty)
            #expect(try titles("GB") == ["New Year’s Day"])
        }

        @Test func aLateDownloadOfARemovedCountrySavesNothing() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(.held(held, calendar(["1": "New Year"])))
            let service = makeService()
            let download = service.toggle(japan)
            try await held.waitForRequest()
            try await waitForState(.downloading, of: japan, in: service)
            service.toggle(japan)
            #expect(service.downloadStates.isEmpty)
            held.release()
            await download?.value
            #expect(try titles("JP").isEmpty)
            #expect(service.downloadStates.isEmpty)
        }

        @Test func holidaysOfCountriesThatArentChosenAreDeleted() async throws {
            CalendarEndpoint.install(calendar(["1": "New Year"]), calendar(["1": "New Year"]))
            let service = makeService()
            await service.toggle(singapore)?.value
            await service.toggle(japan)?.value
            UserDefaults(suiteName: defaultsName)!.set(["JP"], forKey: PublicHolidayService.chosenCodesKey)
            try makeService().deleteLeftovers()
            #expect(try titles("SG").isEmpty)
            #expect(try titles("JP") == ["New Year"])
        }

        // MARK: Downloading

        @Test func failedDownloadsCanBeTriedAgain() async throws {
            let held = HeldReply()
            CalendarEndpoint.install(
                calendar(["1": "New Year"]), .failure(.notConnectedToInternet), .failure(.notConnectedToInternet),
                .held(held, calendar(["1": "New Year"])), .failure(.notConnectedToInternet))
            let service = makeService()
            for country in [singapore, japan, unitedKingdom] { await service.toggle(country)?.value }
            #expect(service.downloadStates == ["JP": .failed, "GB": .failed])

            // Removing a country also removes its failure.
            service.toggle(unitedKingdom)
            #expect(service.downloadStates == ["JP": .failed])

            let retry = Task.immediate { await service.retryFailedDownloads() }
            // At once, so that Try again can't be clicked twice.
            #expect(service.downloadStates == ["JP": .retrying])
            try await held.waitForRequest()
            try await waitForState(.retryingSlowly, of: japan, in: service)
            held.release()
            await retry.value
            #expect(service.downloadStates.isEmpty)
            #expect(try titles("JP") == ["New Year"])
            // Three countries and one retry: Singapore wasn't downloaded again.
            #expect(CalendarEndpoint.requests.count == 4)
        }

        @Test func updatingReplacesTheSavedHolidays() async throws {
            CalendarEndpoint.install(
                calendar(["1": "New Year", "2": "Boxing Day"]), calendar(["1": "New Year’s Day", "3": "Coronation"]))
            let service = makeService()
            await service.toggle(unitedKingdom)?.value
            await refresh(service, afterDays: 2)
            #expect(try titles("GB") == ["New Year’s Day", "Coronation"])
        }

        @Test func savesUpcomingHolidaysForTwoYears() async throws {
            let days = [
                "over": ("2027-06-14", "2027-06-14"), "running": ("2027-06-14", "2027-06-15"),
                "last": ("2029-06-14", "2029-06-16"), "too far": ("2029-06-15", "2029-06-15"),
            ]
            CalendarEndpoint.install(calendar(days.map { event(id: $0, $0, from: $1.0, to: $1.1) }))
            let noon = try #require(PlainDay.startOfDay("2027-06-15", in: .current)).addingTimeInterval(12 * 60 * 60)
            await makeService(region: "GB").refreshHolidays(at: noon)
            #expect(try titles("GB") == ["running", "last"])
        }

        @Test func aFailedUpdateKeepsTheSavedHolidaysAndShowsNothing() async throws {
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
            CalendarEndpoint.install(
                calendar(["1": "New Year", "2": "Boxing Day"]), .failure(.notConnectedToInternet),
                .json(500, "<html></html>"), .json(200, "BEGIN:VCALENDAR"),
                calendar(["1": "New Year"], kind: "Renamed by Google"), .json(200, partial))
            let service = makeService()
            await service.toggle(unitedKingdom)?.value
            for _ in 1...5 {
                await refresh(service, afterDays: 2)
                #expect(service.downloadStates.isEmpty)
            }
            #expect(CalendarEndpoint.requests.count == 6)
            #expect(try titles("GB") == ["New Year", "Boxing Day"])
        }

        @Test func aFailureShowsOnceEverySavedHolidayIsOver() async throws {
            CalendarEndpoint.install(calendar(["1": "New Year"]), .failure(.notConnectedToInternet))
            let service = makeService()
            await service.toggle(unitedKingdom)?.value
            // The only holiday was a month after the first download.
            await refresh(service, afterDays: 40)
            #expect(service.downloadStates == ["GB": .failed])
        }

        @Test func refreshesOnceADayAndTriesAgainAfterAFailure() async throws {
            CalendarEndpoint.install(
                calendar(["1": "New Year"]), .failure(.notConnectedToInternet), calendar(["1": "New Year’s Day"]))
            let service = makeService(region: "GB")
            let start = Date.now
            func refresh(afterHours hours: Double) async {
                await service.refreshHolidays(at: start.addingTimeInterval(hours * 60 * 60))
            }
            await refresh(afterHours: 0)
            await refresh(afterHours: 23)
            #expect(CalendarEndpoint.requests.count == 1)

            await refresh(afterHours: 24)
            #expect(try titles("GB") == ["New Year"])
            await refresh(afterHours: 24.25)
            #expect(try titles("GB") == ["New Year’s Day"])
            // A day after the second download, not the first.
            await refresh(afterHours: 47)
            #expect(CalendarEndpoint.requests.count == 3)
        }

        @Test func downloadsTheCountrysOfficialCalendar() async {
            CalendarEndpoint.install(calendar(["1": "New Year"]))
            await makeService().toggle(unitedKingdom)?.value
            #expect(
                CalendarEndpoint.requests.map { $0.url.pathComponents.first { $0.hasPrefix("en.") } }
                    == ["en.uk.official#holiday@group.v.calendar.google.com"])
        }
    }
}
