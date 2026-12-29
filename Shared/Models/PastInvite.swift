import Foundation
import SwiftData

/// A meeting chrono created, and who it invited. Kept after the meeting itself is gone.
/// `GuestSuggester` uses it to offer people who are often invited together.
@Model
final class PastInvite {
    /// The same as the meeting's `CalendarEvent`.
    @Attribute(.unique) private(set) var key: String
    var account: Account?
    /// From the draft, because someone can edit the event before chrono fetches it.
    private(set) var title: String
    /// From the draft too. Lowercase, each once.
    var guestEmails: [String]
    /// From the draft too.
    private(set) var startsAt: Date
    /// When chrono first knew that the meeting exists.
    private(set) var confirmedAt: Date

    init(
        account: Account, meetingKey: String, title: String, guestEmails: [String], startsAt: Date, confirmedAt: Date
    ) {
        key = meetingKey
        self.account = account
        self.title = title
        self.guestEmails = guestEmails.map { $0.lowercased() }
        self.startsAt = startsAt
        self.confirmedAt = confirmedAt
    }
}

extension PastInvite {
    /// Older ones are deleted.
    static func oldestKept(at now: Date = .now) -> Date {
        Calendar(identifier: .gregorian).date(byAdding: .year, value: -1, to: now) ?? .distantPast
    }
}
