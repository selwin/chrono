import SwiftUI

/// The whole window, drawn from what `MeetingsView` loads, so previews can show every state.
struct MeetingsScreen: View {
    struct Actions {
        var create: () -> Void = {}
        /// Called when a meeting is chosen, because its details take the form's place.
        var closeForm: () -> Void = {}
        var reconnect: (Account) -> Void = { _ in }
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
    /// Samples can't create meetings, so nobody is emailed by accident.
    var isSample = false
    var actions = Actions()
    /// Shown instead of the selected meeting's details.
    var newMeetingForm: NewMeetingView?
    @State var selectedKey: String?
    @State var confirmingDelete: CalendarEvent?
    @State var copied: CopiedLink?
    /// Restarts the wait when the same link is copied again.
    @State private var copyCount = 0
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        let list = MeetingList(events, deletingKeys: deletingKeys, now: now, timeZone: timeZone)
        let selected = list.selection(keeping: selectedKey)
        HStack(alignment: .top, spacing: 16) {
            MeetingsSidebar(
                list: list,
                problem: SyncProblem(accounts: accounts, failedKeys: failedSyncKeys, now: now, timeZone: timeZone),
                now: now, deletingKeys: deletingKeys, copied: copied, isSample: isSample,
                isFormShown: newMeetingForm != nil, selectedKey: $selectedKey, copy: copy, actions: actions
            )
            .frame(width: 400)
            .padding(.vertical, 10)
            if let newMeetingForm {
                newMeetingForm.padding(.vertical, 16)
            } else if let selected {
                MeetingDetails(
                    event: selected, isDeleting: deletingKeys.contains(selected.key),
                    isCopied: copied == CopiedLink(key: selected.key, place: .details),
                    copy: { copy(selected, from: .details) },
                    delete: { confirmingDelete = selected }
                )
                // Otherwise a long guest list stays scrolled when another meeting is selected.
                .id(selected.key)
                .padding(.vertical, 16)
                .padding(.trailing, 16)
            }
        }
        .padding(.leading, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { lake }
        .ignoresSafeArea()
        .tint(.pine)
        // `preferredColorScheme` applies after the first draw, which leaves spinners white in dark mode.
        .environment(\.colorScheme, .light)
        // Kept, or the selection would move on by itself when Up next changes.
        .onChange(of: selected?.key, initial: true) { selectedKey = selected?.key }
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
