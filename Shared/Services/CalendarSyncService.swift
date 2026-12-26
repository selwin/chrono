import Foundation
import SwiftData

/// Keeps the saved meetings in step with Google Calendar.
@MainActor
final class CalendarSyncService {
    /// By account key. Shared, because an older sync could finish last and overwrite a newer one.
    private var syncTasks: [String: Task<Void, any Error>] = [:]
    private let container: ModelContainer
    private let api: CalendarAPI
    private let getAccessToken: GetAccessToken

    init(container: ModelContainer, api: CalendarAPI = CalendarAPI(), getAccessToken: @escaping GetAccessToken) {
        self.container = container
        self.api = api
        self.getAccessToken = getAccessToken
    }

    /// Syncs now and after every `interval`, until its task is cancelled.
    func syncRepeatedly(every interval: Duration = .seconds(60)) async {
        while !Task.isCancelled {
            await syncAccounts()
            try? await Task.sleep(for: interval)
        }
    }

    /// An account that fails keeps its saved meetings.
    func syncAccounts() async {
        let accounts = (try? container.mainContext.fetch(FetchDescriptor<Account>())) ?? []
        // Separate, so one account can't hold back the others.
        let tasks = accounts.map(syncTask)
        for task in tasks { _ = await task.result }
    }

    /// Starts after any running sync, which may have asked Google before the latest change.
    func syncAgain(_ accountKey: String) async {
        _ = await syncTasks[accountKey]?.result
        guard let account = try? container.mainContext.account(accountKey) else { return }
        _ = await syncTask(for: account).result
    }

    /// Joins the account's sync if one is running.
    private func syncTask(for account: Account) -> Task<Void, any Error> {
        let key = account.key
        if let task = syncTasks[key] { return task }
        let task = Task {
            defer { syncTasks[key] = nil }
            try await syncAccount(account)
        }
        syncTasks[key] = task
        return task
    }

    private func syncAccount(_ account: Account) async throws {
        // The account can be removed while Google answers, so only these are used after that.
        let accountKey = account.key
        let initialEventKeys = Set(account.events.map(\.key))
        let endTimeCutoff = Date.now.addingTimeInterval(-24 * 60 * 60)
        let events = try await withAccessToken(for: account, from: getAccessToken) {
            try await api.listEvents(endingAfter: endTimeCutoff, accessToken: $0)
        }
        guard let account = try container.mainContext.account(accountKey) else { return }
        try save(events, to: account, initialEventKeys: initialEventKeys)
    }

    /// `initialEventKeys` are the meetings that were saved when the sync began.
    private func save(
        _ events: [CalendarAPI.ProviderEvent], to account: Account, initialEventKeys: Set<String>
    ) throws {
        let context = container.mainContext
        let savedEventsByKey = Dictionary(uniqueKeysWithValues: account.events.map { ($0.key, $0) })
        // Excludes meetings saved during the sync, because Google may have answered before they existed.
        var missingKeys = initialEventKeys
        for event in events {
            let key = CalendarEvent.key(account, event.id)
            missingKeys.remove(key)
            // Meetings deleted in chrono must not come back. Google keeps returning them as cancelled,
            // or as they were if it answered before the delete.
            if savedEventsByKey[key] == nil, event.isCancelled || initialEventKeys.contains(key) { continue }
            // Updates the saved meeting with the same key, if there is one.
            context.insert(CalendarEvent(account: account, event: event))
        }
        for key in missingKeys {
            if let event = savedEventsByKey[key] { context.delete(event) }
        }
        account.eventsLoadedAt = .now
        try context.saveOrRollBack()
    }
}
