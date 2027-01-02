import SwiftData
import SwiftUI

/// Loads the holidays and connects `HolidaysScreen` to the rest of the app.
struct HolidaysView: View {
    let publicHolidays: PublicHolidayService
    let now: Date
    /// Shows the sample holidays, whatever countries are chosen.
    var isSample = false
    /// Whether the list takes the arrow keys when it appears.
    let takesFocus: Bool
    @Query private var savedHolidays: [PublicHoliday]
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // A redraw can come after SwiftData removes a model, and reading it then crashes.
        let holidays = savedHolidays.filter { $0.modelContext != nil }
        if isSample {
            let codes = Set(holidays.map(\.regionCode))
            HolidaysScreen(
                holidays: holidays, countries: Country.all.filter { codes.contains($0.code) }, now: now,
                takesFocus: takesFocus)
        } else {
            HolidaysScreen(
                holidays: holidays, countries: publicHolidays.chosenCountries, now: now,
                downloadStates: publicHolidays.downloadStates, isDownloading: publicHolidays.isDownloading,
                chooseCountries: { openSettings() }, tryAgain: tryAgain, takesFocus: takesFocus)
        }
    }

    private func tryAgain() {
        Task {
            await publicHolidays.retryFailedDownloads()
            let failed = publicHolidays.chosenCountries.filter { publicHolidays.downloadStates[$0.code] == .failed }
            guard let text = CountryList.failureText(for: failed) else { return }
            AccessibilityNotification.Announcement(text).post()
        }
    }
}
