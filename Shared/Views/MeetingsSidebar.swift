import SwiftUI

/// The floating panel on the left, with Up next and every meeting.
struct MeetingsSidebar: View {
    let list: MeetingList
    let problem: SyncProblem?
    let now: Date
    let deletingKeys: Set<String>
    let pendingReplies: [String: PendingReply]
    let copied: MeetingsScreen.CopiedLink?
    let isSample: Bool
    let isFormShown: Bool
    let selectedKey: String?
    /// Also called for the meeting that is already selected.
    let onSelectMeeting: (CalendarEvent) -> Void
    let copy: (CalendarEvent, MeetingsScreen.CopiedLink.Place) -> Void
    let actions: MeetingsScreen.Actions
    /// Changes when Up next is clicked or an arrow key is pressed, to bring the selected row into view.
    @State private var revealCount = 0
    @FocusState private var isListFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            titleRow
            if let event = list.upNext {
                UpNextCard(
                    event: event, now: now, isCopied: copied == .init(key: event.key, place: .upNext),
                    copy: { copy(event, .upNext) },
                    select: {
                        select(event)
                        revealCount += 1
                    }
                )
                .padding(.horizontal, 14)
                .padding(.top, 19)
            }
            if list.events.isEmpty {
                emptyState
            } else {
                meetings
            }
            if let problem { footer(problem) }
        }
        // The window buttons sit here.
        .padding(.top, 48)
        .frame(maxHeight: .infinity, alignment: .top)
        .panel(cornerRadius: 18, whiteOpacity: (0.84, 0.7))
    }

    private var titleRow: some View {
        HStack {
            Text("Meetings").font(.title2.bold()).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: actions.create) {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                    Text("New")
                    Text("⌘N").fontWeight(.regular).opacity(0.75)
                }
                .font(.body.weight(.medium))
            }
            .buttonStyle(.tinted)
            .keyboardShortcut("n")
            .disabled(isSample)
            .accessibilityLabel("New meeting")
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .padding(.top, 7)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text("No meetings").font(.title3.weight(.semibold)).foregroundStyle(.ink)
            Text("Online meetings from your\nGoogle calendars appear here.")
                .font(.body).foregroundStyle(.heading).multilineTextAlignment(.center)
        }
        .padding(.top, 196)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var meetings: some View {
        DayList(
            list: list, now: now, deletingKeys: deletingKeys, pendingReplies: pendingReplies,
            copiedKey: copied?.place == .list ? copied?.key : nil,
            // The form is shown instead of the selected meeting.
            selectedKey: isFormShown ? nil : selectedKey,
            revealCount: revealCount, copy: { copy($0, .list) }, select: select
        )
        .background {
            // Takes the arrow keys. The selected row shows where they are, so this needs no focus ring.
            // It is behind the list because hiding the ring on the list also hides it on the list's buttons.
            Color.clear.focusable().focused($isListFocused).focusEffectDisabled().accessibilityHidden(true)
        }
        // Not while the form is open, or a list that appears after the first sync would interrupt typing.
        .onChange(of: isFormShown, initial: true) { if !isFormShown { isListFocused = true } }
        .onMoveCommand { direction in
            switch direction {
            case .up: moveSelection(by: -1)
            case .down: moveSelection(by: 1)
            default: break
            }
        }
    }

    private func moveSelection(by offset: Int) {
        guard let event = list.selection(movedBy: offset, from: selectedKey) else { return }
        select(event)
        revealCount += 1
    }

    private func select(_ event: CalendarEvent) {
        onSelectMeeting(event)
        isListFocused = true
    }

    private func footer(_ problem: SyncProblem) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(problem.title).font(.body.weight(.medium)).foregroundStyle(.ink)
                if let text = problem.lastLoadedText {
                    Text(text).font(.subheadline).foregroundStyle(.heading)
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer()
            if let account = problem.signedOutAccount {
                Button("Reconnect") { actions.reconnect(account) }
                    .font(.body.weight(.medium))
                    .buttonStyle(.tinted)
                    .disabled(isSample)
                    .accessibilityLabel("Reconnect \(account.email)")
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .padding(.top, 12)
        .padding(.bottom, 18)
    }
}

/// Looks the same whichever meeting is selected.
private struct UpNextCard: View {
    let event: CalendarEvent
    let now: Date
    let isCopied: Bool
    let copy: () -> Void
    let select: () -> Void
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        // SwiftUI can redraw this after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        HStack(spacing: 0) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.upNextText(at: now, in: timeZone)).font(.callout).foregroundStyle(.secondaryInk)
                    Text(event.title).font(.title2.bold())
                    Text(event.timeRangeText(in: timeZone) ?? "").font(.body.weight(.semibold))
                }
                .foregroundStyle(.ink)
                .lineLimit(1)
                .padding(.leading, 18)
                .padding(.trailing, 12)
                // Fills the card, so clicking anywhere but the icons selects the meeting.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let url = event.joinURL {
                LinkIcons(
                    title: event.title, url: url, isCopied: isCopied, iconSize: 16, width: 39, copy: copy)
            }
        }
        .padding(.trailing, 10)
        .frame(height: 90)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.78))
                .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
        }
    }
}

/// Opens at today. Earlier days are above it.
private struct DayList: View {
    let list: MeetingList
    let now: Date
    let deletingKeys: Set<String>
    let pendingReplies: [String: PendingReply]
    let copiedKey: String?
    let selectedKey: String?
    let revealCount: Int
    let copy: (CalendarEvent) -> Void
    let select: (CalendarEvent) -> Void

    /// The list returns to today when this changes.
    private struct Opening: Hashable {
        let hasPastDays: Bool
        let firstDay: Date?
    }

    var body: some View {
        let opening = Opening(hasPastDays: !list.pastDays.isEmpty, firstDay: list.currentDays.first?.id)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(list.pastDays, content: section)
                    ZStack(alignment: .top) {
                        // At least as tall as the list, so today can reach the top.
                        if opening.hasPastDays { Color.clear.containerRelativeFrame(.vertical) }
                        VStack(spacing: 0) { ForEach(list.currentDays, content: section) }
                    }
                    .id(opening)
                }
                .padding(.horizontal, 10)
            }
            .onChange(of: opening, initial: true) { proxy.scrollTo(opening, anchor: .top) }
            .onChange(of: revealCount) {
                if let selectedKey { proxy.scrollTo(selectedKey) }
            }
        }
    }

    private func section(_ day: MeetingList.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(day.heading).font(.callout.weight(.semibold)).foregroundStyle(.heading)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 10)
                .padding(.top, 22)
                .padding(.bottom, 4)
            ForEach(day.events) { event in
                MeetingRow(
                    event: event, now: now, isSelected: event.key == selectedKey,
                    pendingResponse: event.pendingResponse(in: pendingReplies),
                    isDeleting: deletingKeys.contains(event.key), isCopied: event.key == copiedKey,
                    copy: { copy(event) }, select: { select(event) }
                )
                .id(event.key)
            }
        }
    }
}

private struct MeetingRow: View {
    let event: CalendarEvent
    let now: Date
    let isSelected: Bool
    let pendingResponse: CalendarEvent.Guest.Response?
    let isDeleting: Bool
    let isCopied: Bool
    let copy: () -> Void
    let select: () -> Void
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        // SwiftUI can redraw this row after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        HStack(spacing: 0) {
            Button(action: select) {
                HStack(spacing: 8) {
                    Text(event.start?.timeText(in: timeZone) ?? "").monospacedDigit()
                        .frame(width: 44, alignment: .leading)
                    Text(event.title).strikethrough(event.isCancelled)
                    Spacer(minLength: 0)
                    detail
                }
                .font(.body)
                .foregroundStyle(event.isCancelled || isDeclined || isDeleting ? .secondaryInk : .ink)
                .lineLimit(1)
                .padding(.leading, 10)
                .padding(.trailing, hasTrailingIcons ? 7 : 12)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if hasTrailingIcons { trailingIcons }
        }
        .frame(height: 34)
        .background(isSelected ? .selectedRow : .clear, in: .rect(cornerRadius: 8, style: .continuous))
    }

    private var isDeclined: Bool { event.isDeclined(pending: pendingResponse) }

    private var hasTrailingIcons: Bool {
        !isDeleting && !isDeclined && (event.isCreatingLink || event.joinURL != nil)
    }

    /// What the row says after its title.
    @ViewBuilder private var detail: some View {
        Group {
            if isDeleting {
                Text("Deleting…")
            } else if event.isCancelled {
                Text("Cancelled")
            } else if isDeclined {
                Text("Declined")
            } else if isCopied {
                Text("Copied")
            } else if event.needsReply(at: now, pending: pendingResponse) {
                Text("Reply").fontWeight(.semibold).foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .frame(height: 18)
                    .background(.pine, in: .capsule)
                    .accessibilityLabel("needs your reply")
            } else if let count = event.replyCount(pending: pendingResponse) {
                Text("\(count.accepted)/\(count.total)")
                    .accessibilityLabel("\(count.accepted) of \(count.total) accepted")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondaryInk)
        .layoutPriority(1)
    }

    @ViewBuilder private var trailingIcons: some View {
        if event.isCreatingLink {
            ProgressView().controlSize(.small).frame(width: 40).accessibilityLabel("Creating link")
        } else if let url = event.joinURL {
            LinkIcons(title: event.title, url: url, isCopied: isCopied, iconSize: 13, width: 31, copy: copy)
                .padding(.trailing, 5)
        }
    }
}
