import SwiftData
import SwiftUI

struct NewMeetingView: View {
    @Bindable var viewModel: NewMeetingViewModel
    let addressBook: AddressBook
    @Query(sort: \Account.email) private var accounts: [Account]
    @Environment(\.dismiss) private var dismiss
    @State private var people: [AddressBook.Person] = []

    var body: some View {
        let errors = viewModel.draft.errors()
        let accountKey = viewModel.sender(from: accounts)?.key
        NavigationStack {
            MeetingForm(
                draft: $viewModel.draft,
                accountKey: Binding(get: { accountKey }, set: { viewModel.pickedAccountKey = $0 }),
                accounts: accounts, people: people, errors: errors, errorMessage: viewModel.errorMessage
            )
            .disabled(viewModel.state != .editing)
            .navigationTitle("New Meeting")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if viewModel.state == .unconfirmed {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Discard Draft", role: .destructive) { viewModel.discardDraft() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await viewModel.create(from: accountKey) }
                    } label: {
                        if viewModel.state == .creating {
                            ProgressView().controlSize(.small)
                        } else {
                            HStack(spacing: 6) {
                                Text(createTitle)
                                Text("⌘↩").opacity(0.6)
                            }
                        }
                    }
                    .accessibilityLabel(viewModel.state == .creating ? "Creating" : createTitle)
                    // Plain Return in a text field would send the invite by accident.
                    .keyboardShortcut(.return, modifiers: .command)
                    // The start may pass before an unconfirmed meeting is settled.
                    .disabled(viewModel.state == .creating || viewModel.state == .editing && !errors.isEmpty)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 440)
        // A new draft means this one was created or discarded, even if the form was reopened meanwhile.
        .onChange(of: viewModel.draft.id) { dismiss() }
        .task { people = await addressBook.loadPeople() }
        .task(id: viewModel.draft.title) { await viewModel.fillFromTitle() }
    }

    private var createTitle: String { viewModel.state == .unconfirmed ? "Try Again" : "Create" }
}

private struct MeetingForm: View {
    @Binding var draft: EventDraft
    @Binding var accountKey: String?
    let accounts: [Account]
    let people: [AddressBook.Person]
    let errors: Set<EventDraft.Error>
    let errorMessage: String?
    @FocusState private var isEditingGuests: Bool
    @State private var removalFailed = false

    var body: some View {
        // While an address is being typed, the suggestions help more than an error.
        let invalidGuests = isEditingGuests ? draft.invalidFinishedGuests : draft.invalidGuests
        Form {
            Section {
                Picker("From", selection: $accountKey) {
                    if accountKey == nil { Text("No connected account").tag(String?.none) }
                    ForEach(accounts) { account in
                        Text(account.state == .needsReconnect ? "\(account.email) (needs reconnecting)" : account.email)
                            .tag(Optional(account.key))
                    }
                }
                TextField("Title", text: $draft.title, prompt: Text("Sync tomorrow at 14:00"))
                GuestsField(
                    draft: $draft, accountKey: accountKey, people: people, isEditing: $isEditingGuests,
                    removalFailed: $removalFailed
                )
                .onChange(of: draft.guestText) { removalFailed = false }
            } footer: {
                if removalFailed {
                    ErrorText("Couldn't remove this suggestion.")
                } else if !invalidGuests.isEmpty {
                    ErrorText("Not an email address: \(invalidGuests.joined(separator: ", "))")
                }
            }
            Section {
                PickerRow(title: "Day", value: draft.dayText) { close in
                    DatePicker("Day", selection: daySelection(then: close), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .padding()
                }
                PickerRow(title: "Time", value: draft.timeText) { close in
                    TimeChoices(selected: draft.time, calendar: draft.calendar) {
                        draft.time = $0
                        close()
                    }
                }
                Picker("Duration", selection: $draft.minutes) {
                    ForEach(durations, id: \.self) { Text(EventDraft.durationText($0)).tag($0) }
                }
                Picker("Time zone", selection: $draft.timeZone) {
                    ForEach(timeZones, id: \.self) { Text($0.displayIdentifier).tag($0) }
                }
            } footer: {
                if errors.contains(.skippedTime) {
                    ErrorText("Clocks go forward that day and skip this time. Choose another one.")
                } else if errors.contains(.startsInPast) {
                    ErrorText("This time has already passed.")
                }
            }
            Section {
            } footer: {
                if let errorMessage {
                    ErrorText(errorMessage)
                } else {
                    Text(
                        draft.guests.isEmpty
                            ? "Create adds this to your Google Calendar."
                            : "Create adds this to your Google Calendar and emails the guests."
                    )
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
        // So the pickers show the meeting's day and time, not this device's.
        .environment(\.calendar, draft.calendar)
        .environment(\.timeZone, draft.timeZone)
    }

    private var chosenDay: Date { draft.day.flatMap(draft.calendar.date(from:)) ?? .now }

    /// The calendar edits a date, but the draft keeps only its day.
    private func daySelection(then close: @escaping () -> Void) -> Binding<Date> {
        Binding {
            chosenDay
        } set: {
            draft.day = draft.calendar.dateComponents([.year, .month, .day], from: $0)
            close()
        }
    }

    /// Always includes the draft's own value, or the picker would show nothing.
    private var durations: [Int] {
        Set([15, 30, 45, 60, 90, 120, draft.minutes]).sorted()
    }

    private var timeZones: [TimeZone] {
        Set(TimeZone.knownTimeZoneIdentifiers + [draft.timeZone.identifier]).sorted()
            .compactMap(TimeZone.init(identifier:))
    }
}

private struct GuestsField: View {
    @Binding var draft: EventDraft
    let accountKey: String?
    let people: [AddressBook.Person]
    let isEditing: FocusState<Bool>.Binding
    @Binding var removalFailed: Bool
    @Query private var matches: [Contact]
    @Environment(\.modelContext) private var modelContext

    init(
        draft: Binding<EventDraft>, accountKey: String?, people: [AddressBook.Person],
        isEditing: FocusState<Bool>.Binding, removalFailed: Binding<Bool>
    ) {
        _draft = draft
        self.accountKey = accountKey
        self.people = people
        self.isEditing = isEditing
        _removalFailed = removalFailed
        _matches = Query(Contact.descriptor(emailStartingWith: draft.wrappedValue.guestPrefix))
    }

    var body: some View {
        // Query results can still contain deleted contacts, and reading one crashes.
        let liveMatches = matches.filter { $0.modelContext != nil }
        let suggestions = draft.guestSuggestions(
            newestFirst: liveMatches, preferredAccountKey: accountKey, people: people)
        TextField("Guests", text: $draft.guestText, prompt: Text("Email addresses, separated by commas"))
            .focused(isEditing)
            .textInputSuggestions(suggestions, id: \.email) { suggestion in
                HStack {
                    // The list is narrow, so an address beside the name would be squeezed.
                    VStack(alignment: .leading) {
                        if let name = suggestion.name { Text(name) }
                        Text(suggestion.email).foregroundStyle(suggestion.name == nil ? .primary : .secondary)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                    if suggestion.isPastGuest {
                        Button("Forget \(suggestion.email)", systemImage: "xmark") { remove(suggestion.email) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Forget this past guest")
                    }
                }
                .textInputCompletion(draft.guestText(completedWith: suggestion.email))
            }
    }

    private func remove(_ email: String) {
        do {
            try modelContext.deleteContacts(withEmail: email)
            removalFailed = false
        } catch {
            removalFailed = true
        }
    }
}

/// Shows the value, or a prompt while there is none. Clicking opens the choices.
private struct PickerRow<Choices: View>: View {
    let title: String
    let value: String?
    @ViewBuilder let choices: (_ close: @escaping () -> Void) -> Choices
    @State private var isChoosing = false

    var body: some View {
        LabeledContent(title) {
            Button(value ?? "Choose a \(title)") { isChoosing = true }
                .accessibilityLabel(value.map { "\(title), \($0)" } ?? "Choose a \(title)")
                .popover(isPresented: $isChoosing) {
                    choices { isChoosing = false }
                }
        }
    }
}

/// A list for the usual times, and a field for the ones between them.
private struct TimeChoices: View {
    let selected: DateComponents?
    let calendar: Calendar
    let choose: (DateComponents) -> Void
    @State private var typed: Date
    @State private var hovered: DateComponents?

    private let times = (0..<96).map { DateComponents(hour: $0 / 4, minute: $0 % 4 * 15) }

    /// Starts at the next full hour while nothing is selected.
    init(selected: DateComponents?, calendar: Calendar, choose: @escaping (DateComponents) -> Void) {
        self.selected = selected
        self.calendar = calendar
        self.choose = choose
        let nextHour = DateComponents(hour: (calendar.component(.hour, from: .now) + 1) % 24, minute: 0)
        _typed = State(initialValue: calendar.date(showing: selected ?? nextHour))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                DatePicker("Time", selection: $typed, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.field)
                    // This region writes times as `timeText` does.
                    .environment(\.locale, Locale(identifier: "en_GB"))
                    .labelsHidden()
                Button("Set") { choose(calendar.dateComponents([.hour, .minute], from: typed)) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(10)
            Divider()
            list
        }
        .frame(width: 160, height: 280)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(times, id: \.self) { time in
                        Button {
                            choose(time)
                        } label: {
                            Text(calendar.timeText(time))
                                .fontWeight(time == selected ? .bold : .regular)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(.tint.opacity(time == hovered ? 0.2 : 0), in: .rect(cornerRadius: 6))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovered = $0 ? time : nil }
                    }
                }
                .padding(6)
            }
            .onAppear {
                let shown = calendar.dateComponents([.hour, .minute], from: typed)
                proxy.scrollTo(
                    DateComponents(hour: shown.hour, minute: (shown.minute ?? 0) / 15 * 15), anchor: .center)
            }
        }
    }
}

private struct ErrorText: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
