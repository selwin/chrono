import Foundation

/// Google's public holiday calendars, which need no sign-in.
struct PublicHolidayAPI: Sendable {
    var session = URLSession.shared

    /// The public holidays of a country or region, from about five years ago to five years ahead.
    func listHolidays(in regionCode: String) async throws -> [ProviderHoliday] {
        guard let url = Self.calendarURL(for: regionCode) else { throw UnsupportedRegion() }
        let (data, response) = try await session.data(from: url)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        guard status == 200 else { throw CalendarAPI.ErrorResponse(status: status, body: data) }
        let holidays = try ProviderHoliday.parse(data)
        // Every calendar listed below has some, so Google must have changed how it marks them.
        guard !holidays.isEmpty else { throw URLError(.cannotParseResponse) }
        return holidays
    }

    /// Google has no holidays for this region.
    struct UnsupportedRegion: Error {}

    /// Nil if Google has no holidays for the region. Always in English, because `ProviderHoliday` reads the description.
    static func calendarURL(for regionCode: String) -> URL? {
        guard
            let name = calendarNames[regionCode]
                ?? (regionsNamedByCode.contains(regionCode) ? regionCode.lowercased() : nil)
        else { return nil }
        return URL(
            string: "https://calendar.google.com/calendar/ical/en.\(name)%23holiday%40group.v.calendar.google.com"
                + "/public/basic.ics")
    }

    // Google doesn't document these names. Both lists were checked against its calendars on 1 January 2027.

    /// Calendars that aren't named by their region's code.
    private static let calendarNames = [
        "AT": "austrian", "AU": "australian", "BG": "bulgarian", "BR": "brazilian", "CA": "canadian", "CN": "china",
        "CZ": "czech", "DE": "german", "DK": "danish", "ES": "spain", "FI": "finnish", "FR": "french", "GB": "uk",
        "GR": "greek", "HK": "hong_kong", "HR": "croatian", "HU": "hungarian", "ID": "indonesian", "IE": "irish",
        "IL": "jewish", "IN": "indian", "IT": "italian", "JP": "japanese", "KR": "south_korea", "LT": "lithuanian",
        "LV": "latvian", "MX": "mexican", "MY": "malaysia", "NL": "dutch", "NO": "norwegian", "NZ": "new_zealand",
        "PH": "philippines", "PL": "polish", "PT": "portuguese", "RO": "romanian", "RU": "russian",
        "SA": "saudiarabian", "SE": "swedish", "SG": "singapore", "SI": "slovenian", "SK": "slovak", "TR": "turkish",
        "TW": "taiwan", "UA": "ukrainian", "US": "usa", "VN": "vietnamese",
        // Not Saudi Arabia, whose code this is.
        "ZA": "sa",
    ]

    private static let regionsNamedByCode = Set(
        """
        AD AE AF AG AI AL AM AO AR AS AW AZ BA BB BD BE BF BH BI BJ BL BM BN BO BS BT BW BY BZ CD CF CG CH
        CI CK CL CM CO CR CU CV CW CY DJ DM DO DZ EC EE EG ER ET FJ FK FM FO GA GD GE GF GG GH GI GL GM GN
        GP GQ GT GU GW GY HN HT IM IQ IR IS JE JM JO KE KG KH KI KM KN KP KW KY KZ LA LB LC LI LK LR LS LU
        LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MZ NA NC NE NG NI NP NR OM PA PE PF
        PG PK PM PR PW PY QA RE RS RW SB SC SD SH SL SM SN SO SR SS ST SV SX SY SZ TC TD TG TH TJ TL TM TN
        TO TT TV TZ UG UY UZ VA VC VE VG VI VU WF WS XK YE YT ZM ZW
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}
