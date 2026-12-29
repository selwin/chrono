import Foundation
import Testing

/// What is left of a sentence for the title. Typed in Jakarta on Saturday, 26 December 2026.
struct EventTitleTests {
    private func title(of sentence: String) async throws -> String {
        let resolver = DateResolver(
            now: try Date("2026-12-26T10:00:00+07:00", strategy: .iso8601),
            localTimeZone: try #require(TimeZone(identifier: "Asia/Jakarta")))
        let parts = try await RegexEventParser().findParts(in: sentence)
        return parts.title(from: sentence, filling: resolver.resolve(parts))
    }

    @Test(arguments: [
        ("Design sync tomorrow at 14", "Design sync"),
        ("tomorrow at 3 with Budi", "Budi"),
        ("review on friday with Ana from 2 to 3pm", "Review with Ana"),
        ("Interview: backend engineer, monday 3pm, 45 min", "Interview: backend engineer"),
        ("Demo for Acme tues 11am pst for 1 hour", "Demo for Acme"),
        ("call NY office mon 9am in new york time", "Call NY office"),
        ("standup (daily) (friday at 9am)", "Standup (daily)"),
        ("lunch, tomorrow, with Ana", "Lunch, with Ana"),
        ("lunch tomorrow?", "Lunch?"),
        ("Sprint 3 - 5 jan", "Sprint 3"),
        ("hiring sync 9.30am every monday", "Hiring sync"),
        ("tomorrow at 14", ""),
        ("tomorrow at 14?", ""),
        ("", ""),
    ])
    func leavesOutWhatFilledInTheOtherFields(sentence: String, expected: String) async throws {
        #expect(try await title(of: sentence) == expected)
    }

    @Test(arguments: [
        ("Phase 3 review at 3", "Phase 3 review"),
        ("Phase 3 review friday 3", "Phase 3 review"),
        ("PST migration tomorrow 9am pst", "PST migration"),
        ("call in 30 min for 30 min", "Call in 30 min"),
        ("Review ratings at 3.5 tomorrow at 3", "Review ratings at 3.5"),
        ("review friday 3 people at 3", "Review 3 people"),
        ("10-11 people at lunch, 10-11", "10-11 people at lunch"),
    ])
    func takesOutTheRightOneOfARepeatedWord(sentence: String, expected: String) async throws {
        #expect(try await title(of: sentence) == expected)
    }

    @Test(arguments: [
        ("lunch  with Budi", "Lunch with Budi"),
        ("on call handover", "On call handover"),
        ("check in friday", "Check in"),
        // At 12 at night isn't understood, so it isn't lost either.
        ("party tonight at 12", "Party at 12"),
        ("sync mon.9am@example.com mon 9am", "Sync mon.9am@example.com"),
        ("budi@example.com and Ana <ana@example.com> friday", "budi@example.com and Ana <ana@example.com>"),
    ])
    func keepsEverythingElse(sentence: String, expected: String) async throws {
        #expect(try await title(of: sentence) == expected)
    }
}
