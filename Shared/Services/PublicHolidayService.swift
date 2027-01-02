import Foundation
import Observation
import SwiftData

/// Keeps the chosen countries and source, and saves their public holidays.
@MainActor @Observable
final class PublicHolidayService {
    /// A country without upcoming holidays. One that has some shows nothing, because they stay until a download works.
    enum DownloadState {
        case downloading, failed
        /// Trying again. Looks the same as `failed`, so that a quick attempt doesn't flicker.
        case retrying
        /// Trying again, for long enough to show it.
        case retryingSlowly

        var showsProgress: Bool { self == .downloading || self == .retryingSlowly }
    }

    /// In the order they were added.
    private(set) var chosenCountries: [Country]
    /// The same for every country.
    private(set) var source: PublicHolidaySource
    /// By country code. Nothing for a first download that only just started, so that a quick one doesn't flicker.
    private(set) var downloadStates: [String: DownloadState] = [:]
    /// By country code. Shared, so a country is never downloaded twice at the same time.
    private var downloads: [String: Task<Void, Never>] = [:]
    var isDownloading: Bool { !downloads.isEmpty }
    /// The codes of countries whose last download failed, even if they still have upcoming holidays.
    private var failedCodes: Set<String> = []
    private let container: ModelContainer
    private let session: URLSession
    private let defaults: UserDefaults
    private let progressDelay: Duration

    /// Where UserDefaults keeps the country codes. An empty list is a choice too.
    static let chosenCodesKey = "holidayCountryCodes"
    static let sourceKey = "holidaySource"

    /// Chooses the Mac's region the first time.
    init(
        container: ModelContainer, session: URLSession = .shared, defaults: UserDefaults = .standard,
        regionCode: String? = Locale.current.region?.identifier, progressDelay: Duration = .milliseconds(300)
    ) {
        self.container = container
        self.session = session
        self.defaults = defaults
        self.progressDelay = progressDelay
        source = defaults.string(forKey: Self.sourceKey).flatMap(PublicHolidaySource.init) ?? .vacanza
        if let codes = defaults.stringArray(forKey: Self.chosenCodesKey) {
            chosenCountries = codes.compactMap(Country.withCode)
        } else {
            chosenCountries = [regionCode.flatMap(Country.withCode)].compactMap(\.self)
            saveChoice()
        }
    }

    // MARK: Choosing

    /// Adds or removes the country. Returns the download of an added one.
    @discardableResult
    func toggle(_ country: Country) -> Task<Void, Never>? {
        if chosenCountries.contains(country) {
            remove(country)
            return nil
        }
        chosenCountries.append(country)
        saveChoice()
        return download(country)
    }

    private func remove(_ country: Country) {
        chosenCountries.removeAll { $0 == country }
        saveChoice()
        downloads.removeValue(forKey: country.code)?.cancel()
        downloadStates[country.code] = nil
        failedCodes.remove(country.code)
        // If this fails, `deleteLeftovers` tries again the next time chrono opens.
        try? delete(container.mainContext.holidays(in: country.code))
    }

    /// Replaces every saved holiday at once, without waiting a day. Returns the downloads, or nil if nothing changed.
    @discardableResult
    func changeSource(to newSource: PublicHolidaySource) -> Task<Void, Never>? {
        guard newSource != source else { return nil }
        source = newSource
        defaults.set(newSource.rawValue, forKey: Self.sourceKey)
        for download in downloads.values { download.cancel() }
        downloads = [:]
        downloadStates = [:]
        failedCodes = []
        // Otherwise a failed download would leave the old source's holidays in the list, and not show that it failed.
        try? delete(container.mainContext.fetch(FetchDescriptor<PublicHoliday>()))
        let newDownloads = chosenCountries.map { download($0) }
        return Task { for download in newDownloads { await download.value } }
    }

    private func saveChoice() {
        defaults.set(chosenCountries.map(\.code), forKey: Self.chosenCodesKey)
    }

    // MARK: Downloading

    /// Keeps the holidays up to date, until its task is cancelled. Checks more than once a day, so a failed download is
    /// tried again soon.
    func refreshPeriodically(every interval: Duration = .seconds(15 * 60)) async {
        try? deleteLeftovers()
        while !Task.isCancelled {
            await refreshHolidays()
            try? await Task.sleep(for: interval)
        }
    }

    /// Downloads the countries whose last successful download was at least a day ago.
    func refreshHolidays(at now: Date = .now) async {
        let downloads = chosenCountries.filter { country in
            guard let downloadedAt = lastDownload(of: country) else { return true }
            return now >= downloadedAt.addingTimeInterval(24 * 60 * 60)
        }
        .map { download($0, at: now) }
        for download in downloads { await download.value }
    }

    /// Downloads every country, even if the last download was less than a day ago. Returns the ones that failed.
    func refreshNow() async -> [Country] {
        let downloads = chosenCountries.map { download($0) }
        for download in downloads { await download.value }
        return chosenCountries.filter { failedCodes.contains($0.code) }
    }

    /// Downloads only the countries that failed.
    func retryFailedDownloads() async {
        let downloads = chosenCountries.filter { downloadStates[$0.code] == .failed }.map { download($0) }
        for download in downloads { await download.value }
    }

    /// Removes the holidays of countries that are no longer chosen, such as the Mac's region in an older version.
    func deleteLeftovers() throws {
        let codes = chosenCountries.map(\.code)
        try delete(
            container.mainContext.fetch(
                FetchDescriptor<PublicHoliday>(predicate: #Predicate { !codes.contains($0.regionCode) })))
    }

    private func download(_ country: Country, at now: Date = .now) -> Task<Void, Never> {
        let code = country.code
        if let running = downloads[code] { return running }
        let hasUpcomingHolidays = hasUpcomingHolidays(in: country, at: now)
        // At once, so that Try again can't be clicked twice.
        if downloadStates[code] == .failed { downloadStates[code] = .retrying }
        let download = Task {
            var hasFailed = false
            do {
                // Cancelled once the download ends, or the country is removed.
                async let _ = hasUpcomingHolidays ? () : showProgress(of: code)
                try await updateHolidays(in: country, at: now)
            } catch {
                hasFailed = true
            }
            // The country was removed, and may have been added again with a download of its own.
            guard !Task.isCancelled else { return }
            downloads[code] = nil
            if hasFailed { failedCodes.insert(code) } else { failedCodes.remove(code) }
            downloadStates[code] = hasFailed && !hasUpcomingHolidays ? .failed : nil
        }
        downloads[code] = download
        return download
    }

    private func showProgress(of code: String) async {
        guard (try? await Task.sleep(for: progressDelay)) != nil, !Task.isCancelled else { return }
        downloadStates[code] = downloadStates[code] == .retrying ? .retryingSlowly : .downloading
    }

    /// Replaces the country's saved holidays. They stay as they are if the download fails or can't be read.
    private func updateHolidays(in country: Country, at now: Date) async throws {
        // Not over yet, and up to two years ahead, although sources list more.
        let end = Calendar.gregorian(in: .current).date(byAdding: .year, value: 2, to: now) ?? .distantFuture
        let savedDays = PlainDay.text(for: now, in: .current)..<PlainDay.text(for: end, in: .current)
        let holidays = try await source.api(session: session).listHolidays(in: country)
            .filter { savedDays.contains($0.day) }
        // Otherwise a late download would bring back the holidays of a removed country, or of the previous source.
        try Task.checkCancellation()
        let context = container.mainContext
        let keys = Set(holidays.map { PublicHoliday.key(country.code, $0.id) })
        for saved in try context.holidays(in: country.code) where !keys.contains(saved.key) { context.delete(saved) }
        for holiday in holidays {
            // Updates the saved holiday with the same key, if there is one.
            context.insert(
                PublicHoliday(
                    regionCode: country.code, externalID: holiday.id, title: holiday.title,
                    day: holiday.day, notes: holiday.notes, downloadedAt: now))
        }
        try context.saveOrRollBack()
    }

    /// Whether any saved holiday isn't over yet.
    private func hasUpcomingHolidays(in country: Country, at now: Date) -> Bool {
        let code = country.code
        let today = PlainDay.text(for: now, in: .current)
        let upcoming = FetchDescriptor<PublicHoliday>(
            predicate: #Predicate { $0.regionCode == code && $0.day >= today })
        return ((try? container.mainContext.fetchCount(upcoming)) ?? 0) > 0
    }

    /// Nil without saved holidays.
    private func lastDownload(of country: Country) -> Date? {
        let code = country.code
        var anyHoliday = FetchDescriptor<PublicHoliday>(predicate: #Predicate { $0.regionCode == code })
        anyHoliday.fetchLimit = 1
        return try? container.mainContext.fetch(anyHoliday).first?.downloadedAt
    }

    private func delete(_ holidays: [PublicHoliday]) throws {
        guard !holidays.isEmpty else { return }
        for holiday in holidays { container.mainContext.delete(holiday) }
        try container.mainContext.saveOrRollBack()
    }
}
