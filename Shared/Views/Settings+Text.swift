import Foundation

extension Account {
    var statusText: String {
        switch state {
        case .connected: "Connected"
        case .needsReconnect: "Needs reconnecting"
        case .checkFailed: "Couldn’t check this account"
        }
    }

    /// Why the account has a problem, if Google or macOS said.
    var problemDetail: String? { state == .connected ? nil : errorDescription }
}

extension AddressBook.Access {
    var note: String {
        switch self {
        case .notAsked, .allowed: "Also suggest people you haven’t invited yet."
        case .refused: "Contacts access is off. You can turn it on in System Settings."
        }
    }

    /// Nil when there is nothing left to do.
    var buttonTitle: String? {
        switch self {
        case .notAsked: "Allow access"
        case .allowed: nil
        case .refused: "System Settings"
        }
    }
}

extension [PublicHoliday] {
    /// Such as "Synced 2 Jan, 14:03", with the day in the region's order. Nil if none of the countries has saved holidays.
    func lastSyncText(for countries: [Country], in timeZone: TimeZone = .current, locale: Locale = .current) -> String?
    {
        let codes = countries.map(\.code)
        let dayStyle = Date.FormatStyle(locale: locale, calendar: .gregorian(in: timeZone), timeZone: timeZone)
            .day().month(.abbreviated)
        // The oldest, so the text is true of every country.
        return filter { codes.contains($0.regionCode) }.map(\.downloadedAt).min().map {
            "Synced \($0.formatted(dayStyle)), \($0.timeText(in: timeZone))"
        }
    }
}
