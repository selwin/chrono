import SwiftUI

/// The floating card about the selected meeting.
struct MeetingDetails: View {
    let event: CalendarEvent
    /// The event's notes as text and links.
    let notes: AttributedString?
    /// Without the organizer.
    let guests: [CalendarEvent.Guest]
    let isDeleting: Bool
    let isCopied: Bool
    let copy: () -> Void
    let delete: () -> Void
    let showAll: (ShowAll.Content) -> Void
    /// Whether the notes have more lines than the card shows.
    @State private var areNotesCut = false
    @Environment(\.openURL) private var openURL
    @Environment(\.timeZone) private var timeZone
    nonisolated private static let notesLineLimit = 6

    var body: some View {
        // SwiftUI can redraw this after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        let attachments = event.attachmentsNotLinked(in: notes)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                summary.frame(maxWidth: .infinity, alignment: .leading)
                if !event.isCancelled { moreMenu.disabled(isDeleting) }
            }
            organizerAndLink.padding(.top, 16)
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
        .padding(.top, 24)
        .padding(.bottom, 18)
        .panel(cornerRadius: 20, whiteOpacity: (0.93, 0.86))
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
                    linkAndJoin(link)
                }
                VStack(alignment: .leading, spacing: 8) {
                    organizer
                    linkAndJoin(link)
                }
            }
        } else {
            organizer
        }
    }

    @ViewBuilder private var organizer: some View {
        if let email = event.organizer {
            Captioned("Organizer") { Text(email) }.accessibilityElement(children: .combine)
        }
    }

    private func linkAndJoin(_ link: String) -> some View {
        HStack(spacing: 8) {
            Captioned("Meeting link") {
                HStack(spacing: 1) {
                    if event.isCreatingLink {
                        ProgressView().controlSize(.small).padding(.trailing, 7)
                    }
                    // Links from other services can be longer than the card.
                    Text(link).lineLimit(1).truncationMode(.middle).help(link)
                    if event.joinURL != nil {
                        // Disabled rather than removed, or the link could change lines while deleting.
                        copyButton.disabled(isDeleting)
                    }
                }
            }
            Spacer(minLength: 0)
            Button("Join") {
                if let url = event.joinURL { Task { await MeetingLinkOpener().open(url) } }
            }
            .font(.body.weight(.medium))
            .buttonStyle(.tinted)
            .fixedSize()
            .disabled(event.joinURL == nil || isDeleting)
            .accessibilityLabel("Join \(event.title)")
        }
    }

    private var copyButton: some View {
        let label = "\(isCopied ? "Copied" : "Copy") link for \(event.title)"
        return Button(action: copy) {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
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
                        ShowAllLink(text: text) { showAll(.guests) }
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
                        ShowAllLink(text: "Show all notes") { showAll(.notes) }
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

/// Opens the card with everything that is cut here.
private struct ShowAllLink: View {
    let text: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(text).font(.callout.weight(.medium)).underline(isHovered).foregroundStyle(.pine)
                .frame(height: 28)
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

/// A guest's reply as an icon, then their address.
private struct GuestRow: View {
    let guest: CalendarEvent.Guest

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: guest.response.systemImageName)
                .font(.system(size: 14))
                // Only a yes stands out.
                .foregroundStyle(guest.response == .accepted ? .pine : .secondaryInk)
                .frame(width: 16)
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
