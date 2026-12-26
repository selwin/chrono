import Foundation
import Observation
import SwiftData

/// Deletes meetings outside the view, so closing the window doesn't interrupt it.
@MainActor @Observable
final class MeetingsViewModel {
    typealias GetAccessToken = @MainActor (Account) async throws -> String

    /// Meetings with a delete in progress.
    private(set) var deletingKeys: Set<String> = []
    private(set) var errorMessage: String?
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
        guard let account = event.account, deletingKeys.insert(event.key).inserted else { return }
        errorMessage = nil
        // The event can be removed with its account while Google answers, so only these are used after that.
        let (key, eventID, title, accountKey) = (event.key, event.externalID, event.title, account.key)
        defer { deletingKeys.remove(key) }
        do {
            try await api.deleteEvent(id: eventID, accessToken: try await getAccessToken(account))
            try removeLocalEvent(key)
        } catch {
            let account = try? container.mainContext.account(accountKey)
            errorMessage =
                "chrono couldn’t confirm that “\(title)” was deleted. \(Account.describe(error, for: account))"
        }
    }

    func dismissError() {
        errorMessage = nil
    }

    private func removeLocalEvent(_ key: String) throws {
        let context = container.mainContext
        guard let event = try context.event(key) else { return }
        context.delete(event)
        try context.saveOrRollBack()
    }
}
