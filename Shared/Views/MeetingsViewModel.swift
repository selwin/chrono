import Foundation
import Observation
import SwiftData

/// Deletes meetings outside the view, so closing the window doesn't interrupt it.
@MainActor @Observable
final class MeetingsViewModel {
    struct FailedDelete {
        /// The meeting's key, to try again.
        let key: String
        let title: String
        let reason: String
    }

    /// Meetings with a delete in progress.
    private(set) var deletingKeys: Set<String> = []
    private(set) var failedDelete: FailedDelete?
    private let container: ModelContainer
    private let api: CalendarAPI
    private let getAccessToken: GetAccessToken

    init(container: ModelContainer, api: CalendarAPI = CalendarAPI(), getAccessToken: @escaping GetAccessToken) {
        self.container = container
        self.api = api
        self.getAccessToken = getAccessToken
    }

    /// Cancels the meeting for its guests. Its row stays until Google confirms.
    func delete(_ event: CalendarEvent) async {
        guard event.canDelete, let account = event.account, deletingKeys.insert(event.key).inserted else { return }
        failedDelete = nil
        // The event can be removed with its account while Google answers, so only these are used after that.
        let (key, eventID, title, accountKey) = (event.key, event.externalID, event.title, account.key)
        defer { deletingKeys.remove(key) }
        do {
            try await withAccessToken(for: account, from: getAccessToken) {
                try await api.deleteEvent(id: eventID, accessToken: $0)
            }
            try removeLocalEvent(key)
        } catch {
            let account = try? container.mainContext.account(accountKey)
            let isUnanswered = error is URLError && account?.state != .needsReconnect
            failedDelete = FailedDelete(
                key: key, title: title,
                reason: isUnanswered
                    ? "Google Calendar didn’t respond. Check your connection and try again."
                    : Account.describe(error, for: account))
        }
    }

    func dismissFailedDelete() {
        failedDelete = nil
    }

    private func removeLocalEvent(_ key: String) throws {
        let context = container.mainContext
        guard let event = try context.event(key) else { return }
        context.delete(event)
        try context.saveOrRollBack()
    }
}
