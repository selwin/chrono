import Foundation

/// Finds the parts of an event in its title. A protocol because we expect to try other parsers.
protocol EventParser: Sendable {
    /// Call `findParts` instead, which prepares the title and checks the result.
    func parse(_ title: String) async throws -> EventParts
}

extension EventParser {
    func findParts(in title: String) async throws -> EventParts {
        // Without addresses, so "mon@example.com" doesn't mean Monday. The ending tells them from "friday@14.00".
        let address = #"[^\s,;<>()@]+@[A-Za-z0-9.-]+\.[A-Za-z][A-Za-z0-9-]*"#
        let text = title.replacingOccurrences(of: address, with: EventParts.removedAddress, options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return try await parse(text).keepingTypedFields(in: text)
    }
}

/// Words copied from the title, not yet interpreted.
struct EventParts: Equatable, Sendable {
    /// Unicode's object replacement character. Keeps the words around an address from becoming neighbors.
    static let removedAddress = "\u{FFFC}"

    /// Such as "next thursday" or "friday evening".
    var day: String?
    /// Such as "14:00" or "15:00-16:00".
    var time: String?
    /// Such as "45 min".
    var duration: String?
    /// Such as "pst" or "singapore time".
    var timeZone: String?
}

extension EventParts {
    /// Drops whatever isn't in the title, so no parser can invent a date.
    func keepingTypedFields(in title: String) -> EventParts {
        func typed(_ words: String?) -> String? {
            guard let words else { return nil }
            // Whole words, because "monthly" doesn't mention Monday.
            let pattern = #"(?<!\w)\#(NSRegularExpression.escapedPattern(for: words))(?!\w)"#
            return title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) == nil ? nil : words
        }
        return EventParts(
            day: typed(day), time: typed(time), duration: typed(duration), timeZone: typed(timeZone))
    }
}
