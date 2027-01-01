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

    /// Keeps the holidays of the Mac's region up to date, until its task is cancelled. Checks more than once a day, so a
    /// failed download is tried again soon.
    func refreshPeriodically(every interval: Duration = .seconds(15 * 60)) async {
        while !Task.isCancelled {
            if let regionCode = Locale.current.region?.identifier {
                try? await refreshHolidaysIfNeeded(in: regionCode)
            }
            try? await Task.sleep(for: interval)
        }
    }

    /// Does nothing if the region's holidays were downloaded less than a day ago.
    func refreshHolidaysIfNeeded(in regionCode: String, at now: Date = .now) async throws {
        var anyHoliday = FetchDescriptor<PublicHoliday>(predicate: #Predicate { $0.regionCode == regionCode })
        anyHoliday.fetchLimit = 1
        if let downloadedAt = try container.mainContext.fetch(anyHoliday).first?.downloadedAt,
            now < downloadedAt.addingTimeInterval(24 * 60 * 60)
        {
            return
        }
        try await updateHolidays(in: regionCode, at: now)
    }

    /// Replaces the region's saved holidays. They stay as they are if the download fails or can't be read.
    func updateHolidays(in regionCode: String, at now: Date = .now) async throws {
        let holidays = try await api.listHolidays(in: regionCode)
        let context = container.mainContext
        let keys = Set(holidays.map { PublicHoliday.key(regionCode, $0.id) })
        for saved in try context.holidays(in: regionCode) where !keys.contains(saved.key) { context.delete(saved) }
        for holiday in holidays {
            // Updates the saved holiday with the same key, if there is one.
            context.insert(
                PublicHoliday(
                    regionCode: regionCode, externalID: holiday.id, title: holiday.title, firstDay: holiday.firstDay,
                    lastDay: holiday.lastDay, notes: holiday.notes, downloadedAt: now))
        }
        try context.saveOrRollBack()
    }
}
