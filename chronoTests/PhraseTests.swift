import Foundation
import Testing

/// Whole titles, checked by what the form ends up showing. Add another parser to `parsers` to compare it.
/// All are typed in Jakarta on Saturday, 26 December 2026.
struct PhraseTests {
    struct Phrase: Sendable {
        let title: String
        let day: String?
        let time: String?
        let minutes: Int
        let timeZone: String

        init(
            _ title: String, day: String? = nil, time: String? = nil, minutes: Int = 30,
            timeZone: String = "Asia/Jakarta"
        ) {
            self.title = title
            self.day = day
            self.time = time
            self.minutes = minutes
            self.timeZone = timeZone
        }
    }

    private static let parsers: [any EventParser] = [RegexEventParser()]

    /// Made up, except the first two, which were known misses. Replace them with titles you really typed.
    private static let standInPhrases = [
        Phrase("lunch for 2-3 people"),
        Phrase("5-7 jan offsite", day: "2027-01-05"),
        Phrase("standup tomorrow 9am", day: "2026-12-27", time: "09:00"),
        Phrase("1:1 with Budi thursday 2pm", day: "2026-12-31", time: "14:00"),
        Phrase("Sync next thursday at 14:00", day: "2026-12-31", time: "14:00"),
        Phrase("Quarterly review 12 jan 10-11:30", day: "2027-01-12", time: "10:00", minutes: 90),
        Phrase("coffee with Ana wed 8:30am", day: "2026-12-30", time: "08:30"),
        Phrase("Interview: backend engineer, monday 3pm, 45 min", day: "2026-12-28", time: "15:00", minutes: 45),
        Phrase("3-4 design review friday", day: "2027-01-01", time: "15:00", minutes: 60),
        Phrase(
            "call NY office mon 9am new york time", day: "2026-12-28", time: "09:00", timeZone: "America/New_York"),
        Phrase("Payroll cutoff on the 25th at noon", day: "2027-01-25", time: "12:00"),
        Phrase("board prep jan 8, 2027 4-5:30pm", day: "2027-01-08", time: "16:00", minutes: 90),
        Phrase(
            "Demo for Acme tues 11am pst for 1 hour", day: "2026-12-29", time: "11:00", minutes: 60,
            timeZone: "America/Los_Angeles"),
        Phrase("1-1 Dina today 5", day: "2026-12-26", time: "17:00"),
        Phrase("Sprint 14 planning monday 10am-12pm", day: "2026-12-28", time: "10:00", minutes: 120),
        Phrase("workshop for 10 to 12 guests friday 1pm", day: "2027-01-01", time: "13:00"),
        Phrase("Hiring sync 9.30am every monday", day: "2026-12-28", time: "09:30"),
        Phrase("Budget 2027 kickoff 4 jan 13:00-14:30", day: "2027-01-04", time: "13:00", minutes: 90),
        Phrase("catch up tomorrow afternoon", day: "2026-12-27"),
        Phrase("dinner sat 7pm", day: "2027-01-02", time: "19:00"),
    ]

    /// Wordings that other calendar apps and date parsers document.
    private static let common = [
        Phrase("dinner tonight at 8", day: "2026-12-26", time: "20:00"),
        Phrase("drinks this evening at 7:30", day: "2026-12-26", time: "19:30"),
        Phrase("standup tomorrow morning at 7", day: "2026-12-27", time: "07:00"),
        Phrase("games saturday night 8-11", day: "2027-01-02", time: "20:00", minutes: 180),
        Phrase("call 6 in the morning friday", day: "2027-01-01", time: "06:00"),
        Phrase("call friday 10 - 11 at night", day: "2027-01-01", time: "22:00", minutes: 60),
        Phrase("party tonight at 12", day: "2026-12-26"),
        Phrase("coffee tmrw 7am", day: "2026-12-27", time: "07:00"),
        Phrase("sync the day after tomorrow at 2", day: "2026-12-28", time: "14:00"),
        Phrase("review in two weeks at 9am", day: "2027-01-09", time: "09:00"),
        Phrase("review a week from friday 3pm", day: "2027-01-08", time: "15:00"),
        Phrase("review 3 days from now", day: "2026-12-29"),
        Phrase("review on the 5th of march 9am", day: "2027-03-05", time: "09:00"),
        Phrase("call friday 3 p.m. - 4 p.m.", day: "2027-01-01", time: "15:00", minutes: 60),
        Phrase("call friday at 8 o’clock in the evening", day: "2027-01-01", time: "20:00"),
        Phrase("sync friday @ 3", day: "2027-01-01", time: "15:00"),
        Phrase("sync friday between 2 and 4pm", day: "2027-01-01", time: "14:00", minutes: 120),
        Phrase("sync friday 9am through noon", day: "2027-01-01", time: "09:00", minutes: 180),
        Phrase("2-hour workshop monday 1pm", day: "2026-12-28", time: "13:00", minutes: 120),
        Phrase("sync for an hour and a half friday 2pm", day: "2027-01-01", time: "14:00", minutes: 90),
        Phrase("half-hour catch up monday 4pm", day: "2026-12-28", time: "16:00"),
    ]

    /// No single day or time is meant, so a guess could be wrong.
    private static let unclear = [
        "review 3/15",
        "24/7 support rota",
        "planning next week",
        "trip this weekend",
        "report end of month",
        "retro the 5th of next month",
        "darts in 15 minutes",
        "call in half an hour",
        "between 2 and 4 people",
        "call me in the morning",
    ].map { Phrase($0) }

    @Test(arguments: parsers, standInPhrases + common + unclear)
    func fillsDraftFromTitle(parser: any EventParser, phrase: Phrase) async throws {
        let jakarta = try #require(TimeZone(identifier: "Asia/Jakarta"))
        let resolver = DateResolver(
            now: try Date("2026-12-26T10:00:00+07:00", strategy: .iso8601), localTimeZone: jakarta)
        var draft = EventDraft()
        draft.timeZone = jakarta
        draft.apply(resolver.resolve(try await parser.findParts(in: phrase.title)), replacing: EventDetails())

        let day = draft.day.map { String(format: "%04d-%02d-%02d", $0.year ?? 0, $0.month ?? 0, $0.day ?? 0) }
        let time = draft.time.map { String(format: "%02d:%02d", $0.hour ?? 0, $0.minute ?? 0) }
        #expect(day == phrase.day)
        #expect(time == phrase.time)
        #expect(draft.minutes == phrase.minutes)
        #expect(draft.timeZone.identifier == phrase.timeZone)
    }

    /// The form's default is 30 minutes too, so the draft can't show whether these were read.
    @Test(arguments: parsers, ["half-hour catch up", "sync for half an hour", "30-minute call"])
    func readsALengthThatMatchesTheDefault(parser: any EventParser, title: String) async throws {
        let parts = try await parser.findParts(in: title)
        #expect(DateResolver(now: .now, localTimeZone: .gmt).resolve(parts).length == .minutes(30))
    }
}
