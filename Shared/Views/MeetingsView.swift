import SwiftData
import SwiftUI

/// Loads the meetings and connects `MeetingsScreen` to the rest of the app.
struct MeetingsView: View {
    let auth: GoogleAuth
    let addressBook: AddressBook
    let viewModel: MeetingsViewModel
    let newMeeting: NewMeetingViewModel
    let calendarSync: CalendarSyncService
    let publicHolidays: PublicHolidayService
    /// Samples can't create meetings, so nobody is emailed by accident.
    var isSample = false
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
                pendingReplies: calendarSync.pendingReplies, failedReplies: calendarSync.failedReplies,
                isSample: isSample,
                actions: MeetingsScreen.Actions(
                    create: { showsNewMeeting = true }, closeForm: closeForm,
                    reconnect: reconnect, reply: reply, dismissFailedReply: calendarSync.dismissFailedReply,
                    delete: delete,
                    dismissFailedDelete: viewModel.dismissFailedDelete),
                newMeetingForm: showsNewMeeting
                    ? NewMeetingView(viewModel: newMeeting, addressBook: addressBook, close: closeForm) : nil,
                holidays: { takesFocus in
                    AnyView(
                        HolidaysView(
                            publicHolidays: publicHolidays, now: timeline.date, isSample: isSample,
                            takesFocus: takesFocus))
                })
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
    }

    /// Keeps the draft, which `newMeeting` holds.
    private func closeForm() {
        showsNewMeeting = false
    }

    /// Opens Settings, which shows the sign-in's progress, Cancel and any error.
    private func reconnect(_ account: Account) {
        openSettings()
        Task { await auth.connect(reconnecting: account) }
    }

    private func reply(_ event: CalendarEvent, _ response: CalendarEvent.Guest.Response, _ scope: ReplyScope) {
        if isSample {
            let answered = scope == .everyMeeting ? events.filter { $0.replyGroupKey == event.replyGroupKey } : [event]
            for event in answered { event.setOwnResponse(response) }
            try? context.saveOrRollBack()
        } else {
            // Immediate, so the answer shows at once.
            Task.immediate { await calendarSync.reply(response, to: event, for: scope) }
        }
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
