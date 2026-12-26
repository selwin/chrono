import Foundation
import Observation
import SwiftData

/// Keeps the draft outside the views, so closing the form doesn't lose it.
@MainActor @Observable
final class MeetingComposer {
    var draft = EventDraft() {
        // The error was about the draft as it was.
        didSet { errorMessage = nil }
    }
    private(set) var errorMessage: String?
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    /// The meeting's account: the first connected one, until there is a picker.
    var sender: Account? {
        let connected = Account.State.connected
        var descriptor = FetchDescriptor<Account>(
            predicate: #Predicate { $0.state == connected }, sortBy: [SortDescriptor(\.email)])
        descriptor.fetchLimit = 1
        return try? container.mainContext.fetch(descriptor).first
    }

    /// Only saves a sample meeting for now, without a Meet link. Keeps the draft if it returns false.
    func create() -> Bool {
        errorMessage = nil
        // Checked again because the start can pass while the form is open.
        guard draft.errors().isEmpty, let start = draft.start, let end = draft.end else {
            errorMessage = "This meeting can't be created as it is. Check the details."
            return false
        }
        guard let sender else {
            errorMessage = "There is no connected sample account."
            return false
        }

        let context = container.mainContext
        context.insert(
            CalendarEvent(
                account: sender,
                externalID: draft.id.uuidString.lowercased().replacingOccurrences(of: "-", with: ""),
                title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines), start: start, end: end,
                guests: draft.guests.map { CalendarEvent.Guest(email: $0) }))
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = "Couldn't save the meeting. \(error.localizedDescription)"
            return false
        }
        draft = EventDraft()
        return true
    }
}
