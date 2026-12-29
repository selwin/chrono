import AppKit

/// Opens meeting links in the app chosen in Settings.
@MainActor
struct MeetingLinkOpener {
    private let defaults: UserDefaults
    private let findApp: @MainActor (_ bundleID: String) -> URL?
    private let openInApp: @MainActor (_ link: URL, _ app: URL) async throws -> Void
    private let openInDefaultBrowser: @MainActor (_ link: URL) -> Void

    init(
        defaults: UserDefaults = .standard,
        findApp: @escaping @MainActor (_ bundleID: String) -> URL? = {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        },
        openInApp: @escaping @MainActor (_ link: URL, _ app: URL) async throws -> Void = {
            _ = try await NSWorkspace.shared.open([$0], withApplicationAt: $1, configuration: .init())
        },
        openInDefaultBrowser: @escaping @MainActor (_ link: URL) -> Void = { NSWorkspace.shared.open($0) }
    ) {
        self.defaults = defaults
        self.findApp = findApp
        self.openInApp = openInApp
        self.openInDefaultBrowser = openInDefaultBrowser
    }

    /// Uses the default browser if the chosen app is missing or macOS reports an error opening the link.
    /// chrono keeps the preference either way, so the app is used again once it works.
    func open(_ link: URL) async {
        if let bundleID = defaults.string(forKey: JoinApp.preferredBundleIDKey), let app = findApp(bundleID),
            (try? await openInApp(link, app)) != nil
        {
            return
        }
        openInDefaultBrowser(link)
    }

    /// Every app that tells macOS it opens web links, which can include some that aren't browsers.
    static func choices() -> JoinApp.Choices {
        // Use an HTTPS URL to look up registered handlers.
        let link = URL(string: "https://example.com")!
        var bundleIDs: Set<String> = []
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: link).compactMap { app -> JoinApp? in
            // The same app can be installed twice.
            guard let bundle = Bundle(url: app), let bundleID = bundle.bundleIdentifier,
                bundleIDs.insert(bundleID).inserted
            else { return nil }
            return JoinApp(bundleID: bundleID, displayName: displayName(of: bundle))
        }
        let defaultBrowser = NSWorkspace.shared.urlForApplication(toOpen: link).flatMap(Bundle.init)
        return JoinApp.Choices(
            defaultBrowserName: defaultBrowser.map(displayName),
            apps: apps.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending })
    }

    private static func displayName(of app: Bundle) -> String {
        // These are localized when the app has translations.
        let names = ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap {
            app.object(forInfoDictionaryKey: $0) as? String
        }
        return names.first { !$0.isEmpty } ?? app.bundleURL.deletingPathExtension().lastPathComponent
    }
}
