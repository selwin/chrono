#if DEBUG
    import SwiftUI

    /// Holidays on Monday, 28 December 2026 at 08:20, in each of its states.
    struct HolidaysPreview: View {
        var codes = ["ID", "SG"]
        /// Indonesia's.
        var downloadState: PublicHolidayService.DownloadState?
        var hasHolidays = true
        private static let timeZone = TimeZone(identifier: "Asia/Jakarta")!
        private static let now = PlainDay.startOfDay("2026-12-28", in: timeZone)!.addingTimeInterval(500 * 60)

        var body: some View {
            MeetingsScreen(
                events: [], accounts: [], now: Self.now,
                holidays: { takesFocus in
                    AnyView(
                        HolidaysScreen(
                            holidays: hasHolidays ? Self.holidays : [], countries: codes.compactMap(Country.withCode),
                            now: Self.now, downloadStates: downloadState.map { ["ID": $0] } ?? [:],
                            takesFocus: takesFocus))
                },
                section: .holidays
            )
            .environment(\.timeZone, Self.timeZone)
            .preferredColorScheme(.light)
            .frame(idealWidth: 1046, idealHeight: 800)
        }

        private static let holidays: [PublicHoliday] = [
            holiday("New Year’s Day", in: ["ID", "SG"], "2027-01-01"), holiday("Isra Mikraj", in: ["ID"], "2027-01-05"),
            holiday("Chinese New Year", in: ["ID", "SG"], "2027-02-06"),
            holiday("Chinese New Year", in: ["SG"], "2027-02-07"),
            holiday("Chinese New Year", in: ["SG"], "2027-02-08"),
            holiday("Nyepi", in: ["ID"], "2027-03-08"), holiday("Eid al-Fitr", in: ["ID", "SG"], "2027-03-10"),
            holiday("Eid al-Fitr", in: ["ID"], "2027-03-11"), holiday("Good Friday", in: ["ID", "SG"], "2027-03-26"),
            holiday("Easter", in: ["ID"], "2027-03-28"), holiday("Labor Day", in: ["ID", "SG"], "2027-05-01"),
            holiday("Ascension Day", in: ["ID"], "2027-05-06"), holiday("Eid al-Adha", in: ["ID", "SG"], "2027-05-17"),
            holiday("Vesak", in: ["ID", "SG"], "2027-05-20"), holiday("Pancasila Day", in: ["ID"], "2027-06-01"),
            holiday("Islamic New Year", in: ["ID"], "2027-06-06"), holiday("National Day", in: ["SG"], "2027-08-09"),
            holiday("Prophet’s Birthday", in: ["ID"], "2027-08-15"),
            holiday("Independence Day", in: ["ID"], "2027-08-17"),
            holiday("Deepavali", in: ["SG"], "2027-10-28"), holiday("Christmas", in: ["ID", "SG"], "2027-12-25"),
            holiday("Isra Mikraj", in: ["ID"], "2027-12-26"),
        ]
        .flatMap(\.self)

        private static func holiday(_ title: String, in codes: [String], _ day: String) -> [PublicHoliday] {
            codes.map { code in
                PublicHoliday(
                    regionCode: code, externalID: title + day, title: title, firstDay: day, lastDay: day,
                    notes: "Public holiday", downloadedAt: now)
            }
        }
    }

    #Preview("Two countries") { HolidaysPreview() }
    #Preview("One country") { HolidaysPreview(codes: ["ID"]) }
    #Preview("No countries") { HolidaysPreview(codes: []) }
    #Preview("Couldn't load") { HolidaysPreview(downloadState: .failed, hasHolidays: false) }
    #Preview("Trying again") { HolidaysPreview(downloadState: .retryingSlowly, hasHolidays: false) }
    #Preview("First download") { HolidaysPreview(downloadState: .downloading, hasHolidays: false) }
    #Preview("None left") { HolidaysPreview(hasHolidays: false) }
#endif
