import Foundation
import Observation
import SwiftData

/// Keeps the draft and sends it outside the views, so closing the form loses neither.
@MainActor @Observable
final class NewMeetingViewModel {
    typealias AccessToken = @MainActor (Account) async throws -> String

    /// The draft can be changed only while `editing`.
    enum State {
        case editing
        case creating
        /// Google may already have this draft, so editing it could lose the edit.
        case unconfirmed
    }

    /// Replaced by a new draft once the meeting is created.
    var draft = EventDraft() {
        // The error was about the draft as it was. Text fields also write back unchanged text, which keeps it.
        didSet { if draft != oldValue { errorMessage = nil } }
    }
    /// The account picked for this draft. Nil until the user picks one or tries to create the meeting.
    var pickedAccountKey: String? {
        // The error may be about the previous account.
        didSet { if pickedAccountKey != oldValue { errorMessage = nil } }
    }
    private(set) var state = State.editing
    /// Set by the Debug menu: the next meeting is created, but its reply is dropped like a timeout.
    var losesNextResponse = false
    private(set) var errorMessage: String?
    private let container: ModelContainer
    private let api: CalendarAPI
    private let defaults: UserDefaults
    private let linkDelays: [Duration]
    private let accessToken: AccessToken

    private static let lastSenderKey = "lastSenderKey"

    init(
        container: ModelContainer, api: CalendarAPI = CalendarAPI(), defaults: UserDefaults = .standard,
        linkDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8)],
        accessToken: @escaping AccessToken
    ) {
        self.container = container
        self.api = api
        self.defaults = defaults
        self.linkDelays = linkDelays
        self.accessToken = accessToken
    }

    /// The picked account, or else the last one used, or else the first that works.
    func sender(from accounts: [Account]) -> Account? {
        if let picked = accounts.first(where: { $0.key == pickedAccountKey }) { return picked }
        // Another account can't tell whether the meeting exists.
        if state != .editing { return nil }
        let usable = accounts.filter { $0.state != .needsReconnect }
        let lastKey = defaults.string(forKey: Self.lastSenderKey)
        return usable.first { $0.key == lastKey } ?? usable.first
    }

    /// Emails the guests. Keeps the draft and sets `errorMessage` if it fails.
    /// Takes the key of the `sender` on screen, so the meeting never comes from another account.
    func create(from accountKey: String?) async {
        guard state != .creating else { return }
        errorMessage = nil
        guard let accountKey, let sender = try? account(accountKey) else {
            errorMessage =
                state == .unconfirmed
                ? "The account that sent this is gone. Connect it again in Accounts, or discard the draft."
                : "No account can send this. Connect or reconnect one in Accounts."
            return
        }

        // Kept if this fails, so trying again can't switch to another account.
        pickedAccountKey = accountKey
        var stateIfNotSent = state
        state = .creating
        do {
            // The account can be removed while Google answers, so only its key is used after this.
            let token = try await accessToken(sender)
            if stateIfNotSent == .unconfirmed,
                let event = try await api.getEvent(id: draft.eventID, accessToken: token)
            {
                finish(event, from: accountKey, accessToken: token)
                return
            }
            // Google doesn't have it, so the draft can be edited again.
            stateIfNotSent = .editing
            switch await send(try checkedPayload(from: accountKey), accessToken: token) {
            case .created(let event):
                finish(event, from: accountKey, accessToken: token)
            case .notCreated(let response):
                fail(.editing, because: response?.localizedDescription ?? "Google couldn't be reached.")
            case .unconfirmed(let response):
                fail(.unconfirmed, because: response?.localizedDescription ?? "Google didn't send a usable reply.")
            }
        } catch {
            fail(stateIfNotSent, because: describe(error, from: accountKey))
        }
    }

    private func finish(_ event: CalendarAPI.EventResponse, from accountKey: String, accessToken: String) {
        do {
            let meeting = try save(event, from: accountKey)
            if meeting.meetState == .pending {
                let meetingKey = meeting.key
                Task { await waitForLink(to: meetingKey, eventID: event.id, accessToken: accessToken) }
            }
            defaults.set(accountKey, forKey: Self.lastSenderKey)
            startNewDraft()
        } catch {
            // Try Again finds the event and saves it then.
            state = .unconfirmed
            errorMessage =
                "The meeting is in Google Calendar, but chrono couldn't save it here. "
                + describe(error, from: accountKey)
        }
    }

    private func fail(_ newState: State, because reason: String) {
        state = newState
        errorMessage =
            newState == .unconfirmed
            ? "chrono couldn't confirm that the meeting was created. \(reason) "
                + "Try Again looks for it first, so guests aren't invited twice."
            : "Couldn't create the meeting. \(reason)"
    }

    /// Gives up on an unconfirmed meeting, which may still exist in Google Calendar.
    func discardDraft() {
        startNewDraft()
    }

    private func startNewDraft() {
        state = .editing
        pickedAccountKey = nil
        draft = EventDraft()
    }

    /// Checked right before sending, because the start can pass or the account can go while the form is open.
    private func checkedPayload(from accountKey: String) throws -> CalendarAPI.EventPayload {
        guard try account(accountKey) != nil else { throw NewMeetingError.accountRemoved }
        guard draft.errors().isEmpty, let payload = CalendarAPI.getEventPayload(draft) else {
            throw NewMeetingError.invalidDraft
        }
        return payload
    }

    private func send(
        _ payload: CalendarAPI.EventPayload, accessToken: String
    ) async -> CalendarAPI.CreateResult {
        let result = await api.createEvent(payload, accessToken: accessToken)
        guard losesNextResponse, case .created = result else { return result }
        losesNextResponse = false
        return .unconfirmed(nil)
    }

    /// Asks again about links that were still pending when chrono quit or stopped asking.
    func checkPendingLinks() async {
        let meetings = (try? container.mainContext.fetch(CalendarEvent.bySoonest)) ?? []
        let pending = meetings.filter { $0.meetState == .pending && $0.state != .cancelled && $0.end > .now }
        let checks = Dictionary(grouping: pending, by: \.account).compactMap { account, meetings in
            account.map { account in
                let ids = meetings.map { (key: $0.key, eventID: $0.externalID) }
                return Task {
                    // One token for all of them, because refreshing twice at once makes one fail.
                    guard let token = try? await accessToken(account) else { return }
                    for id in ids { await waitForLink(to: id.key, eventID: id.eventID, accessToken: token) }
                }
            }
        }
        for check in checks { await check.value }
    }

    /// Google makes the link after it replies. If it takes longer than this, the row stays pending
    /// until `checkPendingLinks`.
    private func waitForLink(to key: String, eventID: String, accessToken: String) async {
        for delay in linkDelays {
            try? await Task.sleep(for: delay)
            // A failed request just waits for the next one.
            guard let event = try? await api.getEvent(id: eventID, accessToken: accessToken) else { continue }
            let state = CalendarEvent.MeetState(event)
            if state == .pending { continue }
            // Looked up again because the account may have been removed.
            guard let meeting = try? meeting(key) else { return }
            meeting.meetState = state
            meeting.meetURL = event.meetURL
            try? saveContext()
            return
        }
    }

    private func save(_ event: CalendarAPI.EventResponse, from accountKey: String) throws -> CalendarEvent {
        guard let account = try account(accountKey) else { throw NewMeetingError.accountRemoved }
        let meeting = CalendarEvent(account: account, event: event)
        container.mainContext.insert(meeting)
        try saveContext()
        return meeting
    }

    private func saveContext() throws {
        let context = container.mainContext
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func meeting(_ key: String) throws -> CalendarEvent? {
        try container.mainContext.fetch(FetchDescriptor(predicate: #Predicate { $0.key == key })).first
    }

    private func account(_ key: String) throws -> Account? {
        try container.mainContext.fetch(FetchDescriptor(predicate: #Predicate { $0.key == key })).first
    }

    private func describe(_ error: any Error, from accountKey: String) -> String {
        if let account = try? account(accountKey), account.state == .needsReconnect {
            return "\(account.email) needs reconnecting in Accounts."
        }
        // The account was removed or reconnected while its token was being refreshed.
        if error is CancellationError { return "The account changed meanwhile. Try again." }
        return error.localizedDescription
    }
}

private enum NewMeetingError: LocalizedError {
    case accountRemoved
    case invalidDraft

    var errorDescription: String? {
        switch self {
        case .accountRemoved: "Its account was removed from chrono."
        case .invalidDraft: "Check the details: something is missing, or the start has passed."
        }
    }
}
