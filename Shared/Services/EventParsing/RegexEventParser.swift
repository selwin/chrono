import Foundation

/// Takes one part at a time out of the title, so no word is read twice.
struct RegexEventParser: EventParser {
    func parse(_ title: String) async throws -> EventParts {
        var text = title
        var parts = EventParts()

        /// Leaves a marker, so the words on either side don't become neighbors.
        /// Refused words are taken out too, so no other pattern reads a part of them.
        func take(
            _ patterns: [String], leaving marker: String = Marker.other,
            if isUnderstood: (String) -> Bool = { _ in true }
        ) -> String? {
            for pattern in patterns {
                while let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                    let words = String(text[range])
                    let isUnderstood = isUnderstood(words)
                    text.replaceSubrange(range, with: isUnderstood ? marker : Marker.refused)
                    if isUnderstood { return words }
                }
            }
            return nil
        }

        // The day comes before the time, so the 12 in "jan 12" isn't read as an hour.
        parts.day = take(Pattern.days, leaving: Marker.day)
        parts.duration = take(Pattern.durations, if: DateResolver.isDuration)
        parts.time = take(Pattern.times, leaving: Marker.time, if: DateResolver.isTime)
        parts.timeZone = take(Pattern.timeZones)
        return parts
    }
}

/// Private-use characters, which nobody types.
private enum Marker {
    static let day = "\u{E000}"
    static let time = "\u{E001}"
    static let other = "\u{E002}"
    /// Anything taken out except `refused`.
    static let found = "[\u{E000}-\u{E002}\(EventParts.removedAddress)]"
    static let refused = "\u{E003}"
}

private enum Pattern {
    private static let weekday = anyOf(DateResolver.weekdays.keys)
    private static let month = anyOf(DateResolver.months.keys)
    private static let abbreviation = anyOf(DateResolver.abbreviations.keys)
    private static let city = anyOf(DateResolver.cities.keys)

    private static let dayNumber = #"\d{1,2}(?:st|nd|rd|th)?"#
    private static let year = #"(?:,? 20\d\d\b(?!:))?"#
    private static let hours = "(?:h|hrs?|hours?)"
    private static let minutes = "(?:m|mins?|minutes?)"
    static let days = [
        #"\b\d{4}-\d\d-\d\d\b"#,
        #"(?<![\d:.])\b\#(dayNumber) \#(month)\b\#(year)"#,
        // Not the hour in "may 5pm" or "may 5:30", or the length in "may 45 min".
        #"\b\#(month) \#(dayNumber)\b(?![:.]\d| ?(?:am|pm|\#(hours)|\#(minutes))\b)\#(year)"#,
        #"\bthe \d{1,2}(?:st|nd|rd|th)\b"#,
        #"\bin \d{1,3} days?\b"#,
        #"\b(?:today|tomorrow)\b"#,
        #"\b(?:next |this )?\#(weekday)\b"#,
    ]

    /// "in 2 hours" is a start, not a length.
    private static let durationStart = #"(?<!\bin )(?<![\d.:-])\b"#
    static let durations = [
        #"\#(durationStart)\d{1,2}(?:\.\d)? ?\#(hours)(?: ?\d{1,2} ?\#(minutes))?\b"#,
        #"\#(durationStart)\d{1,3} ?\#(minutes)\b"#,
    ]

    /// Whatever is written like a time, such as "9pm" or "7:30 pm" but also "25:00". `DateResolver` refuses the wrong
    /// ones. Matching those too keeps the other half of their range from being read alone.
    private static let clockTime = #"(?:\d{1,2}[:.]\d\d(?: ?(?:am|pm))?|\d{1,2} ?(?:am|pm)|noon|midnight)"#
    private static let hour = #"(?:[01]?\d|2[0-3])"#
    private static let rangeEnd = "(?:\(clockTime)|\(hour))"
    private static let separator = " ?(?:-|–|to|until|till) ?"
    /// Not inside a longer number.
    private static let timeStart = #"(?<![\d:.-])\b"#
    private static let timeEnd = #"\b(?![:.-]?\d)"#
    static let times = [
        #"\#(timeStart)\#(rangeEnd)\#(separator)\#(rangeEnd)\#(timeEnd)"#,
        #"\#(timeStart)\#(clockTime)\#(timeEnd)"#,
        #"(?<=\bat )\#(hour)\#(timeEnd)"#,
        // "friday 3", but not "friday 3 people". A time zone after it is still text here.
        #"(?<=\#(Marker.day) )\#(hour)(?= *(?:\#(Marker.found)|$)| \#(timeZone))"#,
    ]

    private static let timeZone = #"(?:\#(abbreviation)|\#(city) time)\b"#
    static let timeZones = [
        #"\b(?:\#(abbreviation)|\#(city)) time\b"#,
        #"(?<=\#(Marker.time) )\#(abbreviation)\b"#,
    ]

    private static func anyOf(_ words: some Sequence<String>) -> String {
        "(?:" + words.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")"
    }
}
