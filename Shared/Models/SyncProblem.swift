import Foundation

/// Why some meetings may be out of date. The sidebar shows one problem at a time.
struct SyncProblem {
    let title: String
    let lastLoadedText: String?
    /// The account to reconnect, if that would help.
    let signedOutAccount: Account?

    /// Signed-out accounts come first, because only the user can fix those.
    init?(accounts: [Account], failedKeys: Set<String>, now: Date, timeZone: TimeZone) {
        let loadedAt: Date?
        if let account = accounts.first(where: { $0.state == .needsReconnect }) {
            title = "\(account.email) is signed out"
            signedOutAccount = account
            loadedAt = account.eventsLoadedAt
        } else {
            let failed = accounts.filter { $0.state == .checkFailed || failedKeys.contains($0.key) }
            guard !failed.isEmpty else { return nil }
            // Not why, because the cause can be the connection, Google, or saving on this Mac.
            title = "Couldn't refresh meetings"
            signedOutAccount = nil
            // The oldest, so the text is true of every meeting shown.
            loadedAt = failed.compactMap(\.eventsLoadedAt).min()
        }
        lastLoadedText = loadedAt.map { loadedAt in
            let isToday = Calendar.gregorian(in: timeZone).isDate(loadedAt, inSameDayAs: now)
            let day = isToday ? "" : loadedAt.dayText(in: timeZone) + ", "
            return "Last loaded \(day)\(loadedAt.timeText(in: timeZone))"
        }
    }
}
