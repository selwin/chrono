import Foundation
import Testing

/// A file from the `Fixtures` folder.
enum Fixture {
    private final class BundleMarker {}

    static func url(_ name: String, _ fileExtension: String) throws -> URL {
        try #require(Bundle(for: BundleMarker.self).url(forResource: name, withExtension: fileExtension))
    }
}

extension CalendarEndpoint.Reply {
    /// A successful reply recorded from Google.
    static func recorded(_ name: String) throws -> Self {
        .json(200, try String(contentsOf: Fixture.url(name, "json"), encoding: .utf8))
    }
}
