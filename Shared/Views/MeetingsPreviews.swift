#if DEBUG
    import SwiftData
    import SwiftUI

    /// The meetings screen on Monday, 28 December 2026 at 08:20, in each of its states.
    struct MeetingsPreview: View {
        enum State: CaseIterable {
            case normal, invitations, replyFailed, longInvitedAddress, mixedReplies, pastMeetings, manyGuests,
                longOrganizer, notes, longNotes
            case creatingLink, linkFailed, noLink, cancelled
            case confirmDelete, deleting, deleteFailed
            case signedOut, refreshFailed, empty, copied
            case allDay, allDayMeeting
        }

        private let state: State
        private let container: ModelContainer
        private let accounts: [Account]
        private let events: [CalendarEvent]
        private let newMeeting: NewMeetingViewModel?
        private let filter: EventFilter
        private let showing: ShowAll.Content?
        private static let timeZone = TimeZone(identifier: "Asia/Jakarta")!
        private static let now = date(day: 28, hour: 8, minute: 20)
        /// All of them are past guests, the most recent first.
        private static let people = AddressBook.People([
            AddressBook.Person(name: "Budi Hartono", givenName: "Budi", email: "budi@example.com"),
            AddressBook.Person(name: "Rani Putri", givenName: "Rani", email: "rani@example.com"),
            AddressBook.Person(name: "Dina Wijaya", givenName: "Dina", email: "dina@example.com"),
            AddressBook.Person(name: "Maya Santoso", givenName: "Maya", email: "maya@example.com"),
            AddressBook.Person(name: "Tomas Novak", givenName: "Tomas", email: "tomas@example.org"),
            AddressBook.Person(name: "Inês Duarte", givenName: "Inês", email: "ines@example.org"),
        ])

        /// Shows the new meeting form when there is a draft. Its days count from the real today.
        init(
            _ state: State, filter: EventFilter = .all, draft: EventDraft? = nil, showing: ShowAll.Content? = nil
        ) {
            self.state = state
            self.filter = filter
            self.showing = showing
            do {
                container = try ModelContainer(
                    for: Account.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            } catch {
                fatalError("Couldn't make the preview's database: \(error)")
            }
            let selwin = Account(provider: .google, externalID: "1", email: "selwin@example.com")
            let studio = Account(provider: .google, externalID: "2", email: "studio@example.org")
            accounts = [selwin, studio]
            for account in accounts {
                account.eventsLoadedAt = Self.date(day: 28, hour: 8, minute: 3)
                container.mainContext.insert(account)
            }
            events = state == .empty ? [] : Self.events(selwin: selwin, studio: studio, in: state)
            for event in events { container.mainContext.insert(event) }
            if state == .signedOut { studio.state = .needsReconnect }
            for (index, person) in Self.people.list.enumerated() {
                let invitedAt = Self.now.addingTimeInterval(TimeInterval(-index))
                container.mainContext.insert(Contact(account: selwin, email: person.email, invitedAt: invitedAt))
            }
            newMeeting = draft.map { [container] draft in
                // Without a token, nothing is sent to Google.
                let viewModel = NewMeetingViewModel(container: container) { _, _ in throw CancellationError() }
                viewModel.draft = draft
                return viewModel
            }
        }

        var body: some View {
            let selected = events.first { $0.title == selectedTitle }
            MeetingsScreen(
                events: events, accounts: accounts, now: Self.now,
                deletingKeys: state == .deleting ? Set([selected?.key].compactMap(\.self)) : [],
                failedSyncKeys: state == .refreshFailed ? Set(accounts.map(\.key)) : [],
                failedDelete: state == .deleteFailed
                    ? selected.map {
                        .init(
                            key: $0.key, title: $0.title,
                            reason: "Google Calendar didn’t respond. Check your connection and try again.")
                    } : nil,
                failedReplies: state == .replyFailed ? selected.map { [$0.key: Self.failedReply] } ?? [:] : [:],
                actions: MeetingsScreen.Actions(reply: { event, response, _ in event.setOwnResponse(response) }),
                newMeetingForm: newMeeting.map {
                    NewMeetingView(viewModel: $0, addressBook: AddressBook(samplePeople: Self.people)) {}
                },
                filter: filter, selectedKey: selected?.key,
                confirmingDelete: state == .confirmDelete ? selected : nil,
                copied: state == .copied ? selected.map { .init(key: $0.key, place: .list) } : nil,
                expandedCard: selected.flatMap { meeting in
                    showing.map { ShowAll(meetingKey: meeting.key, content: $0) }
                }
            )
            .modelContainer(container)
            .environment(\.timeZone, Self.timeZone)
            .preferredColorScheme(.light)
            .frame(idealWidth: 1000, idealHeight: 800)
        }

        private var selectedTitle: String {
            switch state {
            case .manyGuests, .longNotes: "Quarterly planning with every regional team"
            case .mixedReplies, .notes, .confirmDelete, .deleting, .deleteFailed: "Project sync"
            case .creatingLink, .linkFailed, .noLink: "Year-end review"
            case .cancelled: "Vendor catch-up"
            case .longOrganizer: "Call with Lisbon"
            case .invitations, .replyFailed, .longInvitedAddress: "Developer morning huddle with everyone"
            case .allDay: "Ines’s birthday"
            case .allDayMeeting: "Team offsite"
            case .normal, .pastMeetings, .signedOut, .refreshFailed, .empty, .copied: "Design crit"
            }
        }

        private static let failedReply = FailedReply(
            response: .accepted, scope: .thisMeeting,
            reason: "Your reply wasn’t sent. Check your connection and try again.")

        private static let notes = """
            <p>We'll go through the <a href="https://docs.google.com/document/d/1">task list</a> first.</p><br>\
            <b>Agenda</b><ol><li>What changed since Thursday, and what is still waiting for a reply</li>\
            <li>Plans for January</li></ol><br>Questions? Ask budi@example.com or see https://example.com/faq.<br>
            """

        /// `day` counts from 1 December 2026, so 38 is 7 January.
        private static func date(day: Int, hour: Int, minute: Int = 0) -> Date {
            let components = DateComponents(
                timeZone: timeZone, year: 2026, month: 12, day: day, hour: hour, minute: minute)
            return Calendar(identifier: .gregorian).date(from: components)!
        }

        private static func events(selwin: Account, studio: Account, in state: State) -> [CalendarEvent] {
            func guest(_ email: String, _ response: CalendarEvent.Guest.Response = .needsAction)
                -> CalendarEvent.Guest
            {
                CalendarEvent.Guest(email: email, response: response)
            }
            func event(
                _ title: String, from account: Account, _ start: Date, minutes: Double = 30,
                code: String = "abc-defg-hij", guests: [CalendarEvent.Guest]
            ) -> CalendarEvent {
                CalendarEvent(
                    account: account, externalID: title, title: title, start: start,
                    end: start.addingTimeInterval(minutes * 60), guests: guests, meetingState: .ready,
                    meetingURL: URL(string: "https://meet.google.com/\(code)"),
                    calendarURL: URL(string: "https://calendar.google.com/calendar/"))
            }

            let crit = event(
                "Design crit", from: selwin, date(day: 28, hour: 9),
                guests: [guest("budi@example.com", .accepted), guest("dina@example.com", .accepted)])
            let sync = event(
                "Project sync", from: selwin, date(day: 28, hour: 14), code: "kmn-pqrs-tuv",
                guests: [
                    guest("budi@example.com", .accepted), guest("rani@example.com", .tentative),
                    guest("maya@example.com", .declined), guest("bulan@example.com"),
                ])
            let vendor = event(
                "Vendor catch-up", from: studio, date(day: 28, hour: 16, minute: 30), minutes: 45,
                guests: [guest("tomas@example.org", .accepted), guest("ines@example.org")])
            let review = event(
                "Year-end review", from: selwin, date(day: 29, hour: 10), minutes: 60,
                guests: [guest("maya@example.com")])
            let lisbon = event(
                "Call with Lisbon", from: studio, date(day: 29, hour: 15),
                guests: [guest("ines@example.org", .accepted)])
            let later = event(
                "Sync", from: selwin, date(day: 38, hour: 14), guests: [guest("budi@example.com", .accepted)])
            var events = [crit, sync, vendor, review, lisbon, later]

            let files = [
                "Developer task list", "Q1 roadmap and every regional team’s plans for the rest of the year.pdf",
            ]
            .map { CalendarEvent.Attachment(title: $0, url: URL(string: "https://drive.google.com/open")!) }

            switch state {
            case .invitations, .replyFailed, .longInvitedAddress:
                review.title = "Developer morning huddle with everyone"
                for event in [vendor, review, lisbon] {
                    event.isOrganizer = false
                    event.organizerEmail = "fajar@example.com"
                    event.selfAttendeeEmail = event.account?.email
                }
                vendor.guests.append(guest(studio.email))
                if state == .longInvitedAddress {
                    review.selfAttendeeEmail = "selwin.and.the.whole.regional.team@example.com"
                }
                review.guests.append(guest(review.selfAttendeeEmail ?? selwin.email))
                lisbon.guests.append(guest(studio.email, .declined))
            case .pastMeetings:
                let guests = [guest("dina@example.com", .accepted)]
                events.insert(event("Retro", from: selwin, date(day: 27, hour: 15), guests: guests), at: 0)
            case .manyGuests, .longNotes:
                sync.title = "Quarterly planning with every regional team"
                sync.guests += (1...27).map { guest("a.rather.long.address\($0)@example.com", .accepted) }
                if state == .longNotes {
                    (sync.notes, sync.attachments) = (Self.notes + String(repeating: Self.notes, count: 5), files)
                }
            case .notes: (sync.notes, sync.attachments) = (Self.notes, files)
            case .longOrganizer: lisbon.organizerEmail = "partnerships.and.events@lisbon.example.org"
            case .creatingLink: (review.meetingState, review.meetingURL) = (.pending, nil)
            case .linkFailed: (review.meetingState, review.meetingURL) = (.failed, nil)
            case .noLink: (review.meetingState, review.meetingURL) = (nil, nil)
            case .cancelled: vendor.state = .cancelled
            case .allDay, .allDayMeeting:
                func allDayEvent(
                    _ title: String, in account: Account, kind: CalendarEvent.Kind, _ firstDay: String,
                    to lastDay: String? = nil
                ) -> CalendarEvent {
                    CalendarEvent(
                        account: account, externalID: title, title: title, kind: kind, firstDay: firstDay,
                        lastDay: lastDay ?? firstDay, calendarURL: URL(string: "https://calendar.google.com/calendar/"))
                }
                // Already running, and in both accounts.
                let offsites = [selwin, studio].map { account in
                    allDayEvent("Team offsite", in: account, kind: .meeting, "2026-12-27", to: "2026-12-29")
                }
                for offsite in offsites {
                    offsite.guests = [guest("budi@example.com", .accepted)]
                    (offsite.meetingState, offsite.meetingURL) = (.ready, crit.meetingURL)
                }
                let birthdays = [selwin, studio].map { account in
                    allDayEvent("Ines’s birthday", in: account, kind: .birthday, "2026-12-29")
                }
                // In the order that they are fetched.
                events =
                    offsites + birthdays
                    + [allDayEvent("New Year’s Day", in: selwin, kind: .other, "2027-01-01")] + events
            default: break
            }
            return events
        }
    }

    #Preview("Normal") { MeetingsPreview(.normal) }
    #Preview("Invitations") { MeetingsPreview(.invitations) }
    #Preview("Reply not sent") { MeetingsPreview(.replyFailed) }
    #Preview("Long invited address") { MeetingsPreview(.longInvitedAddress) }
    #Preview("Your answer") {
        VStack(alignment: .leading, spacing: 24) {
            ForEach([CalendarEvent.Guest.Response.accepted, .declined, .tentative], id: \.self) { response in
                ForEach([false, true], id: \.self) { isAsking in
                    ReplyRow(
                        address: "selwin@example.com", response: response, isAsking: isAsking, isDisabled: false,
                        answer: { _ in }, change: {})
                }
            }
        }
        .padding(40)
        .background(.white)
    }
    #Preview("Mixed replies") { MeetingsPreview(.mixedReplies) }
    #Preview("Past meetings") { MeetingsPreview(.pastMeetings) }
    #Preview("Many guests") { MeetingsPreview(.manyGuests) }
    #Preview("Long organizer address") { MeetingsPreview(.longOrganizer) }
    #Preview("Notes and attachments") { MeetingsPreview(.notes) }
    #Preview("Long notes") { MeetingsPreview(.longNotes) }
    #Preview("All notes") { MeetingsPreview(.longNotes, showing: .notes) }
    #Preview("All guests") { MeetingsPreview(.manyGuests, showing: .guests) }
    #Preview("Creating the link") { MeetingsPreview(.creatingLink) }
    #Preview("Link failed") { MeetingsPreview(.linkFailed) }
    #Preview("No Meet link") { MeetingsPreview(.noLink) }
    #Preview("Cancelled") { MeetingsPreview(.cancelled) }
    #Preview("Confirm delete") { MeetingsPreview(.confirmDelete) }
    #Preview("Deleting") { MeetingsPreview(.deleting) }
    #Preview("Delete failed") { MeetingsPreview(.deleteFailed) }
    #Preview("Sign-in expired") { MeetingsPreview(.signedOut) }
    #Preview("Couldn't refresh") { MeetingsPreview(.refreshFailed) }
    #Preview("Empty") { MeetingsPreview(.empty) }
    #Preview("Copied") { MeetingsPreview(.copied) }
    #Preview("All-day event in two calendars") { MeetingsPreview(.allDay) }
    #Preview("All-day meeting in two calendars") { MeetingsPreview(.allDayMeeting) }
    #Preview("Meetings") { MeetingsPreview(.allDay, filter: .meetings) }
    #Preview("Other events") { MeetingsPreview(.allDay, filter: .otherEvents) }
    #Preview("Birthdays") { MeetingsPreview(.allDay, filter: .birthdays) }
    #Preview("No birthdays") { MeetingsPreview(.normal, filter: .birthdays) }
    #Preview("New meeting") { MeetingsPreview(.normal, draft: EventDraft()) }
    #Preview("New meeting, filled in") {
        var draft = EventDraft()
        draft.prompt = "Design sync tomorrow at 14"
        for guest in ["budi@example.com", "rani@example.com", "new.client@example.net"] { draft.addGuest(guest) }
        return MeetingsPreview(.normal, draft: draft)
    }
    #Preview("Time zones") {
        let jakarta = TimeZone(identifier: "Asia/Jakarta")!
        TimeZoneChoices(
            list: TimeZoneList(local: jakarta, selected: jakarta, recent: [], date: .now), selected: jakarta,
            offsetText: { EventDraft().timeZoneText(in: $0) }, pick: { _ in }, close: {}
        )
        .textFieldStyle(.plain)
        .padding(40)
    }
    #Preview("New meeting, problems") {
        var draft = EventDraft()
        draft.prompt = "Design sync 1 jan 2020 at 14"
        draft.guestText = "budi@example.com, maya@example"
        draft.addTypedGuests()
        return MeetingsPreview(.normal, draft: draft)
    }
#endif
