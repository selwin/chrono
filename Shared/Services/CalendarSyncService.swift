import Foundation
import Observation
import SwiftData

/// Keeps the saved meetings in step with Google Calendar, and sends your replies to invitations.
@MainActor @Observable
final class CalendarSyncService {
    /// Accounts whose last sync failed. Being offline isn't saved on the account, so only this shows it.
    private(set) var failedKeys: Set<String> = []
    /// Replies being sent, by `replyGroupKey`, so there is one at a time for each series. Shown over the saved answers,
    /// which stay what Google last confirmed.
    private(set) var pendingReplies: [String: PendingReply] = [:]
    /// By the meeting's key. Kept until the next answer, so an error isn't missed while another meeting is open.
    private(set) var failedReplies: [String: FailedReply] = [:]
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
    func syncAccounts(at now: Date = .now) async {
        let accounts = (try? container.mainContext.fetch(FetchDescriptor<Account>())) ?? []
        // Separate, so one account can't hold back the others.
        let tasks = accounts.map { syncTask(for: $0, at: now) }
        for task in tasks { _ = await task.result }
    }

    /// Starts after any running sync, which may have asked Google before the latest change.
    func syncAgain(_ accountKey: String) async {
        _ = await syncTasks[accountKey]?.result
        guard let account = try? container.mainContext.account(accountKey) else { return }
        _ = await syncTask(for: account).result
    }

    /// Does nothing while another reply for the series is being sent.
    func reply(_ response: CalendarEvent.Guest.Response, to event: CalendarEvent, for scope: ReplyScope) async {
        let groupKey = event.replyGroupKey
        guard let account = event.account, event.ownResponse != nil, pendingReplies[groupKey] == nil else { return }
        // The event can be removed while Google answers, so only these are used after that.
        let (eventKey, accountKey) = (event.key, account.key)
        let seriesID = scope == .everyMeeting ? event.recurringEventID : nil
        let id = seriesID ?? event.externalID
        failedReplies[eventKey] = nil
        pendingReplies[groupKey] = PendingReply(eventKey: eventKey, response: response)
        defer { pendingReplies[groupKey] = nil }

        do {
            try await withAccessToken(for: account, from: getAccessToken) {
                try await api.reply(response, to: id, accessToken: $0)
            }
        } catch {
            let account = try? container.mainContext.account(accountKey)
            let reason = Self.describeFailedReply(error, for: scope, account: account)
            failedReplies[eventKey] = FailedReply(response: response, scope: scope, reason: reason)
            return
        }
        if seriesID != nil {
            // The other meetings changed too.
            await syncAgain(accountKey)
        } else {
            // A running sync may have read the old answer, and would save it over this one.
            _ = await syncTasks[accountKey]?.result
            try? container.mainContext.event(eventKey)?.setOwnResponse(response)
            // Google has the reply, so if this fails, the next sync saves it.
            try? container.mainContext.saveOrRollBack()
        }
    }

    func dismissFailedReply(to event: CalendarEvent) {
        failedReplies[event.key] = nil
    }

    private static func describeFailedReply(_ error: any Error, for scope: ReplyScope, account: Account?) -> String {
        if account?.state == .needsReconnect { return Account.describe(error, for: account) }
        return switch error {
        case CalendarAPI.ReplyError.unconfirmed:
            "Google Calendar didn’t confirm your reply, so it may have been sent. Trying again can send another email."
        case CalendarAPI.ReplyError.notInvited where scope == .everyMeeting:
            "Your reply wasn’t sent. You may be invited to only some of these events. Try “Only this event”."
        case CalendarAPI.ReplyError.notInvited: "Your reply wasn’t sent. You’re no longer invited to this event."
        case is URLError: "Your reply wasn’t sent. Check your connection and try again."
        default: "Your reply wasn’t sent. \(Account.describe(error, for: account))"
        }
    }

    /// Joins the account's sync if one is running.
    private func syncTask(for account: Account, at now: Date = .now) -> Task<Void, any Error> {
        let key = account.key
        if let task = syncTasks[key] { return task }
        let task = Task {
            defer { syncTasks[key] = nil }
            do {
                try await syncAccount(account, at: now)
                // Checked first, because removing nothing would still redraw the views.
                if failedKeys.contains(key) { failedKeys.remove(key) }
            } catch {
                // A cancelled sync says nothing about Google, because the account changed meanwhile.
                if !(error is CancellationError) { failedKeys.insert(key) }
                throw error
            }
        }
        syncTasks[key] = task
        return task
    }

    private func syncAccount(_ account: Account, at now: Date) async throws {
        // The account can be removed while Google answers, so only these are used after that.
        let accountKey = account.key
        // Also needed for changes, to tell a new event from one that is deleted in chrono meanwhile.
        let initialEventKeys = Set(account.events.map(\.key))
        let window = CalendarEvent.syncWindowStart(at: now)..<CalendarEvent.syncWindowEnd(at: now)
        let changes = try await loadChanges(for: account, at: now)
        let reply = if let changes { changes } else { try await loadFullSync(for: account, window: window) }
        guard let account = try container.mainContext.account(accountKey) else { return }

        let isFull = changes == nil
        if isFull || !reply.events.isEmpty {
            apply(reply, isFull: isFull, window: window, to: account, initialEventKeys: initialEventKeys)
        } else if let loadedAt = account.eventsLoadedAt, now < loadedAt.addingTimeInterval(Self.unchangedSaveInterval) {
            return
        }
        // Saved with the events, so quitting halfway repeats changes instead of losing them.
        account.syncToken = reply.syncToken
        account.eventsLoadedAt = now
        if isFull { account.lastFullSyncAt = now }
        try container.mainContext.saveOrRollBack()
    }

    /// Nil if it is time for a full sync.
    private func loadChanges(for account: Account, at now: Date) async throws -> CalendarAPI.SyncReply? {
        guard let syncToken = account.syncToken, let lastFullSyncAt = account.lastFullSyncAt,
            now < lastFullSyncAt.addingTimeInterval(Self.fullSyncInterval)
        else { return nil }
        do {
            return try await withAccessToken(for: account, from: getAccessToken) {
                try await api.listChanges(since: syncToken, accessToken: $0)
            }
        } catch let response as CalendarAPI.ErrorResponse where response.status == 410 {
            // Google no longer accepts the token.
            return nil
        }
    }

    private func loadFullSync(for account: Account, window: Range<Date>) async throws -> CalendarAPI.SyncReply {
        // The account was removed while Google refused the token, and reading it would crash.
        guard account.modelContext != nil else { throw CancellationError() }
        return try await withAccessToken(for: account, from: getAccessToken) {
            try await api.listEvents(in: window, accessToken: $0)
        }
    }

    /// Brings in events that are now less than a year away, and removes old ones.
    private static let fullSyncInterval: TimeInterval = 24 * 60 * 60
    /// The views reload after every save, so a sync without changes is saved only this often. Until then, the older
    /// token works just as well.
    private static let unchangedSaveInterval: TimeInterval = 10 * 60

    /// Changes the account's events to match the reply, for the caller to save. `initialEventKeys` are the ones that
    /// were saved when the sync began.
    private func apply(
        _ reply: CalendarAPI.SyncReply, isFull: Bool, window: Range<Date>, to account: Account,
        initialEventKeys: Set<String>
    ) {
        let context = container.mainContext
        var savedEventsByKey = Dictionary(uniqueKeysWithValues: account.events.map { ($0.key, $0) })
        // Only a full sync shows that an event is gone by leaving it out. Excludes meetings saved during the sync,
        // because Google may have answered before they existed.
        var goneKeys = isFull ? initialEventKeys : []
        for event in reply.events {
            let key = CalendarEvent.key(account, event.id)
            // First, because a cancelled occurrence can name a series that is now a single event.
            if event.isCancelled {
                goneKeys.insert(key)
                continue
            }
            // An event that starts to repeat gets a new ID for each occurrence, and Google doesn't say the old one is
            // gone. A series itself is never saved.
            if let seriesID = event.recurringEventId { goneKeys.insert(CalendarEvent.key(account, seriesID)) }
            // Changes don't keep to the window of the full sync. A series without an end has years of them.
            guard Self.shouldSave(event), isFull || event.isInSyncWindow(window, in: reply.timeZone) else {
                goneKeys.insert(key)
                continue
            }
            goneKeys.remove(key)
            let calendarEvent: CalendarEvent
            if let saved = savedEventsByKey[key] {
                event.update(saved)
                calendarEvent = saved
            } else {
                // Deleted in chrono after Google answered, so it must not come back.
                if initialEventKeys.contains(key) { continue }
                calendarEvent = event.makeCalendarEvent(for: account)
                context.insert(calendarEvent)
                savedEventsByKey[key] = calendarEvent
            }
            // The reply arrived after all. One meeting's answer doesn't show that about a reply to its series.
            if let failed = failedReplies[key], failed.scope == .thisMeeting,
                failed.response == calendarEvent.ownResponse
            {
                failedReplies[key] = nil
            }
        }
        for key in goneKeys {
            if let event = savedEventsByKey[key] { context.delete(event) }
        }
    }

    /// Declined invitations are kept, so the answer can be changed, but not your own events that you declined.
    private static func shouldSave(_ event: ProviderEvent) -> Bool {
        if event.isDeclined, event.organizer?.isSelf == true { return false }
        // Without an end, someone else's event would never leave the list.
        return event.isCreatedByChrono || event.start != nil
    }
}
