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
            "Your reply wasn’t sent. You may be invited to only some of these meetings. Try “Only this meeting”."
        case CalendarAPI.ReplyError.notInvited: "Your reply wasn’t sent. You’re no longer invited to this meeting."
        case is URLError: "Your reply wasn’t sent. Check your connection and try again."
        default: "Your reply wasn’t sent. \(Account.describe(error, for: account))"
        }
    }

    /// Joins the account's sync if one is running.
    private func syncTask(for account: Account) -> Task<Void, any Error> {
        let key = account.key
        if let task = syncTasks[key] { return task }
        let task = Task {
            defer { syncTasks[key] = nil }
            do {
                try await syncAccount(account)
                failedKeys.remove(key)
            } catch {
                // A cancelled sync says nothing about Google, because the account changed meanwhile.
                if !(error is CancellationError) { failedKeys.insert(key) }
                throw error
            }
        }
        syncTasks[key] = task
        return task
    }

    private func syncAccount(_ account: Account) async throws {
        // The account can be removed while Google answers, so only these are used after that.
        let accountKey = account.key
        let initialEventKeys = Set(account.events.map(\.key))
        let now = Date.now
        let windowStart = CalendarEvent.syncWindowStart(at: now)
        let windowEnd = CalendarEvent.syncWindowEnd(at: now)
        let events = try await withAccessToken(for: account, from: getAccessToken) {
            try await api.listEvents(from: windowStart, to: windowEnd, accessToken: $0)
        }
        guard let account = try container.mainContext.account(accountKey) else { return }
        try save(events, to: account, initialEventKeys: initialEventKeys)
    }

    /// `initialEventKeys` are the meetings that were saved when the sync began.
    private func save(
        _ events: [ProviderEvent], to account: Account, initialEventKeys: Set<String>
    ) throws {
        let context = container.mainContext
        let savedEventsByKey = Dictionary(uniqueKeysWithValues: account.events.map { ($0.key, $0) })
        // Excludes meetings saved during the sync, because Google may have answered before they existed.
        var missingKeys = initialEventKeys
        for event in events {
            let key = CalendarEvent.key(account, event.id)
            if event.isCancelled {
                missingKeys.remove(key)
                // Google may send only the ID, so keep the title and times. Without an end, it would never
                // leave the list. One that isn't saved stays out, as it may have been deleted in chrono.
                savedEventsByKey[key]?.state = .cancelled
                continue
            }
            let meetingURL = event.meetingURL
            guard Self.shouldSave(event, meetingURL: meetingURL) else { continue }
            missingKeys.remove(key)
            // Deleted in chrono after Google answered, so it must not come back.
            if savedEventsByKey[key] == nil, initialEventKeys.contains(key) { continue }
            // Updates the saved meeting with the same key, if there is one.
            let calendarEvent = event.makeCalendarEvent(for: account, meetingURL: meetingURL)
            context.insert(calendarEvent)
            // The reply arrived after all. One meeting's answer doesn't show that about a reply to its series.
            if let failed = failedReplies[key], failed.scope == .thisMeeting,
                failed.response == calendarEvent.ownResponse
            {
                failedReplies[key] = nil
            }
        }
        for key in missingKeys {
            if let event = savedEventsByKey[key] { context.delete(event) }
        }
        account.eventsLoadedAt = .now
        try context.saveOrRollBack()
    }

    /// chrono's own meetings are saved even without a link. Others are saved only if they can be joined.
    /// Declined invitations are kept, so the answer can be changed, but not your own meetings that you declined.
    private static func shouldSave(_ event: ProviderEvent, meetingURL: URL?) -> Bool {
        if event.isDeclined, event.organizer?.isSelf == true { return false }
        return event.isCreatedByChrono || (event.start != nil && !event.isAllDay && meetingURL != nil)
    }
}
