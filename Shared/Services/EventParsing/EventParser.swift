import Foundation

/// Finds the parts of an event in a typed sentence. A protocol because we expect to try other parsers.
protocol EventParser: Sendable {
    /// Call `findParts` instead, which prepares the sentence and checks the result.
    func parse(_ sentence: String) async throws -> EventParts
}

extension EventParser {
    func findParts(in sentence: String) async throws -> EventParts {
        let text = EventParts.withoutAddresses(sentence)
        return try await parse(text).locatingFields(in: text)
    }
}

/// Words from the sentence, not yet interpreted. After `findParts` they are slices of `withoutAddresses`, so they also
/// tell where they were found.
struct EventParts: Equatable, Sendable {
    /// Unicode's object replacement character. Keeps the words around an address from becoming neighbors.
    static let removedAddress = "\u{FFFC}"

    /// Such as "next thursday" or "friday evening".
    var day: Substring?
    /// Such as "14:00" or "15:00-16:00".
    var time: Substring?
    /// Such as "45 min".
    var duration: Substring?
    /// Such as "pst" or "singapore time".
    var timeZone: Substring?
}

extension EventParts {
    /// The ending tells an address from "friday@14.00".
    static var address: Regex<Substring> { /[^\s,;<>()@]+@[A-Za-z0-9.\-]+\.[A-Za-z][A-Za-z0-9\-]*/ }

    /// On one line, with a marker for each address, so "mon@example.com" doesn't mean Monday.
    static func withoutAddresses(_ sentence: String) -> String {
        sentence.replacing(address, with: removedAddress).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Finds the words of a parser that doesn't return slices. Drops those that aren't in the sentence, so no parser can
    /// invent a date.
    func locatingFields(in sentence: String) -> EventParts {
        func located(_ words: Substring?) -> Substring? {
            guard let words, words.base != sentence else { return words }
            // Whole words, because "monthly" doesn't mention Monday.
            let pattern = #"(?<!\w)\#(NSRegularExpression.escapedPattern(for: String(words)))(?!\w)"#
            return sentence.range(of: pattern, options: [.regularExpression, .caseInsensitive]).map { sentence[$0] }
        }
        return EventParts(
            day: located(day), time: located(time), duration: located(duration), timeZone: located(timeZone))
    }
}
