import Foundation

/// Finds the parts of an event in a typed line. A protocol because we expect to try other parsers.
protocol EventParser: Sendable {
    func parse(_ line: String) async throws -> EventParts
}

/// Words copied from the line, not yet interpreted.
struct EventParts: Equatable, Sendable {
    var title = ""
    var guests: [String] = []
    /// Such as "next thursday".
    var day: String?
    /// Such as "14:00" or "15:00-16:00".
    var time: String?
    /// Such as "45 min".
    var duration: String?
    /// Such as "pst" or "singapore time".
    var timeZone: String?
}

extension EventParts {
    /// Drops whatever isn't in the line, so no parser can invent a date or a guest.
    func keepingTypedFields(in line: String) -> EventParts {
        func typed(_ words: String?) -> String? {
            guard let words else { return nil }
            // Whole words, because "monthly" doesn't mention Monday.
            let pattern = #"(?<!\w)\#(NSRegularExpression.escapedPattern(for: words))(?!\w)"#
            return line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) == nil ? nil : words
        }
        // Whole addresses, because part of one can be somebody else's.
        let addresses = Set(Self.addressRanges(in: line).map { line[$0].lowercased() })
        return EventParts(
            title: title, guests: guests.filter { addresses.contains($0.lowercased()) }, day: typed(day),
            time: typed(time), duration: typed(duration), timeZone: typed(timeZone))
    }

    static func addressRanges(in line: String) -> [Range<String.Index>] {
        line.split { $0.isWhitespace || ",;<>()".contains($0) }.compactMap { word in
            var word = word
            while let last = word.last, ".:!?".contains(last) { word.removeLast() }
            return EventDraft.isEmail(String(word)) ? word.startIndex..<word.endIndex : nil
        }
    }
}
