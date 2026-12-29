import SwiftUI

/// The floating card about the selected meeting.
struct MeetingDetails: View {
    let event: CalendarEvent
    let isDeleting: Bool
    let isCopied: Bool
    let copy: () -> Void
    let delete: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        // SwiftUI can redraw this after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 20) {
                summary.frame(maxWidth: .infinity, alignment: .leading)
                people.frame(width: 268)
            }
            if event.isCancelled {
                cancelledRow
            } else {
                buttons.disabled(isDeleting)
            }
            if isDeleting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Deleting…").font(.body).foregroundStyle(.heading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .panel(cornerRadius: 20, whiteOpacity: (0.93, 0.86))
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(event.title).font(.title.bold()).strikethrough(event.isCancelled)
                .foregroundStyle(event.isCancelled ? .secondaryInk : .ink)
                .accessibilityAddTraits(.isHeader)
            if let times = event.timeRangeText(in: timeZone) {
                Text(times).font(.title3.weight(.semibold))
            }
            if let day = event.dayText(in: timeZone) {
                Text(day).font(.body)
            }
        }
        .foregroundStyle(.ink)
        .textSelection(.enabled)
    }

    private var people: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Scrolls only when the window is too short for everyone.
            ViewThatFits(in: .vertical) {
                guestRows
                // macOS extends a scroll view this near the title bar to the top of the window, so without clipping
                // the guests scroll out of the card.
                ScrollView { guestRows }.clipped()
            }
            if let link = event.linkText {
                DetailRow {
                    if event.isCreatingLink {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "video")
                    }
                } text: {
                    Text(link)
                }
            }
        }
        .font(.body)
        .foregroundStyle(.ink)
    }

    private var guestRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let email = event.organizer {
                DetailRow {
                    Image(systemName: "person.crop.circle.fill")
                } text: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(email).help(email)
                        Text("Organizer").font(.subheadline).foregroundStyle(.secondaryInk)
                    }
                }
                .padding(.bottom, 6)
            }
            ForEach(event.invitedGuests, id: \.email) { guest in
                DetailRow {
                    Image(systemName: "person.crop.circle")
                } text: {
                    Text(guest.email).help(guest.email)
                    if let response = guest.response.text {
                        Spacer(minLength: 0)
                        Text(response).foregroundStyle(.secondaryInk).fixedSize()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Group {
                Button {
                    if let url = event.joinURL { Task { await MeetingLinkOpener().open(url) } }
                } label: {
                    Label("Join", systemImage: "video")
                }
                Button(action: copy) {
                    // Both are laid out, so the button keeps its width.
                    ZStack {
                        Label("Copy link", systemImage: "link").opacity(isCopied ? 0 : 1)
                        Label("Copied", systemImage: "checkmark").opacity(isCopied ? 1 : 0)
                    }
                }
                .accessibilityLabel(isCopied ? "Copied" : "Copy link")
            }
            .disabled(event.joinURL == nil)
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
                Image(systemName: "ellipsis").frame(width: 46)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(TintedButtonStyle(height: 38, cornerRadius: 10, padding: 0))
            .fixedSize()
            .accessibilityLabel("More for \(event.title)")
        }
        .font(.body.weight(.medium))
        .buttonStyle(.tintedLarge)
    }

    private var cancelledRow: some View {
        HStack {
            Text("Cancelled").foregroundStyle(.ink)
            Spacer()
            if let calendarURL = event.calendarURL {
                Button("Google Calendar", systemImage: "arrow.up.right") { openURL(calendarURL) }
                    .buttonStyle(.tintedLarge)
                    .accessibilityLabel("Open in Google Calendar")
            }
        }
        .font(.body.weight(.medium))
        .frame(height: 38)
    }
}

/// An icon and its text, on a line at least 32 points high.
private struct DetailRow<Icon: View, Content: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let text: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 13) {
            icon.foregroundStyle(.secondaryInk).frame(width: 18).accessibilityHidden(true)
            text.lineLimit(1).truncationMode(.middle)
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }
}
