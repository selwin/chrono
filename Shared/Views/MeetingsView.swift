import SwiftData
import SwiftUI

/// Loads the meetings and connects `MeetingsScreen` to the rest of the app.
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
    /// Opens the link in the app chosen in Settings.
    let join: (URL) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.openSettings) private var openSettings
    @Query(CalendarEvent.bySoonest) private var events: [CalendarEvent]
    @Query(sort: \Account.email) private var accounts: [Account]
    @State private var showsNewMeeting = false

    var body: some View {
        // Keeps the countdown right, and removes old meetings on time, even when no sync redraws it.
        TimelineView(.everyMinute) { timeline in
            MeetingsScreen(
                // A redraw can come after SwiftData removes a model, and reading it then crashes.
                events: events.filter { $0.modelContext != nil },
                accounts: accounts.filter { $0.modelContext != nil },
                now: timeline.date, deletingKeys: viewModel.deletingKeys,
                failedSyncKeys: isSample ? [] : calendarSync.failedKeys, failedDelete: viewModel.failedDelete,
                isSample: isSample,
                actions: MeetingsScreen.Actions(
                    create: { showsNewMeeting = true },
                    copy: { event in if let url = event.joinURL { copy(url) } },
                    join: join,
                    reconnect: reconnect, delete: delete, dismissFailedDelete: viewModel.dismissFailedDelete))
        }
        .navigationTitle("Meetings")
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
    }

    /// Opens Settings, which shows the sign-in's progress, Cancel and any error.
    private func reconnect(_ account: Account) {
        openSettings()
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
}
