import Foundation
import Testing

struct EventDraftTextTests {
    /// Dates and times look different in each region, so only the rest is compared.
    @Test func thePreviewNamesWhatIsMissingAndAForeignTimeZone() throws {
        let jakarta = try #require(TimeZone(identifier: "Asia/Jakarta"))
        var draft = EventDraft(guestText: "budi@example.com")
        draft.timeZone = jakarta
        let duration = EventDraft.durationText(30)
        #expect(draft.previewText(localTimeZone: jakarta) == "No day, No time, \(duration), budi@example.com")

        draft.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        #expect(
            draft.previewText(localTimeZone: jakarta)
                == "No day, No time, America/New York, \(duration), budi@example.com")

        draft.day = DateComponents(year: 2026, month: 12, day: 31)
        draft.time = DateComponents(hour: 14, minute: 0)
        #expect(!draft.previewText(localTimeZone: jakarta).contains("No "))
    }
}
