import Foundation
import SwiftData

/// A public holiday in one country or region. Separate from `CalendarEvent`, which always belongs to an account.
@Model
final class PublicHoliday {
    #Index<PublicHoliday>([\.regionCode])

    /// The region plus Google's ID, so downloading a holiday again updates it.
    @Attribute(.unique) private(set) var key: String
    /// The ISO code of the country or region, such as "GB" or "HK". Part of `key`, so it can't change either.
    private(set) var regionCode: String
    var title: String
    /// The days, as in `PlainDay`.
    var firstDay: String
    /// The same as `firstDay` if it lasts one day.
    var lastDay: String
    /// What Google calls the description. Names the places if only part of the country has the holiday.
    var notes: String
    /// When the last successful download started. The same for every holiday in a region, because each download replaces
    /// all of them.
    var downloadedAt: Date

    init(
        regionCode: String, externalID: String, title: String, firstDay: String, lastDay: String, notes: String,
        downloadedAt: Date
    ) {
        key = Self.key(regionCode, externalID)
        self.regionCode = regionCode
        self.title = title
        self.firstDay = firstDay
        self.lastDay = lastDay
        self.notes = notes
        self.downloadedAt = downloadedAt
    }
}

extension PublicHoliday {
    static func key(_ regionCode: String, _ externalID: String) -> String {
        "\(regionCode):\(externalID)"
    }
}
