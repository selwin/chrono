import Foundation
import SwiftData

/// Saves the public holidays that Google lists for a country or region.
@MainActor
final class PublicHolidayService {
    private let container: ModelContainer
    private let api: PublicHolidayAPI

    init(container: ModelContainer, api: PublicHolidayAPI = PublicHolidayAPI()) {
        self.container = container
        self.api = api
    }

    /// Replaces the region's saved holidays. They stay as they are if the download fails or can't be read.
    func updateHolidays(in regionCode: String) async throws {
        let holidays = try await api.listHolidays(in: regionCode)
        let context = container.mainContext
        let keys = Set(holidays.map { PublicHoliday.key(regionCode, $0.id) })
        for saved in try context.holidays(in: regionCode) where !keys.contains(saved.key) { context.delete(saved) }
        for holiday in holidays {
            // Updates the saved holiday with the same key, if there is one.
            context.insert(
                PublicHoliday(
                    regionCode: regionCode, externalID: holiday.id, title: holiday.title, firstDay: holiday.firstDay,
                    lastDay: holiday.lastDay, notes: holiday.notes))
        }
        try context.saveOrRollBack()
    }
}
