import Foundation
import Observation
import SwiftData

/// Keeps the draft and sends it outside the views, so closing the form loses neither.
@MainActor @Observable
final class NewMeetingViewModel {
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
    /// Picked in the form, the latest first.
    private(set) var recentTimeZones: [TimeZone]
    /// Set by the Debug menu: the next meeting is created, but its reply is dropped like a timeout.
    var losesNextResponse = false
    private(set) var errorMessage: String?
    private let container: ModelContainer
    private let api: CalendarAPI
    private let parser: any EventParser
    private let defaults: UserDefaults
    private let linkDelays: [Duration]
    private let onCreate: @MainActor (_ accountKey: String) -> Void
    private let getAccessToken: GetAccessToken
    private var lastParsed = ParsedPrompt()

    private static let lastSenderKey = "lastSenderKey"
    private static let recentTimeZonesKey = "recentTimeZones"

    init(
        container: ModelContainer, api: CalendarAPI = CalendarAPI(), parser: any EventParser = RegexEventParser(),
        defaults: UserDefaults = .standard,
        linkDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8)],
        onCreate: @escaping @MainActor (_ accountKey: String) -> Void = { _ in },
        getAccessToken: @escaping GetAccessToken
    ) {
        self.container = container
        self.api = api
        self.parser = parser
        self.defaults = defaults
        self.linkDelays = linkDelays
        self.onCreate = onCreate
        self.getAccessToken = getAccessToken
        recentTimeZones = (defaults.stringArray(forKey: Self.recentTimeZonesKey) ?? [])
            .compactMap(TimeZone.init(identifier:))
    }

    /// Remembers the last four, so they are near the top of the list next time.
    func pickTimeZone(_ timeZone: TimeZone) {
        draft.timeZone = timeZone
        recentTimeZones = Array(([timeZone] + recentTimeZones.filter { $0 != timeZone }).prefix(4))
        defaults.set(recentTimeZones.map(\.identifier), forKey: Self.recentTimeZonesKey)
    }

    /// Fills in the title and what the prompt says, such as the day in "Sync tomorrow".
    /// Cancel this when the prompt changes, so a slow parser doesn't keep working on an old one.
    func fillFromPrompt() async {
        let prompt = draft.prompt
        // Opening the form again must not move "tomorrow" to another day.
        guard prompt != lastParsed.prompt else { return }
        let parts = try? await parser.findParts(in: prompt)
        guard !Task.isCancelled, prompt == draft.prompt else { return }
        // If the parser failed, the fields stay and the user can still fill them in.
        guard let parts else {
            lastParsed.prompt = prompt
            return
        }
        let details = DateResolver(now: .now, localTimeZone: .current).resolve(parts)
        draft.apply(details, replacing: lastParsed.details)
        draft.setPromptTitle(parts.title(from: prompt, filling: details))
        lastParsed = ParsedPrompt(prompt: prompt, details: details)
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
        // Until the prompt is read, the other fields can still be the previous prompt's.
        guard state != .creating, draft.prompt == lastParsed.prompt else { return }
        errorMessage = nil
        guard let accountKey, let sender = try? account(accountKey) else {
            errorMessage =
                state == .unconfirmed
                ? "The account that sent this is gone. Connect it again in Settings, or discard the draft."
                : "No account can send this. Connect or reconnect one in Settings."
            return
        }

        // Kept if this fails, so trying again can't switch to another account.
        pickedAccountKey = accountKey
        var stateIfNotSent = state
        state = .creating
        do {
            // The account can be removed while Google answers, so only its key is used after this.
            let result = try await withAccessToken(for: sender, from: getAccessToken) { token in
                if stateIfNotSent == .unconfirmed,
                    let event = try await api.getEvent(id: draft.eventID, accessToken: token)
                {
                    return CalendarAPI.CreateResult.created(event)
                }
                // Google doesn't have it, so the draft can be edited again.
                stateIfNotSent = .editing
                let result = await send(try checkedPayload(from: accountKey), accessToken: token)
                // Thrown, so that it is sent again with a new token.
                if case .notCreated(let response?) = result, response.status == 401 { throw response }
                return result
            }
            switch result {
            case .created(let event):
                finish(event, from: accountKey)
            case .notCreated(let response):
                fail(.editing, because: response?.localizedDescription ?? "Google couldn't be reached.")
            case .unconfirmed(let response):
                fail(.unconfirmed, because: response?.localizedDescription ?? "Google didn't send a usable reply.")
            }
        } catch {
            fail(stateIfNotSent, because: describe(error, from: accountKey))
        }
    }

    private func finish(_ event: ProviderEvent, from accountKey: String) {
        do {
            let meeting = try save(event, from: accountKey)
            // Saved separately, so that a failure here can't make the meeting look unsaved.
            try? container.mainContext.deletePastInvites(before: PastInvite.oldestKept())
            if meeting.meetingState == .pending {
                let meetingKey = meeting.key
                Task {
                    guard let account = try? account(accountKey), let token = try? await getAccessToken(account, nil)
                    else { return }
                    await waitForLink(to: meetingKey, eventID: event.id, accessToken: token)
                }
            }
            defaults.set(accountKey, forKey: Self.lastSenderKey)
            startNewDraft()
            onCreate(accountKey)
        } catch {
            // Try again finds the event and saves it then.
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
                + "Try again looks for it first, so guests aren't invited twice."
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
        lastParsed = ParsedPrompt()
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
        let pending = meetings.filter {
            $0.meetingState == .pending && $0.state != .cancelled && ($0.end ?? .distantFuture) > .now
        }
        let checks = Dictionary(grouping: pending, by: \.account).compactMap { account, meetings in
            account.map { account in
                let ids = meetings.map { (key: $0.key, eventID: $0.externalID) }
                return Task {
                    // One token for all of them, instead of asking Google for each.
                    guard let token = try? await getAccessToken(account, nil) else { return }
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
            let meetingURL = event.meetingURL
            let state = event.meetingState(meetingURL: meetingURL)
            if state == .pending { continue }
            // Looked up again because the account may have been removed.
            guard let meeting = try? container.mainContext.event(key) else { return }
            meeting.meetingState = state
            meeting.meetingURL = meetingURL
            try? container.mainContext.saveOrRollBack()
            return
        }
    }

    /// Saves the draft's guests too, so they can be suggested next time.
    private func save(_ event: ProviderEvent, from accountKey: String) throws -> CalendarEvent {
        let context = container.mainContext
        guard let account = try account(accountKey) else { throw NewMeetingError.accountRemoved }
        let guests = draft.guests
        // Fetched before anything changes, because a failed fetch wouldn't undo the changes before it.
        let contacts = try guests.map { try context.contact(Contact.key(account, $0)) }

        let confirmedAt = Date.now
        let meeting = event.makeCalendarEvent(for: account, meetingURL: event.meetingURL)
        context.insert(meeting)
        for (email, contact) in zip(guests, contacts) {
            // Inserting another with the same key would reset `createdAt`.
            if let contact {
                contact.lastInvitedAt = confirmedAt
            } else {
                context.insert(Contact(account: account, email: email, invitedAt: confirmedAt))
            }
        }
        // A draft without a start is never sent, so this skips only meetings without guests.
        if !guests.isEmpty, let startsAt = draft.start {
            context.insert(
                PastInvite(
                    account: account, meetingKey: meeting.key, title: draft.trimmedTitle, guestEmails: guests,
                    startsAt: startsAt, confirmedAt: confirmedAt))
        }
        try context.saveOrRollBack()
        return meeting
    }

    private func account(_ key: String) throws -> Account? {
        try container.mainContext.account(key)
    }

    private func describe(_ error: any Error, from accountKey: String) -> String {
        Account.describe(error, for: try? account(accountKey))
    }
}

/// A prompt and what it said. After a failed parse, the details are still the previous prompt's.
private struct ParsedPrompt {
    var prompt = ""
    var details = EventDetails()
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
