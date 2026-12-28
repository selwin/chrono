import SwiftData
import SwiftUI

struct MeetingsView: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    let viewModel: MeetingsViewModel
    let newMeeting: NewMeetingViewModel
    let calendarSync: CalendarSyncService
    /// The real data, even while the list shows samples.
    let container: ModelContainer
    /// Samples can't create meetings, so nobody is emailed by accident.
    var isSample = false
    /// Each platform supplies its own.
    let copy: (URL) -> Void
    @Environment(\.modelContext) private var context
    @Query(CalendarEvent.bySoonest) private var events: [CalendarEvent]
    @State private var showsNewMeeting = false
    @State private var showsAccounts = false
    @State private var deleting: CalendarEvent?

    /// Nil once a sync removes the meeting, which closes the dialog.
    private var confirmingDelete: CalendarEvent? { deleting?.modelContext == nil ? nil : deleting }

    var body: some View {
        NavigationStack {
            // Old meetings leave the list on time, even when no sync redraws it.
            TimelineView(.everyMinute) { timeline in
                meetingList(at: timeline.date)
            }
            .navigationTitle("Meetings")
            .navigationSubtitle(isSample ? "Sample data" : "")
            .toolbar {
                Button("New Meeting", systemImage: "plus") { showsNewMeeting = true }
                    .keyboardShortcut("n")
                    .disabled(isSample)
                Button("Accounts", systemImage: "person.crop.circle") { showsAccounts = true }
            }
        }
        .task {
            guard !isSample else { return }
            await calendarSync.syncAccounts()
            // Afterwards, because the sync can bring some of the links.
            await newMeeting.checkPendingLinks()
        }
        // Separate, because checking links can take longer than the interval.
        .task {
            guard !isSample else { return }
            await calendarSync.syncRepeatedly()
        }
        .sheet(isPresented: $showsNewMeeting) {
            NewMeetingView(viewModel: newMeeting, addressBook: addressBook).modelContainer(container)
        }
        .sheet(isPresented: $showsAccounts) {
            AccountsSheet(auth: auth, addressBook: addressBook).modelContainer(container)
        }
        .confirmationDialog(
            "Delete “\(confirmingDelete?.title ?? "")”?",
            isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { deleting = nil } }),
            presenting: confirmingDelete
        ) { event in
            Button(isSample ? "Delete Sample" : "Delete Meeting", role: .destructive) { delete(event) }
        } message: { event in
            Text(deletionText(for: event))
        }
        .alert(
            "Couldn't delete the meeting",
            isPresented: Binding(get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.dismissError() } })
        ) {
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private func meetingList(at now: Date) -> some View {
        // A redraw can come after SwiftData removes an event, and reading it then crashes.
        let listed = events.filter { $0.modelContext != nil && $0.isListed(at: now) }
        return List(listed) { event in
            MeetingRow(
                event: event, deletingKeys: viewModel.deletingKeys, isSample: isSample, copy: copy,
                reconnect: reconnect
            ) { deleting = event }
        }
        .overlay {
            if listed.isEmpty {
                ContentUnavailableView(
                    "No meetings", systemImage: "calendar",
                    description: Text("Meetings you create in chrono appear here."))
            }
        }
    }

    /// Opens Accounts, which shows the sign-in's progress, Cancel and any error.
    private func reconnect(_ account: Account) {
        showsAccounts = true
        Task { await auth.connect(reconnecting: account) }
    }

    private func delete(_ event: CalendarEvent) {
        if isSample {
            context.delete(event)
            try? context.saveOrRollBack()
        } else {
            Task { await viewModel.delete(event) }
        }
    }

    private func deletionText(for event: CalendarEvent) -> String {
        if isSample { return "This only removes the sample. Debug > Reset Sample Meetings brings it back." }
        return event.guests.isEmpty
            ? "This removes it from Google Calendar. chrono can’t undo it."
            : "This removes it from Google Calendar and emails the guests a cancellation. chrono can’t undo it."
    }
}

private struct AccountsSheet: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AccountsView(auth: auth, addressBook: addressBook)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 420, minHeight: 320)
    }
}

private struct MeetingRow: View {
    let event: CalendarEvent
    let deletingKeys: Set<String>
    /// A sample account has no sign-in to renew.
    let isSample: Bool
    let copy: (URL) -> Void
    let reconnect: (Account) -> Void
    let delete: () -> Void
    @Environment(\.openURL) private var openURL
    /// Set for two seconds after a copy.
    @State private var lastCopiedAt: Date?

    private var isCancelled: Bool { event.state == .cancelled }
    private var isDeleting: Bool { deletingKeys.contains(event.key) }

    var body: some View {
        // SwiftUI can redraw this row after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.headline).strikethrough(isCancelled)
                if let start = event.start, let end = event.end {
                    Text(timesText(from: start, to: end))
                }
                ForEach(event.guests, id: \.email) { guest in
                    Label("\(guest.email), \(guest.response.text)", systemImage: guest.response.symbol)
                }
                .foregroundStyle(.secondary)
                Text(isDeleting ? "Deleting…" : event.meetingStateText)
                    .foregroundStyle(isCancelled || event.meetState == .failed ? .orange : .secondary)
                if let account = event.account, account.state != .connected {
                    HStack {
                        if let lastLoadedText = event.lastLoadedText {
                            Label(lastLoadedText, systemImage: "exclamationmark.arrow.circlepath")
                                .foregroundStyle(.orange)
                        }
                        if account.state == .needsReconnect {
                            Button("Reconnect") { reconnect(account) }
                                .disabled(isSample)
                                .accessibilityLabel("Reconnect \(account.email)")
                        }
                    }
                }
                if let email = event.account?.email {
                    Text("From \(email)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            Spacer()
            actions.disabled(isDeleting)
        }
        .padding(.vertical, 6)
    }

    /// Names the end's day only when it differs from the start's.
    private func timesText(from start: Date, to end: Date) -> String {
        let startDay = start.formatted(date: .complete, time: .omitted)
        let endDay = end.formatted(date: .complete, time: .omitted)
        return "\(startDay), \(start.timeText()) – \(endDay == startDay ? "" : endDay + ", ")\(end.timeText())"
    }

    @ViewBuilder private var actions: some View {
        if !isCancelled, let meetURL = event.meetURL {
            Button(lastCopiedAt == nil ? "Copy Link" : "Copied") {
                copy(meetURL)
                lastCopiedAt = .now
            }
            .accessibilityLabel(lastCopiedAt == nil ? "Copy link to \(event.title)" : "Copied link to \(event.title)")
            .task(id: lastCopiedAt) {
                guard lastCopiedAt != nil else { return }
                // Copying again cancels this wait and starts a new one.
                guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                lastCopiedAt = nil
            }
            Button("Join") { openURL(meetURL) }
                .accessibilityLabel("Join \(event.title)")
        }
        Menu("More") {
            if let calendarURL = event.calendarURL {
                Button("Open in Google Calendar", systemImage: "calendar") { openURL(calendarURL) }
            }
            if !isCancelled {
                Button("Delete…", systemImage: "trash", role: .destructive, action: delete)
            }
        }
        .fixedSize()
        .accessibilityLabel("More for \(event.title)")
    }
}

extension CalendarEvent {
    /// The Meet link's progress, unless the meeting is cancelled.
    var meetingStateText: String {
        if state == .cancelled { return "Cancelled" }
        return switch meetState {
        case .pending: "Creating link…"
        case .ready: meetURL.map { "\($0.host() ?? "")\($0.path())" } ?? "No Meet link"
        case .failed: "Google couldn't create a Meet link"
        case nil: "No Meet link"
        }
    }

    /// Shows the last successful load when the account has an error.
    var lastLoadedText: String? {
        guard let account, account.state != .connected, let loadedAt = account.eventsLoadedAt else { return nil }
        let isToday = Calendar.current.isDateInToday(loadedAt)
        let day = isToday ? "" : loadedAt.formatted(date: .abbreviated, time: .omitted) + ", "
        return "Last loaded \(day)\(loadedAt.timeText())"
    }
}

extension CalendarEvent.Guest.Response {
    fileprivate var text: String {
        switch self {
        case .needsAction: "no reply yet"
        case .accepted: "accepted"
        case .declined: "declined"
        case .tentative: "maybe"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .needsAction: "circle.dashed"
        case .accepted: "checkmark.circle"
        case .declined: "xmark.circle"
        case .tentative: "questionmark.circle"
        }
    }
}
