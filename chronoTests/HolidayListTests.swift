import Foundation
import Testing

@MainActor
struct HolidayListTests {
    private static let locale = Locale(identifier: "en_ID")
    private let indonesia = Country.withCode("ID")!
    private let singapore = Country.withCode("SG")!

    private func holiday(_ title: String, in code: String = "ID", _ firstDay: String, to lastDay: String? = nil)
        -> PublicHoliday
    {
        PublicHoliday(
            regionCode: code, externalID: title + firstDay, title: title, firstDay: firstDay,
            lastDay: lastDay ?? firstDay, notes: "Public holiday", downloadedAt: .now)
    }

    private func list(_ holidays: [PublicHoliday], today: String = "2026-12-28") -> HolidayList {
        HolidayList(holidays, in: [singapore, indonesia], today: today)
    }

    /// Each month's heading, then its rows, such as "Fri 1 New Year's Day, Indonesia".
    private func lines(_ list: HolidayList) -> [String] {
        list.months.flatMap { month in
            [month.heading(locale: Self.locale)]
                + month.rows.map {
                    "\($0.dayText(locale: Self.locale)) \($0.title), \($0.countryText(chosenCount: 2) ?? "")"
                }
        }
    }

    @Test func listsHolidaysUntilTheirLastDayHasPassed() {
        let holidays = [
            holiday("Ended yesterday", "2027-02-04", to: "2027-02-05"), holiday("Today", "2027-02-06"),
            holiday("Still running", "2027-02-05", to: "2027-02-06"),
        ]
        #expect(
            lines(list(holidays, today: "2027-02-06"))
                == ["Feb 2027", "5 - 6 Still running, Indonesia", "Sat 6 Today, Indonesia"])
        // Not chosen, so not listed even if it is still saved.
        #expect(list([holiday("New Year", in: "JP", "2027-01-01")]).months.isEmpty)
    }

    @Test(arguments: ["Pacific/Kiritimati", "Pacific/Pago_Pago"])
    func holidaysEndAtMidnightWhereYouAre(_ identifier: String) throws {
        let timeZone = try #require(TimeZone(identifier: identifier))
        let midnight = try #require(PlainDay.startOfDay("2027-01-02", in: timeZone))
        let holidays = [holiday("New Year", "2027-01-01")]
        func rowCount(at date: Date) -> Int {
            list(holidays, today: PlainDay.text(for: date, in: timeZone)).months.flatMap(\.rows).count
        }
        #expect(rowCount(at: midnight.addingTimeInterval(-1)) == 1)
        #expect(rowCount(at: midnight) == 0)
    }

    @Test func theSameHolidayInTwoCountriesIsOneRow() {
        let list = list([
            holiday("New Year’s Day", in: "SG", "2027-01-01"), holiday("New Year's Day", "2027-01-01"),
            holiday("Nyepi", "2027-03-08"), holiday("Hari Raya Puasa", in: "SG", "2027-03-10"),
            holiday("Eid al-Fitr", "2027-03-10"),
        ])
        #expect(
            lines(list) == [
                "Jan 2027", "Fri 1 New Year's Day, 2 countries", "Mar 2027", "Mon 8 Nyepi, Indonesia",
                "Wed 10 Eid al-Fitr, Indonesia", "Wed 10 Hari Raya Puasa, Singapore",
            ])
        let row = list.months[0].rows[0]
        #expect(row.countryNames == "Indonesia and Singapore")
        #expect(
            row.spokenText(chosenCount: 2, locale: Self.locale)
                == "Friday, 1 January, New Year's Day, Indonesia and Singapore")
        // With one chosen country, no row names it.
        #expect(row.countryText(chosenCount: 1) == nil)
        #expect(row.spokenText(chosenCount: 1, locale: Self.locale) == "Friday, 1 January, New Year's Day")
    }

    @Test func eachDayThatGoogleListsHasItsOwnRow() {
        let newYear = ["2027-02-06", "2027-02-07"].map { holiday("Chinese New Year", in: "SG", $0) }
        #expect(
            lines(list(newYear))
                == ["Feb 2027", "Sat 6 Chinese New Year, Singapore", "Sun 7 Chinese New Year, Singapore"])
    }

    @Test func upNextSaysWhen() throws {
        let holidays = [holiday("New Year’s Day", "2027-01-01"), holiday("Long", "2027-02-06", to: "2027-02-08")]
        func upNext(_ today: String) -> [String]? {
            list(holidays, today: today).upNext.map {
                [$0.upNextText(today: today), $0.title, $0.dateText(locale: Self.locale)]
            }
        }
        #expect(upNext("2026-12-28") == ["Up next, in 4 days", "New Year’s Day", "Friday, 1 Jan"])
        #expect(upNext("2026-12-31")?.first == "Up next, tomorrow")
        #expect(upNext("2027-01-01")?.first == "Up next, today")
        #expect(upNext("2027-02-07") == ["Up next, today", "Long", "Sat 6 - Mon 8 Feb"])
        #expect(upNext("2027-02-09") == nil)
    }

    @Test func statusSaysWhyThereIsNothingToShow() {
        func status(
            _ holidays: [PublicHoliday] = [], in countries: [Country],
            _ states: [PublicHolidayService.DownloadState] = [],
            isDownloading: Bool = false
        ) -> HolidayList.Status {
            HolidayList(
                holidays, in: countries, today: "2027-01-02",
                downloadStates: Dictionary(uniqueKeysWithValues: zip(["ID", "SG"], states)),
                isDownloading: isDownloading
            ).status
        }
        let both = [indonesia, singapore]
        let over = holiday("New Year", in: "SG", "2027-01-01")
        #expect(status(in: []) == .noCountries)
        #expect(status(in: both, isDownloading: true) == .starting)
        #expect(status(in: both, [.downloading], isDownloading: true) == .downloading)
        #expect(status(in: both, [.failed]) == .failed(isRetrying: false))
        #expect(status(in: both, [.retrying, .failed], isDownloading: true) == .failed(isRetrying: false))
        #expect(status(in: both, [.retryingSlowly], isDownloading: true) == .failed(isRetrying: true))
        #expect(status([over], in: both) == .noneLeft)
        // One country failed, and the other has nothing left.
        #expect(status([over], in: both, [.failed]) == .failed(isRetrying: false))
        #expect(status([holiday("Nyepi", in: "SG", "2027-03-08")], in: both, [.failed]) == .holidays)
    }
}
