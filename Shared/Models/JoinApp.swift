import Foundation

/// An installed app that can open a meeting's link.
struct JoinApp {
    let bundleID: String
    let displayName: String

    /// Where UserDefaults keeps the chosen app. Nothing is saved for the default browser.
    static let preferredBundleIDKey = "preferredJoinAppBundleID"

    struct Choices {
        var defaultBrowserName: String?
        /// Sorted by name. Includes the default browser.
        var apps: [JoinApp] = []
    }
}
