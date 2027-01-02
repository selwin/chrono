import Foundation

/// The public holidays that aren't over yet, by month.
struct HolidayList {
    /// One holiday as Google lists it, which can be in several countries.
    struct Row: Identifiable {
        let title: String
        /// The days, as in `PlainDay`.
        let firstDay: String
        let lastDay: String
        /// From A to Z.
        let countries: [Country]

        var id: [String] { [firstDay, lastDay, title] + countries.map(\.code) }

        fileprivate static func comesBefore(_ a: Row, _ b: Row) -> Bool {
            if a.firstDay != b.firstDay { return a.firstDay < b.firstDay }
            if a.title != b.title { return a.title < b.title }
            return a.countries.map(\.name).lexicographicallyPrecedes(b.countries.map(\.name))
        }
    }

    struct Month: Identifiable {
        /// Such as "2027-01".
        let id: String
        let rows: [Row]
    }

    /// What to show in place of the list, or that there is one.
    enum Status: Equatable {
        case holidays
        case noCountries
        /// The first download only just started, so showing its progress could flicker.
        case starting
        case downloading
        case failed(isRetrying: Bool)
        /// Every saved holiday is over.
        case noneLeft
    }

    let months: [Month]
    let upNext: Row?
    let status: Status

    /// `today` is as in `PlainDay`.
    init(
        _ holidays: [PublicHoliday], in countries: [Country], today: String,
        downloadStates: [String: PublicHolidayService.DownloadState] = [:], isDownloading: Bool = false
    ) {
        let rows = Self.rows(for: holidays.filter { $0.lastDay >= today }, in: countries)
        months = Dictionary(grouping: rows) { String($0.firstDay.prefix(7)) }
            .map { Month(id: $0.key, rows: $0.value) }
            .sorted { $0.id < $1.id }
        upNext = rows.first
        status =
            if !rows.isEmpty {
                .holidays
            } else if countries.isEmpty {
                .noCountries
            } else if downloadStates.values.contains(where: { $0 != .downloading }) {
                .failed(isRetrying: downloadStates.values.contains(where: \.showsProgress))
            } else if !downloadStates.isEmpty {
                .downloading
            } else {
                isDownloading ? .starting : .noneLeft
            }
    }

    /// Puts holidays with the same name and days in one row, whatever their countries.
    private static func rows(for holidays: [PublicHoliday], in countries: [Country]) -> [Row] {
        let holidays = holidays.compactMap { holiday in
            countries.first { $0.code == holiday.regionCode }.map { (holiday: holiday, country: $0) }
        }
        return Dictionary(grouping: holidays) {
            [normalizedTitle($0.holiday.title), $0.holiday.firstDay, $0.holiday.lastDay]
        }
        .values.map { copies in
            let copies = copies.sorted { $0.country.name < $1.country.name }
            return Row(
                title: copies[0].holiday.title, firstDay: copies[0].holiday.firstDay,
                lastDay: copies[0].holiday.lastDay,
                countries: copies.map(\.country).reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
        }
        .sorted(by: Row.comesBefore)
    }

    /// For grouping, which ignores case and the style of apostrophes, as in "New Year's Day" and "New Year’s Day".
    private static func normalizedTitle(_ title: String) -> String { title.lowercased().replacing("’", with: "'") }
}
