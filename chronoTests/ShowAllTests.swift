import Testing

struct ShowAllTests {
    @Test(arguments: [
        (0, 0, nil), (10, 10, nil), (11, 10, "Show all 11 guests"), (45, 10, "Show all 45 guests"),
    ])
    func onlyMoreThanTenGuestsAreCutAndLinked(total: Int, shown: Int, link: String?) {
        let guests = (0..<total).map { CalendarEvent.Guest(email: "\($0)@example.com", response: .needsAction) }
        #expect(ShowAll.shownGuests(of: guests) == Array(guests[..<shown]))
        #expect(ShowAll.guestsLinkText(total: total) == link)
    }

    @Test func theCardClosesOnceItsMeetingOrContentIsGone() {
        func staysOpen(
            _ content: ShowAll.Content, selectedKey: String? = "sync", isFormShown: Bool = false,
            hasNotes: Bool = true, hasGuests: Bool = true
        ) -> Bool {
            ShowAll(meetingKey: "sync", content: content).staysOpen(
                selectedKey: selectedKey, isFormShown: isFormShown, hasNotes: hasNotes, hasGuests: hasGuests)
        }
        for content in [ShowAll.Content.notes, .guests] {
            #expect(staysOpen(content))
            // Another meeting is chosen, or selected because this one was deleted or removed by a refresh.
            #expect(!staysOpen(content, selectedKey: "crit"))
            // It was the last meeting.
            #expect(!staysOpen(content, selectedKey: nil))
            #expect(!staysOpen(content, isFormShown: true))
        }
        // A refresh can remove one and leave the other.
        #expect(!staysOpen(.notes, hasNotes: false))
        #expect(staysOpen(.notes, hasGuests: false))
        #expect(!staysOpen(.guests, hasGuests: false))
        #expect(staysOpen(.guests, hasNotes: false))
    }
}
