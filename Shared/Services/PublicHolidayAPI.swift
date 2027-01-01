import Foundation

/// Google's public holiday calendars, which need no sign-in.
struct PublicHolidayAPI: Sendable {
    var session = URLSession.shared

    /// The public holidays of a country or region, from about five years ago to five years ahead.
    func listHolidays(in country: Country) async throws -> [ProviderHoliday] {
        guard let url = Self.calendarURL(for: country) else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        guard status == 200 else { throw CalendarAPI.ErrorResponse(status: status, body: data) }
        let holidays = try ProviderHoliday.parse(data)
        // Keep saved holidays if the feed contains no recognized public holidays.
        guard !holidays.isEmpty else { throw URLError(.cannotParseResponse) }
        return holidays
    }

    /// Always in English, because `ProviderHoliday` reads the description. Calendars with ".official" leave out
    /// observances, which makes them smaller.
    static func calendarURL(for country: Country) -> URL? {
        URL(
            string: "https://calendar.google.com/calendar/ical/en.\(country.googleCalendarName).official"
                + "%23holiday%40group.v.calendar.google.com/public/basic.ics")
    }
}
