import SwiftData
import SwiftUI

struct MeetingsView: View {
    let auth: GoogleAuth
    let newMeeting: NewMeetingViewModel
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
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List(events) { event in
                // Real meetings can't be deleted yet: removing the row alone wouldn't cancel anything.
                MeetingRow(event: event, copy: copy, delete: isSample ? { deleting = event } : nil)
            }
            .overlay {
                if events.isEmpty {
                    ContentUnavailableView(
                        "No meetings", systemImage: "calendar",
                        description: Text("Meetings you create in chrono appear here."))
                }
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
        .task { if !isSample { await newMeeting.checkPendingLinks() } }
        .sheet(isPresented: $showsNewMeeting) {
            NewMeetingView(viewModel: newMeeting).modelContainer(container)
        }
        .sheet(isPresented: $showsAccounts) {
            AccountsSheet(auth: auth).modelContainer(container)
        }
        .confirmationDialog(
            "Delete “\(deleting?.title ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { event in
            Button("Delete Sample", role: .destructive) { delete(event) }
        } message: { _ in
            Text("This only removes the sample. Debug > Reset Sample Meetings brings it back.")
        }
        .alert(
            "Couldn't delete the meeting",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func delete(_ event: CalendarEvent) {
        context.delete(event)
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private struct AccountsSheet: View {
    let auth: GoogleAuth
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AccountsView(auth: auth)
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
    let copy: (URL) -> Void
    /// Nil if this meeting can't be deleted.
    let delete: (() -> Void)?
    @Environment(\.openURL) private var openURL
    /// Set for two seconds after a copy.
    @State private var lastCopiedAt: Date?

    private var isCancelled: Bool { event.state == .cancelled }

    var body: some View {
        // SwiftUI can redraw this row after SwiftData removes its event, and reading it then crashes.
        if event.modelContext != nil { content }
    }

    private var content: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.headline).strikethrough(isCancelled)
                Text((event.start..<event.end).formatted(date: .complete, time: .shortened))
                ForEach(event.guests, id: \.email) { guest in
                    Label("\(guest.email), \(guest.response.text)", systemImage: guest.response.symbol)
                }
                .foregroundStyle(.secondary)
                Text(event.meetingStateText)
                    .foregroundStyle(isCancelled || event.meetState == .failed ? .orange : .secondary)
                if let lastLoadedText = event.lastLoadedText {
                    Label(lastLoadedText, systemImage: "exclamationmark.arrow.circlepath").foregroundStyle(.orange)
                }
                if let email = event.account?.email {
                    Text("From \(email)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            Spacer()
            actions
        }
        .padding(.vertical, 6)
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
            if !isCancelled, let delete {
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
        return "Last loaded \(loadedAt.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened))"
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
