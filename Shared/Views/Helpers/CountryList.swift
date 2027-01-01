import Foundation

/// The countries to choose from, for one search text.
struct CountryList {
    struct Section: Equatable {
        /// Nil if there is only one section.
        let heading: String?
        let countries: [Country]
    }

    let sections: [Section]
    /// False if the text has nothing to search for, such as only spaces.
    let isSearching: Bool

    /// In the order they are shown.
    var countries: [Country] { sections.flatMap(\.countries) }

    init(chosen: [Country], searchText: String = "") {
        let query = Self.searchable(searchText)
        isSearching = !query.isEmpty
        if isSearching {
            sections = [Section(heading: nil, countries: Self.matches(for: query))]
        } else if chosen.isEmpty {
            sections = [Section(heading: nil, countries: Country.all)]
        } else {
            sections = [
                Section(heading: "Chosen", countries: chosen),
                Section(heading: "All countries", countries: Country.all.filter { !chosen.contains($0) }),
            ]
        }
    }

    // MARK: Searching

    private struct Entry {
        let country: Country
        let name: String
        let aliases: [String]

        /// Lower is better. Nil if no word starts with the query.
        func rank(for query: String) -> Int? {
            if aliases.contains(query) { return 0 }
            if name.hasPrefix(query) { return 1 }
            // A single letter would find too many.
            let aliases = query.count > 1 ? aliases : []
            if aliases.contains(where: { $0.hasPrefix(query) }) { return 2 }
            if name.contains(" \(query)") { return 3 }
            return aliases.contains { $0.contains(" \(query)") } ? 4 : nil
        }
    }

    /// Kept, because preparing every name again for each typed letter is wasteful.
    private static let entries = Country.all.map { country in
        Entry(
            country: country, name: searchable(country.name), aliases: country.searchAliases.map(searchable))
    }

    private static func matches(for query: String) -> [Country] {
        entries.enumerated().compactMap { place, entry in
            entry.rank(for: query).map { (rank: $0, place: place, country: entry.country) }
        }
        .sorted { ($0.rank, $0.place) < ($1.rank, $1.place) }
        .map(\.country)
    }

    /// Makes "Côte d’Ivoire" and "cote divoire" the same, with one space between words.
    private static func searchable(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing("&", with: " and ")
            .replacing("-", with: " ")
            .filter { !"'’‘.()[]".contains($0) }
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    // MARK: Texts

    /// What the button can say, from longest to shortest. It shows the first that fits.
    static func buttonTexts(for chosen: [Country]) -> [String] {
        guard let first = chosen.first?.name else { return ["None"] }
        switch chosen.count {
        case 1: return [first]
        case 2: return ["\(first), \(chosen[1].name)", "\(first) and 1 more"]
        default: return ["\(first) and \(chosen.count - 1) more"]
        }
    }

    /// Nil if none failed.
    static func failureText(for failed: [Country]) -> String? {
        switch failed.count {
        case 0: nil
        case 1: "Couldn’t download holidays in \(failed[0].name)"
        default: "Couldn’t download holidays in \(failed.count) countries"
        }
    }
}
