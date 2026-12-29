import Foundation

extension EventParts {
    /// The sentence without the words that filled in `details`, and without the joining words this leaves behind.
    /// Only for parts that `findParts` returned for the same sentence.
    func title(from sentence: String, filling details: EventDetails) -> String {
        // Words that filled in nothing stay, such as the 12 in "party tonight at 12".
        let taken = [
            (words: details.day == nil ? nil : day, marker: Marker.other),
            (details.time == nil ? nil : time, Marker.other),
            (details.length == nil ? nil : duration, Marker.other),
            (details.timeZone == nil ? nil : timeZone, Marker.timeZone),
        ].compactMap { part in part.words.map { (range: $0.startIndex..<$0.endIndex, marker: part.marker) } }

        var text = ""
        var rest = Self.withoutAddresses(sentence)[...]
        for (range, marker) in taken.sorted(by: { $0.range.lowerBound < $1.range.lowerBound })
        where range.lowerBound >= rest.startIndex {
            text += rest[..<range.lowerBound] + marker
            rest = rest[range.upperBound...]
        }
        text = Self.withoutMarkers(text + rest)

        // Such as the "?" of "tomorrow at 14?".
        if text.allSatisfy(\.isPunctuation) { return "" }
        text = text.prefix(1).uppercased() + text.dropFirst()
        for address in sentence.matches(of: Self.address) {
            guard let marker = text.range(of: Self.removedAddress) else { break }
            text.replaceSubrange(marker, with: address.output)
        }
        return text
    }

    /// Joining words go only beside a removed part, so "On call handover" and "Check in" keep theirs.
    private static func withoutMarkers(_ text: String) -> String {
        let joiner = #"(?:(?<![\w-])(?:at|on|from|for|by|with|between|until|every)(?![\w-])|@)"#
        let separator = #"[\s,;:–-]"#
        let steps = [
            // "on friday, at 3", and the "in" of "3pm in singapore time".
            (#"(?:[\s,;]|\#(joiner)|\bin(?= \#(Marker.timeZone))|\#(Marker.any))*\#(Marker.any)"#, Marker.other),
            (#"\(\s*\#(Marker.any)\s*\)"#, Marker.other),
            ("^\(Marker.any)(?:\(separator)|\(joiner))*", ""),
            ("\(Marker.any)(?:\(separator)|\(joiner))*$", ""),
            (#"\#(Marker.any)(?=[,;:?!.)])"#, ""),
            (Marker.any, " "),
            (#"\s+"#, " "),
            ("^\(separator)+|\(separator)+$", ""),
        ]
        return steps.reduce(text) { text, step in
            text.replacingOccurrences(of: step.0, with: step.1, options: [.regularExpression, .caseInsensitive])
        }
    }
}

/// Private-use characters, which nobody types.
private enum Marker {
    static let other = "\u{E000}"
    static let timeZone = "\u{E001}"
    static let any = "[\u{E000}\u{E001}]"
}
