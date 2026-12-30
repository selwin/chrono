import Foundation

/// The time zones to choose from: a short list at first, and every other one by searching.
struct TimeZoneList {
    /// Cities that share an offset, such as Berlin and Paris. Picking the row picks the first.
    struct Row: Hashable {
        let cities: [TimeZone]

        var timeZone: TimeZone { cities[0] }
    }

    /// The Mac's own offset first, then the selected and recent ones.
    let own: [Row]
    /// The other common offsets, from west to east.
    let others: [Row]

    /// The best known come first, because only two are listed at an offset. Clock changes move some to another offset
    /// for part of the year, and the ones further down then take their place.
    private static let wellKnown = [
        "America/Los_Angeles", "America/New_York", "America/Chicago", "America/Toronto", "America/Denver",
        "America/Vancouver", "America/Mexico_City", "America/Bogota", "America/Tijuana", "America/Anchorage",
        "America/Juneau", "Pacific/Honolulu", "Pacific/Tahiti", "America/Caracas", "America/St_Johns",
        "America/Sao_Paulo", "America/Argentina/Buenos_Aires", "America/Halifax", "America/Nuuk", "America/Noronha",
        "Europe/London", "Europe/Lisbon", "Atlantic/Reykjavik", "Africa/Accra", "Atlantic/Azores",
        "Atlantic/Cape_Verde", "Europe/Berlin", "Europe/Paris", "Europe/Istanbul", "Europe/Moscow", "Africa/Cairo",
        "Europe/Athens", "Asia/Tehran", "Asia/Dubai", "Asia/Baku", "Asia/Kabul", "Asia/Karachi", "Asia/Tashkent",
        "Asia/Kolkata", "Asia/Colombo", "Asia/Kathmandu", "Asia/Dhaka", "Asia/Bishkek", "Asia/Yangon", "Asia/Bangkok",
        "Asia/Jakarta", "Asia/Singapore", "Asia/Hong_Kong", "Asia/Tokyo", "Asia/Seoul", "Australia/Sydney",
        "Australia/Melbourne", "Australia/Brisbane", "Pacific/Guam", "Australia/Adelaide", "Australia/Darwin",
        "Pacific/Noumea", "Asia/Magadan", "Pacific/Auckland", "Pacific/Fiji", "Asia/Kamchatka", "Pacific/Apia",
        "Pacific/Tongatapu",
    ].compactMap(TimeZone.init(identifier:))

    /// `date` is the meeting's, because clock changes move the offsets.
    init(local: TimeZone = .current, selected: TimeZone, recent: [TimeZone], date: Date) {
        func offset(_ timeZone: TimeZone) -> Int { timeZone.secondsFromGMT(for: date) }
        // The selected one leads its row, so picking that row again changes nothing.
        let cities = Self.unique([selected, local] + recent + Self.wellKnown)
        let rows = Dictionary(grouping: cities, by: offset).mapValues { Row(cities: Array($0.prefix(2))) }
        let ownOffsets = Self.unique(([local, selected] + recent).map(offset))
        own = ownOffsets.compactMap { rows[$0] }
        others = rows.filter { !ownOffsets.contains($0.key) }.sorted { $0.key < $1.key }.map(\.value)
    }

    private static func unique<Element: Hashable>(_ elements: [Element]) -> [Element] {
        var seen: Set<Element> = []
        return elements.filter { seen.insert($0).inserted }
    }

    /// Finds a city, a country or region with its own time, such as "Germany" or "Pacific", or an abbreviation, such
    /// as "PST". Each gets a row of its own. Exact names come first, then cities that start with the text. Among equals, the listed
    /// ones come first.
    func matches(for text: String) -> [Row] {
        let query = Self.searchable(text.trimmingCharacters(in: .whitespaces))
        let rows = own + others
        guard !query.isEmpty else { return rows }
        let abbreviated = DateResolver.abbreviations[query]
        let places = Dictionary(
            uniqueKeysWithValues: rows.flatMap(\.cities).enumerated().map { ($0.element.identifier, $0.offset) })
        return Self.all.compactMap { entry -> (rank: Int, place: Int, entry: Entry)? in
            let identifier = entry.timeZone.identifier
            guard let rank = identifier == abbreviated ? 0 : entry.rank(for: query) else { return nil }
            return (rank, places[identifier] ?? .max, entry)
        }
        .sorted { ($0.rank, $0.place, $0.entry.city) < ($1.rank, $1.place, $1.entry.city) }
        .map { Row(cities: [$0.entry.timeZone]) }
    }

    private struct Entry {
        let timeZone: TimeZone
        let city: String
        /// Such as "pacific" or "germany".
        let regions: [String]

        /// Lower is better. Nil if no word starts with the query.
        func rank(for query: String) -> Int? {
            let names = [city] + regions
            if names.contains(query) { return 0 }
            if city.hasPrefix(query) { return 1 }
            return names.contains { " \($0)".contains(" \(query)") } ? 2 : nil
        }
    }

    /// Kept, because naming every time zone again for each typed letter is wasteful.
    private static let all = everyTimeZone.map { timeZone in
        let regions = [NSTimeZone.NameStyle.generic, .shortGeneric].compactMap { style in
            timeZone.localizedName(for: style, locale: Locale(identifier: "en_US")).map {
                // Otherwise "t" would match nearly all of them.
                searchable($0.replacing(/( Standard)? Time$/, with: ""))
            }
        }
        return Entry(timeZone: timeZone, city: searchable(timeZone.cityName), regions: regions)
    }

    /// macOS lists Kolkata only by its old name, Calcutta.
    private static var everyTimeZone: [TimeZone] {
        let known = Set(TimeZone.knownTimeZoneIdentifiers)
        return known.compactMap(TimeZone.init(identifier:)) + wellKnown.filter { !known.contains($0.identifier) }
    }

    private static func searchable(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
