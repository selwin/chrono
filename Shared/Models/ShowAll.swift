/// A card with all of one meeting's notes or guests, in the place of its details.
struct ShowAll: Equatable {
    enum Content { case notes, guests }

    private static let guestLimit = 10

    let meetingKey: String
    let content: Content

    /// What the details card shows of a long guest list. The rest is behind a link.
    static func shownGuests(of guests: [CalendarEvent.Guest]) -> [CalendarEvent.Guest] {
        Array(guests.prefix(guestLimit))
    }

    /// Nil if every guest is already shown.
    static func guestsLinkText(total: Int) -> String? {
        total > guestLimit ? "Show all \(total) guests" : nil
    }

    /// False once the form or another meeting takes its place, or a refresh leaves nothing to show.
    /// A deleted meeting is no longer selected.
    func staysOpen(selectedKey: String?, isFormShown: Bool, hasNotes: Bool, hasGuests: Bool) -> Bool {
        guard selectedKey == meetingKey, !isFormShown else { return false }
        return switch content {
        case .notes: hasNotes
        case .guests: hasGuests
        }
    }
}
