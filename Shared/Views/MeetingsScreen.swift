import SwiftUI

/// The whole window, drawn from what `MeetingsView` loads, so previews can show every state.
struct MeetingsScreen: View {
    struct Actions {
        var create: () -> Void = {}
        /// Called when a meeting is chosen, because its details take the form's place.
        var closeForm: () -> Void = {}
        var reconnect: (Account) -> Void = { _ in }
        var reply: (CalendarEvent, CalendarEvent.Guest.Response, ReplyScope) -> Void = { _, _, _ in }
        var dismissFailedReply: (CalendarEvent) -> Void = { _ in }
        var delete: (CalendarEvent) -> Void = { _ in }
        var dismissFailedDelete: () -> Void = {}
    }

    /// The copy icon that was just pressed. The same meeting can have one in each place.
    struct CopiedLink: Equatable {
        enum Place { case upNext, list, details }

        let key: String
        let place: Place
    }

    /// Soonest first.
    let events: [CalendarEvent]
    let accounts: [Account]
    let now: Date
    var deletingKeys: Set<String> = []
    var failedSyncKeys: Set<String> = []
    var failedDelete: MeetingsViewModel.FailedDelete?
    /// By `replyGroupKey`.
    var pendingReplies: [String: PendingReply] = [:]
    /// By the meeting's key.
    var failedReplies: [String: FailedReply] = [:]
    /// Samples can't create meetings, so nobody is emailed by accident.
    var isSample = false
    var actions = Actions()
    /// Shown instead of the selected meeting's details.
    var newMeetingForm: NewMeetingView?
    /// Makes the other section once it is opened, so it loads nothing before. Gets whether its list takes the arrow keys.
    var holidays: (Bool) -> AnyView = { _ in AnyView(EmptyView()) }
    /// Not saved, so chrono always opens on the events.
    @State var section = AppSection.events
    /// Not saved, so chrono always opens on every event.
    @State var filter = EventFilter.all
    @State var selectedKey: String?
    @State var confirmingDelete: CalendarEvent?
    @State var copied: CopiedLink?
    /// The card opened over the selected meeting's details.
    @State var expandedCard: ShowAll?
    /// Restarts the wait when the same link is copied again.
    @State private var copyCount = 0
    @FocusState private var sectionButtonsHaveFocus: Bool
    @Environment(\.timeZone) private var timeZone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let list = EventList(
            events, filter: filter, deletingKeys: deletingKeys, pendingReplies: pendingReplies, now: now,
            timeZone: timeZone)
        let selection = list.selection(keeping: selectedKey)
        let selected = selection?.event
        let isFormShown = newMeetingForm != nil
        // Reading the notes takes some work, and the form hides them.
        let notes = isFormShown ? nil : selected?.notes.flatMap(AttributedString.init(notes:))
        let pendingResponse = selected?.pendingResponse(in: pendingReplies)
        let guests = selected?.invitedGuests(pending: pendingResponse) ?? []
        let isExpanded =
            expandedCard?.staysOpen(
                selectedKey: selected?.key, isFormShown: isFormShown, hasNotes: notes != nil,
                hasGuests: !guests.isEmpty) == true
        HStack(alignment: .top, spacing: 16) {
            sidebarAndList {
                MeetingsList(
                    filter: $filter, list: list,
                    problem: SyncProblem(
                        accounts: accounts, failedKeys: failedSyncKeys, now: now, timeZone: timeZone),
                    now: now, deletingKeys: deletingKeys, pendingReplies: pendingReplies, copied: copied,
                    isSample: isSample, isFormShown: isFormShown, isShown: section == .events,
                    takesFocus: !sectionButtonsHaveFocus, selectedKey: selected?.key, onSelectMeeting: select,
                    copy: copy, actions: actions)
            }
            if let newMeetingForm {
                newMeetingForm.padding(.vertical, 16).modifier(ShownInEvents(section: section))
            } else if let selected {
                ZStack(alignment: .top) {
                    MeetingDetails(
                        event: selected, calendars: selection?.calendars ?? [], now: now, notes: notes,
                        guests: guests,
                        isDeleting: deletingKeys.contains(selected.key), pendingResponse: pendingResponse,
                        isReplyDisabled: pendingReplies[selected.replyGroupKey] != nil,
                        replyError: failedReplies[selected.key]?.reason,
                        isCopied: copied == CopiedLink(key: selected.key, place: .details),
                        copy: { copy(selected, from: .details) },
                        reply: { actions.reply(selected, $0, $1) },
                        dismissReplyError: { actions.dismissFailedReply(selected) },
                        delete: { confirmingDelete = selected },
                        showAll: { content in
                            withAnimation(.smooth(duration: 0.4)) {
                                expandedCard = ShowAll(meetingKey: selected.key, content: content)
                            }
                        }
                    )
                    // Otherwise the card stays scrolled, or asks again, when another meeting is selected.
                    .id(selected.key)
                    .padding(.vertical, 16)
                    // Hidden rather than removed, so it is still scrolled to the link when the other card closes.
                    .opacity(isExpanded ? 0 : 1)
                    // Gone before the other card settles, because its glass would show this text. Solid again as soon
                    // as that card starts to leave.
                    .animation(isExpanded ? .smooth(duration: 0.15).delay(0.12) : nil, value: isExpanded)
                    .disabled(isExpanded)
                    .accessibilityHidden(isExpanded)
                    if isExpanded, let expandedCard {
                        // Below the details, so it shows only once they are gone.
                        edgeBehindCard.zIndex(-1)
                        // Above them while closing too, when SwiftUI would otherwise put it below.
                        showAllCard(expandedCard.content, title: selected.title, notes: notes, guests: guests)
                            .zIndex(1)
                    }
                }
                .padding(.trailing, 16)
                .modifier(ShownInEvents(section: section))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: section)
        .padding(.leading, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { lake }
        .focusedSceneValue(\.createMeeting, newMeetingCommand)
        .ignoresSafeArea()
        .navigationTitle(section.title)
        .tint(.pine)
        // `preferredColorScheme` applies after the first draw, which leaves spinners white in dark mode.
        .environment(\.colorScheme, .light)
        // Kept, or the selection would move on by itself when Up next changes.
        .onChange(of: selected?.key, initial: true) { selectedKey = selected?.key }
        // Otherwise it would open again by itself, such as when the form closes.
        .onChange(of: isExpanded) { if !isExpanded { expandedCard = nil } }
        .task(id: copyCount) {
            guard copyCount > 0, (try? await Task.sleep(for: .seconds(1.6))) != nil else { return }
            copied = nil
        }
        .alert(
            "Delete “\(deleting?.title ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { confirmingDelete = nil } }),
            presenting: deleting
        ) { event in
            Button("Delete", role: .destructive) { actions.delete(event) }
            Button("Cancel", role: .cancel) {}
        } message: { event in
            Text(
                isSample
                    ? "This only removes the sample. Debug > Reset Sample Meetings brings it back."
                    : event.deletionText)
        }
        .alert(
            "Couldn’t delete “\(failedDelete?.title ?? "")”",
            isPresented: Binding(get: { failedDelete != nil }, set: { if !$0 { actions.dismissFailedDelete() } }),
            presenting: failedDelete
        ) { _ in
            if let failedEvent {
                Button("Try again") { actions.delete(failedEvent) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { failed in
            Text(failed.reason)
        }
        // An open alert keeps its buttons, so close it once "Try again" can't work.
        .onChange(of: failedEvent == nil) { _, isGone in
            if isGone { actions.dismissFailedDelete() }
        }
    }

    /// One panel, with the icons beside the list of the section.
    private func sidebarAndList(@ViewBuilder events: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 0) {
            SectionButtons(section: $section)
                .focused($sectionButtonsHaveFocus)
                // As far from the edge as from the Up next card, which has the same padding.
                .padding(.leading, 14)
                // Centers the first icon on the title.
                .padding(.top, 4)
            ZStack {
                events().modifier(ShownInEvents(section: section))
                if section == .holidays { holidays(!sectionButtonsHaveFocus).transition(.opacity) }
            }
            .frame(width: 392)
        }
        // The window buttons sit here.
        .padding(.top, 50)
        .panel(cornerRadius: 18)
        .padding(.vertical, 10)
    }

    /// What File > New Meeting does. The form belongs to Events, so that is shown first. Nil for samples.
    private var newMeetingCommand: (() -> Void)? {
        if isSample { return nil }
        return {
            section = .events
            actions.create()
        }
    }

    /// Always shows the meeting's details, even if it was already selected.
    private func select(_ event: CalendarEvent) {
        selectedKey = event.key
        expandedCard = nil
        actions.closeForm()
    }

    /// Slightly lower than the details card, so the edge behind it shows.
    private func showAllCard(
        _ content: ShowAll.Content, title: String, notes: AttributedString?, guests: [CalendarEvent.Guest]
    ) -> some View {
        Group {
            switch content {
            case .notes:
                ShowAllCard(meetingTitle: title, heading: "Notes", close: closeExpandedCard) {
                    if let notes { NotesText(notes: notes) }
                }
            case .guests:
                ShowAllCard(meetingTitle: title, heading: "Guests", count: guests.count, close: closeExpandedCard) {
                    GuestGrid(guests: guests)
                }
            }
        }
        .padding(.top, 28)
        .padding(.bottom, 16)
        // Otherwise the guests appear in their final place while the rest of the card slides up.
        .geometryGroup()
        .transition(reduceMotion ? .opacity : .offset(y: 50).combined(with: .opacity))
    }

    /// Suggests the details behind the card.
    private var edgeBehindCard: some View {
        Button(action: closeExpandedCard) {
            Color.clear.frame(height: 40).panel(cornerRadius: 18).opacity(0.8)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityHidden(true)
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .transition(.opacity)
    }

    private func closeExpandedCard() {
        withAnimation(.smooth(duration: 0.3)) { expandedCard = nil }
    }

    /// Nil once a sync removes or cancels the meeting, which closes the alert.
    private var deleting: CalendarEvent? {
        // Reading a removed meeting crashes, so check that first.
        guard let event = confirmingDelete, event.modelContext != nil, event.canDelete else { return nil }
        return event
    }

    /// The meeting to try again. Nil once it is removed or cancelled.
    private var failedEvent: CalendarEvent? { events.first { $0.key == failedDelete?.key && $0.canDelete } }

    /// Anchored to the right, so the sun and pier stay visible at every size.
    private var lake: some View {
        GeometryReader { proxy in
            Image(.lake).resizable().scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .trailing)
                .clipped()
        }
        .accessibilityHidden(true)
    }

    private func copy(_ event: CalendarEvent, from place: CopiedLink.Place) {
        guard let url = event.joinURL else { return }
        Clipboard.copy(url)
        copied = CopiedLink(key: event.key, place: place)
        copyCount += 1
        AccessibilityNotification.Announcement("Copied").post()
    }
}

/// Hides a part of Events behind the other section. Not removed, so that it stays as you left it.
private struct ShownInEvents: ViewModifier {
    let section: AppSection

    func body(content: Content) -> some View {
        let isShown = section == .events
        content
            .opacity(isShown ? 1 : 0)
            .disabled(!isShown)
            // Otherwise it would still scroll.
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

extension FocusedValues {
    private struct CreateMeetingKey: FocusedValueKey {
        typealias Value = () -> Void
    }

    /// Opens the form for a new meeting in the front window. Used by File > New Meeting.
    var createMeeting: (() -> Void)? {
        get { self[CreateMeetingKey.self] }
        set { self[CreateMeetingKey.self] = newValue }
    }
}
