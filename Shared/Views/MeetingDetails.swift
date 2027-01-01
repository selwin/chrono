import SwiftUI

/// The floating card about the selected meeting.
struct MeetingDetails: View {
    let event: CalendarEvent
    /// The address of each account that has it.
    let calendars: [String]
    let now: Date
    /// The event's notes as text and links.
    let notes: AttributedString?
    /// Without the organizer.
    let guests: [CalendarEvent.Guest]
    let isDeleting: Bool
    /// Your answer until Google confirms it.
    let pendingResponse: CalendarEvent.Guest.Response?
    let isReplyDisabled: Bool
    let replyError: String?
    let isCopied: Bool
    let copy: () -> Void
    let reply: (CalendarEvent.Guest.Response, ReplyScope) -> Void
    let dismissReplyError: () -> Void
    let delete: () -> Void
    let showAll: (ShowAll.Content) -> Void
    /// Whether the pencil brought back the buttons.
    @State var isChangingAnswer = false
    /// The answer to a repeating meeting, while the alert asks which meetings it is for.
    @State var unscopedAnswer: CalendarEvent.Guest.Response?
    /// Whether the notes have more lines than the card shows.
    @State private var areNotesCut = false
    @Environment(\.openURL) private var openURL
    @Environment(\.timeZone) private var timeZone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    nonisolated private static let notesLineLimit = 6
    private static let cornerRadius: CGFloat = 20

    var body: some View {
        // SwiftUI can redraw this after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        let attachments = event.attachmentsNotLinked(in: notes)
        let response = event.changeableResponse(at: now, in: timeZone, pending: pendingResponse)
        let isUnanswered = response == .needsAction
        return VStack(alignment: .leading, spacing: 0) {
            if isUnanswered {
                Text(event.organizer.map { "\($0) invited you" } ?? "You’re invited")
                    .font(.callout).foregroundStyle(.secondaryInk).lineLimit(1).truncationMode(.middle)
                    .padding(.bottom, 2)
                    // Gone before the title moves over it.
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(invitedYouFade)))
            }
            HStack(alignment: .top, spacing: 14) {
                summary.frame(maxWidth: .infinity, alignment: .leading)
                if !event.isCancelled { moreMenu.disabled(isDeleting) }
            }
            if let response, let address = event.selfAttendeeEmail {
                ReplyRow(
                    address: address, response: response, isAsking: isUnanswered || isChangingAnswer,
                    isDisabled: isReplyDisabled, answer: answer, change: { isChangingAnswer = true }
                )
                .background { if isChangingAnswer { closeWithEscape } }
                .padding(.top, 16)
                if let replyError {
                    Text(replyError).font(.callout).foregroundStyle(.problemText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
            }
            organizerAndLink.padding(.top, 16)
            if isMeeting, calendars.count > 1 { calendarList.padding(.top, 12) }
            if !guests.isEmpty || !attachments.isEmpty || notes != nil {
                let lists = lists(attachments: attachments)
                // Scrolls only when the window is too short for all of it.
                ViewThatFits(in: .vertical) {
                    lists
                    ScrollView { lists }
                        // macOS extends a scroll view this near the title bar to the top of the window, so without
                        // clipping its content scrolls out of the card.
                        .clipped()
                }
                .padding(.top, 12)
                // Gets the height that the rest of the card leaves. Last, because padding would hide it.
                .layoutPriority(-1)
            }
            if event.isCancelled { cancelledRow.padding(.top, 18) }
            if isDeleting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Deleting…").font(.body).foregroundStyle(.heading)
                }
                .accessibilityElement(children: .combine)
                .padding(.top, 18)
            }
        }
        .padding(.horizontal, 24)
        // The picture has faded out before the text starts.
        .padding(.top, isUnanswered ? InvitationPictureView.height + 12 : 24)
        .padding(.bottom, 18)
        .background(alignment: .top) {
            if isUnanswered {
                InvitationPictureView(picture: event.invitationPicture, cornerRadius: Self.cornerRadius)
            }
        }
        .panel(cornerRadius: Self.cornerRadius)
        // Folds the picture away once your answer is in place.
        .animation(
            reduceMotion ? nil : .smooth(duration: 0.35).delay(isUnanswered ? 0 : ReplyRow.answerDuration),
            value: isUnanswered
        )
        .alert(
            unscopedAnswer?.scopeQuestion ?? "",
            isPresented: Binding(get: { unscopedAnswer != nil }, set: { if !$0 { unscopedAnswer = nil } }),
            presenting: unscopedAnswer
        ) { response in
            Button("Only this event") { submit(response, for: .thisMeeting) }
            Button("Every event") { submit(response, for: .everyMeeting) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("“\(event.title)” is a repeating event.")
        }
    }

    private var invitedYouFade: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.15).delay(ReplyRow.answerDuration - 0.1)
    }

    private func answer(_ response: CalendarEvent.Guest.Response) {
        if response == event.ownResponse {
            closeQuestion()
        } else if event.recurringEventID != nil {
            unscopedAnswer = response
        } else {
            submit(response, for: .thisMeeting)
        }
    }

    private func submit(_ response: CalendarEvent.Guest.Response, for scope: ReplyScope) {
        isChangingAnswer = false
        reply(response, scope)
        AccessibilityNotification.Announcement(response.label).post()
    }

    private func closeQuestion() {
        isChangingAnswer = false
        dismissReplyError()
    }

    /// Invisible, because only the keyboard needs it. Choosing the same answer closes the question too.
    private var closeWithEscape: some View {
        Button("Cancel", action: closeQuestion)
            .keyboardShortcut(.cancelAction)
            .focusable(false)
            .opacity(0)
            .accessibilityHidden(true)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(event.title).font(.title.bold()).strikethrough(event.isCancelled)
                .foregroundStyle(event.isCancelled ? .secondaryInk : .ink)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if let times = event.timeRangeText(in: timeZone) {
                    Text(times).monospacedDigit().fixedSize()
                }
                if let day = event.dayText(in: timeZone) {
                    Text(day)
                }
            }
            .font(.title3)
        }
        .foregroundStyle(.ink)
        .textSelection(.enabled)
    }

    private var moreMenu: some View {
        Menu {
            Group {
                if let calendarURL = event.calendarURL {
                    Button("Open in Google Calendar", systemImage: "arrow.up.right") { openURL(calendarURL) }
                }
                if event.canDelete {
                    Button("Delete…", systemImage: "trash", role: .destructive, action: delete)
                }
            }
            // Mac menus hide icons by default.
            .labelStyle(.titleAndIcon)
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.medium)).frame(width: 36)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(TintedButtonStyle(padding: 0))
        .fixedSize()
        .accessibilityLabel("More for \(event.title)")
        .help("More")
    }

    @ViewBuilder private var organizerAndLink: some View {
        if let link = event.linkText {
            // The link goes below the organizer when they don't fit side by side.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) {
                    organizer
                    meetingLink(link)
                }
                VStack(alignment: .leading, spacing: 8) {
                    organizer
                    meetingLink(link)
                }
            }
        } else {
            organizer
        }
    }

    private var isMeeting: Bool { event.kind ?? .meeting == .meeting }

    /// Nobody organizes a birthday or an appointment, so those show whose calendar they are in instead.
    @ViewBuilder private var organizer: some View {
        if !isMeeting {
            calendarList
        } else if let email = event.organizer {
            Captioned("Organizer") { Text(email) }.accessibilityElement(children: .combine)
        }
    }

    private var calendarList: some View {
        Captioned(calendars.count > 1 ? "Calendars" : "Calendar") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(calendars, id: \.self) { email in
                    Text(email).lineLimit(1).truncationMode(.middle).frame(minHeight: 20)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func meetingLink(_ link: String) -> some View {
        Captioned("Meeting link") {
            HStack(spacing: 1) {
                if event.isCreatingLink {
                    ProgressView().controlSize(.small).padding(.trailing, 7)
                }
                Group {
                    if let url = event.joinURL {
                        LinkButton(text: link, font: .body.weight(.semibold), height: 20) {
                            Task { await MeetingLinkOpener().open(url) }
                        }
                        .accessibilityLabel("Join \(event.title)")
                        .accessibilityAddTraits(.isLink)
                        .accessibilityRemoveTraits(.isButton)
                    } else {
                        Text(link)
                    }
                }
                // Links from other services can be longer than the card.
                .lineLimit(1).truncationMode(.middle).help(link)
                if event.joinURL != nil { copyButton }
            }
            // Disabled rather than removed, or the link could change lines while deleting.
            .disabled(isDeleting)
        }
    }

    private var copyButton: some View {
        let label = "\(isCopied ? "Copied" : "Copy") link for \(event.title)"
        return Button(action: copy) {
            // Drawn at their own size of 16 pt, which keeps their lines sharp.
            Image(isCopied ? .check : .copy)
                .foregroundStyle(.pine)
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Keeps the click area without making the line taller than the organizer's.
        .padding(.vertical, -4)
        .accessibilityLabel(label)
        .help(label)
    }

    /// Attachments come before the notes, so they stay close to the top.
    private func lists(attachments: [CalendarEvent.Attachment]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !guests.isEmpty {
                Captioned("Guests") {
                    GuestGrid(guests: ShowAll.shownGuests(of: guests))
                        // The rows are taller than a line of text, which would leave a larger gap below the caption.
                        .padding(.top, -1)
                    if let text = ShowAll.guestsLinkText(total: guests.count) {
                        LinkButton(text: text) { showAll(.guests) }
                    }
                }
            }
            if !attachments.isEmpty {
                Captioned("Attachments") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(attachments, id: \.self) { file in
                            Link(destination: file.url) {
                                Label(file.title, systemImage: "paperclip").lineLimit(1).truncationMode(.middle)
                                    .contentShape(.rect)
                            }
                            .foregroundStyle(.pine)
                            .frame(minHeight: 24)
                            .help(file.title)
                        }
                    }
                    // For the same gap as above the guests.
                    .padding(.top, -2)
                }
            }
            if let notes {
                Captioned("Notes") {
                    NotesText(notes: notes, lineLimit: Self.notesLineLimit)
                        .onGeometryChange(for: Bool.self) {
                            NotesText.isCut(notes, width: $0.size.width, lineLimit: Self.notesLineLimit)
                        } action: {
                            areNotesCut = $0
                        }
                        // The space above a single line in the height of a captioned value.
                        .padding(.top, 2)
                    if areNotesCut {
                        LinkButton(text: "Show all notes") { showAll(.notes) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cancelledRow: some View {
        HStack {
            Text("Cancelled").foregroundStyle(.ink)
            Spacer()
            if let calendarURL = event.calendarURL {
                Button("Google Calendar", systemImage: "arrow.up.right") { openURL(calendarURL) }
                    .buttonStyle(.tinted)
                    .accessibilityLabel("Open in Google Calendar")
            }
        }
        .font(.body.weight(.medium))
        .frame(height: 28)
    }
}

/// A small caption above its value.
private struct Captioned<Content: View>: View {
    let caption: String
    let content: Content

    init(_ caption: String, @ViewBuilder content: () -> Content) {
        self.caption = caption
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption).font(.subheadline).foregroundStyle(.secondaryInk)
            content.font(.body).foregroundStyle(.ink).frame(minHeight: 20)
        }
    }
}

/// A button that looks like a link.
struct LinkButton: View {
    let text: String
    var font = Font.callout.weight(.medium)
    var height: CGFloat = 28
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(text).font(font).underline(isHovered).foregroundStyle(.pine)
                .frame(height: height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
    }
}

/// Two columns, filled from left to right, then down.
struct GuestGrid: View {
    let guests: [CalendarEvent.Guest]

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 20, alignment: .leading), count: 2), spacing: 0
        ) {
            ForEach(guests, id: \.email) { GuestRow(guest: $0) }
        }
    }
}

struct ResponseIcon: View {
    let response: CalendarEvent.Guest.Response

    var body: some View {
        Image(systemName: response.systemImageName)
            .font(.system(size: 14))
            // Only a yes stands out.
            .foregroundStyle(response == .accepted ? .pine : .secondaryInk)
            .frame(width: 16)
    }
}

/// A guest's reply as an icon, then their address.
private struct GuestRow: View {
    let guest: CalendarEvent.Guest

    var body: some View {
        HStack(spacing: 5) {
            ResponseIcon(response: guest.response)
                // Otherwise your new answer shows only once the picture has folded away.
                .transaction { $0.animation = nil }
                // Otherwise a new icon appears in its final place while the card changes height.
                .geometryGroup()
                .accessibilityLabel(guest.response.statusLabel)
                .help(guest.response.statusLabel)
            Text(guest.email).lineLimit(1).truncationMode(.middle).help(guest.email)
                // Centered on the icon, the text looks too low.
                .offset(y: -1)
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
    }
}
