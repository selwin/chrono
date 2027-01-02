import Foundation

/// The holiday files of the open source project at https://github.com/vacanza/holidays, which need no sign-in.
struct VacanzaHolidayAPI: PublicHolidayAPI {
    var session = URLSession.shared

    /// Some countries keep days off for everyone in a file besides "public". Listed by country, because the same name
    /// can mean something else in another one, such as a day off only for state workers.
    private static let extraCategories = [
        // The joint holidays (cuti bersama).
        "ID": ["government"]
    ]

    /// From 2015 to 2035. Leaves out holidays in only part of a country, which have files of their own.
    func listHolidays(in country: Country) async throws -> [ProviderHoliday] {
        var holidays: [ProviderHoliday] = []
        for category in ["public"] + Self.extraCategories[country.code, default: []] {
            guard let url = Self.fileURL(for: country, category: category) else { throw URLError(.badURL) }
            let found = try Self.parse(await session.file(at: url))
            // Keep saved holidays if a file is unexpectedly empty.
            guard !found.isEmpty else { throw URLError(.cannotParseResponse) }
            holidays += found
        }
        return holidays
    }

    /// In American English, the only kind of English that every country has.
    private static func fileURL(for country: Country, category: String) -> URL? {
        URL(
            string: "https://vacanza.github.io/holidays/downloads/ics/countries/\(country.code)/"
                + "ALL_en_US_\(category).json")
    }

    /// Each day has one entry, which joins the names of holidays that fall together.
    private struct Day: Decodable {
        let date: String
        let name: String
    }

    static func parse(_ file: Data) throws -> [ProviderHoliday] {
        try JSONDecoder().decode([Day].self, from: file).flatMap { day in
            // Reading is lenient, so an impossible day becomes another one.
            guard PlainDay.adding(0, to: day.date) == day.date else { throw URLError(.cannotParseResponse) }
            return day.name.split(separator: "; ").map { name in
                // The file has no IDs.
                ProviderHoliday(
                    id: "\(day.date) \(name)", title: String(name), date: day.date, notes: "")
            }
        }
    }
}
