import Foundation

/// A meeting someone else organizes, and your answer to it.
extension CalendarEvent {
    /// Nil if Google marked no guest as you, such as when a group was invited.
    var ownResponse: Guest.Response? { guests.first { $0.email == selfAttendeeEmail }?.response }

    var isDeclined: Bool { !isOrganizer && ownResponse == .declined }

    /// Whether to ask for an answer.
    func needsReply(at now: Date) -> Bool {
        guard !isOrganizer, ownResponse == .needsAction, state != .cancelled, let end else { return false }
        return end > now
    }
}
