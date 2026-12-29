import Foundation

/// Takes one part at a time out of the sentence, so no word is read twice.
struct RegexEventParser: EventParser {
    func parse(_ sentence: String) async throws -> EventParts {
        var text = sentence
        var parts = EventParts()

        /// Leaves markers, so the words on either side don't become neighbors. As many as there were characters, so
        /// a place in `text` is the same place in the sentence.
        /// Refused words are taken out too, so no other pattern reads a part of them.
        func take(
            _ patterns: [String], leaving marker: String = Marker.other,
            if isUnderstood: (String) -> Bool = { _ in true }
        ) -> Substring? {
            for pattern in patterns {
                while let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                    let isUnderstood = isUnderstood(String(text[range]))
                    let place = NSRange(range, in: text)
                    text.replaceSubrange(
                        range, with: String(repeating: isUnderstood ? marker : Marker.refused, count: place.length))
                    if isUnderstood { return Range(place, in: sentence).map { sentence[$0] } }
                }
            }
            return nil
        }

        // The day comes before the time, so the 12 in "jan 12" isn't read as an hour.
        parts.day = take(Pattern.days, leaving: Marker.day)
        // The 2-3 in "2-3 people" isn't a time, and the 3 in "2-3 hours" isn't a length.
        while take([Pattern.countRange], leaving: Marker.refused) != nil {}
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
    private static let amount = #"(?:\d{1,3}|\#(anyOf(DateResolver.amounts.keys)))"#

    private static let dayNumber = #"\d{1,2}(?:st|nd|rd|th)?"#
    private static let year = #"(?:,? 20\d\d\b(?!:))?"#
    private static let hours = "(?:h|hrs?|hours?)"
    private static let minutes = "(?:m|mins?|minutes?)"
    /// What makes the number before it an hour.
    private static let clockSuffix = #"(?:am|pm|[ap]\.m\.?|o['’]clock)"#
    /// Without " - ", because "Sprint 3 - 5 jan" is one day.
    private static let daySeparator = "(?:-|–| to )"
    /// Not the hour in "may 5pm" or "may 5:30", or the length in "may 45 min".
    private static let monthThenDay =
        #"\#(month) \#(dayNumber)\b(?![:.]\d| ?(?:\#(clockSuffix)|\#(hours)|\#(minutes))\b)"#
    /// Such as "evening" in "friday evening". Kept with the day, so that "at 8" after it means 20:00.
    private static let partOfDay = #"(?: (?:morning|afternoon|evening|night)\b)?"#
    static let days = [
        #"\b\d{4}-\d\d-\d\d\b"#,
        // "5-7 jan", but not "3-4 jan 5", where 3-4 is the time.
        #"(?<![\d:.])\b\#(dayNumber)\#(daySeparator)\#(dayNumber) (?!\#(monthThenDay)(?!\#(separator)\d))"#
            + #"(?:of )?\#(month)\b\#(year)"#,
        #"(?<![\d:.])(?<!\d\#(daySeparator))\b\#(dayNumber) (?:of )?\#(month)\b\#(year)"#,
        #"\b\#(monthThenDay)\#(year)"#,
        #"\bthe \d{1,2}(?:st|nd|rd|th)\b(?! of next\b)"#,
        #"\b\#(amount) (?:day|week)s? from (?:now|today|tomorrow|\#(weekday))\b"#,
        #"\bin (?:\d{1,3} days?|\#(amount) weeks?)\b"#,
        #"\b(?:the )?day after tomorrow\b"#,
        #"\b(?:today|tonight|this (?:morning|afternoon|evening)|tomorrow|tmrw|tmr|tmw)\b"#,
        #"\bnext week (?:on )?\#(weekday)\b"#,
        #"\b\#(weekday),? (?:of )?next week\b"#,
        #"\b(?:next |this )?\#(weekday)\b"#,
    ].map { $0 + partOfDay }

    /// "in 2 hours" is a start, not a length.
    private static let durationStart = #"(?<!\bin )(?<![\d.:-])\b"#
    static let durations = [
        #"\#(durationStart)\d{1,2}(?:\.\d)?[ -]?\#(hours)(?: ?\d{1,2} ?\#(minutes))?\b"#,
        #"\#(durationStart)\d{1,3}[ -]?\#(minutes)\b"#,
        #"(?<=\bfor )an hour(?: and a half)?\b"#,
        #"(?<!\bin )\bhalf(?: an |[ -])hour\b"#,
    ]

    /// The numbers in "2-3 people". Only words that are nearly always counted, because "10-11 interviews" is a time.
    static let countRange =
        #"(?:(?<![\d:.-])\b\d{1,3}\#(separator)\d{1,3}|(?<=\bbetween )\d{1,3} and \d{1,3})"#
        + #"(?=(?: (?:people|ppl|pax|persons|guests|attendees|participants|candidates|seats|pages|items|options|"#
        + #"times|days|weeks|months|years)|-(?:person|people|seat|page|day|week|month|year)|[ -](?:\#(minutes)|\#(hours)))\b)"#

    /// Whatever is written like a time, such as "9pm" or "7:30 pm" but also "25:00". `DateResolver` refuses the wrong
    /// ones. Matching those too keeps the other half of their range from being read alone.
    private static let clockTime =
        #"(?:\d{1,2}[:.]\d\d(?: ?\#(clockSuffix))?|\d{1,2} ?\#(clockSuffix)|noon|midnight)"#
    private static let hour = #"(?:[01]?\d|2[0-3])"#
    private static let rangeEnd = "(?:\(clockTime)|\(hour))"
    private static let separator = " ?(?:-|–|to|until|till|through) ?"
    /// Not inside a longer number.
    private static let timeStart = #"(?<![\d:.-])\b"#
    private static let timeEnd = #"(?!\w)(?![:.-]?\d)"#
    private static let inPartOfDay = #"(?: (?:in the (?:morning|afternoon|evening)|at night)\b)"#
    static let times = [
        #"(?<=\bbetween )\#(rangeEnd) and \#(rangeEnd)\#(timeEnd)\#(inPartOfDay)?"#,
        #"\#(timeStart)\#(rangeEnd)\#(separator)\#(rangeEnd)\#(timeEnd)\#(inPartOfDay)?"#,
        #"\#(timeStart)\#(clockTime)\#(timeEnd)\#(inPartOfDay)?"#,
        #"\#(timeStart)\#(hour)\#(inPartOfDay)"#,
        #"(?<=\bat |@|@ )\#(hour)\#(timeEnd)"#,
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
