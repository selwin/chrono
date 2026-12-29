import Foundation
import Testing

@MainActor
struct MeetingLinkOpenerTests {
    private struct Attempt: Equatable {
        let destination: String
        let link: URL
    }

    @Test(arguments: [
        (nil, ["default"]),
        ("com.example.works", ["com.example.works"]),
        ("com.example.missing", ["default"]),
        ("com.example.broken", ["com.example.broken", "default"]),
    ])
    func opensTheChosenAppOrElseTheDefaultBrowser(chosen: String?, destinations: [String]) async throws {
        let defaultsName = "chronoTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        defer { defaults.removePersistentDomain(forName: defaultsName) }
        defaults.set(chosen, forKey: JoinApp.preferredBundleIDKey)
        var attempts: [Attempt] = []
        let opener = MeetingLinkOpener(
            defaults: defaults,
            findApp: { $0 == "com.example.missing" ? nil : URL(filePath: "/Applications/\($0)") },
            openInApp: { link, app in
                attempts.append(Attempt(destination: app.lastPathComponent, link: link))
                if app.lastPathComponent == "com.example.broken" { throw CocoaError(.executableNotLoadable) }
            },
            openInDefaultBrowser: { attempts.append(Attempt(destination: "default", link: $0)) })
        let link = try #require(URL(string: "https://meet.google.com/abc-defg-hij"))

        await opener.open(link)

        #expect(attempts == destinations.map { Attempt(destination: $0, link: link) })
        // A fallback keeps the choice.
        #expect(defaults.string(forKey: JoinApp.preferredBundleIDKey) == chosen)
    }
}
