import Foundation

/// The OAuth client from `Config/Local.xcconfig`, which reaches the app through Info.plist.
struct GoogleClient: Sendable {
    static let calendarScope = "https://www.googleapis.com/auth/calendar.events.owned"

    let id: String
    let secret: String

    init(id: String, secret: String) {
        self.id = id
        self.secret = secret
    }

    init?(info: [String: Any]) {
        guard let id = info["GoogleClientID"] as? String, !id.isEmpty else { return nil }
        self.init(id: id, secret: info["GoogleClientSecret"] as? String ?? "")
    }
}
