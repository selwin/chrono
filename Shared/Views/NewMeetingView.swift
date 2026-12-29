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
        .task(id: viewModel.draft.sentence) { await viewModel.fillFromSentence() }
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
    @FocusState private var isEditingSentence: Bool
    @FocusState private var isEditingTitle: Bool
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
                // Grows with the text, but Return doesn't add a line.
                TextField(
                    "Describe the meeting", text: $draft.sentence, prompt: Text("Design sync tomorrow at 14"),
                    axis: .vertical
                )
                .labelsHidden()
                .focused($isEditingSentence)
                TextField("Title", text: title, prompt: Text("Shown in the invitation"))
                    .focused($isEditingTitle)
                    .onChange(of: isEditingTitle) { if !isEditingTitle { draft.restoreTitleIfCleared() } }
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
                startRow
                endRow
                Picker("Time zone", selection: $draft.timeZone) {
                    ForEach(timeZones, id: \.self) { Text($0.displayIdentifier).tag($0) }
                }
            } footer: {
                if let text = draft.timeErrorText(errors) { ErrorText(text) }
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
        .onAppear {
            // So the user can start typing at once.
            isEditingSentence = true
            // The form can be closed while the title is still being edited.
            draft.restoreTitleIfCleared()
        }
        // So the pickers show the meeting's day and time, not this device's.
        .environment(\.calendar, draft.calendar)
        .environment(\.timeZone, draft.timeZone)
    }

    private var title: Binding<String> {
        Binding {
            draft.title
        } set: {
            draft.setManualTitle($0)
        }
    }

    // Not `LabeledContent`, which puts its label at the top of these taller rows.
    private var startRow: some View {
        HStack {
            Text("Starts")
            Spacer()
            DateField(
                label: "Start date", text: draft.startDayText,
                day: startDay, earliest: .now, calendar: draft.calendar)
            TimeField(
                label: "Start time", text: draft.startTimeText,
                time: startTime, calendar: draft.calendar
            ) {
                DateComponents.quarterHours.map { ($0, nil) }
            }
        }
    }

    private var startDay: Binding<DateComponents?> {
        Binding {
            draft.day
        } set: {
            draft.moveStart(day: $0, time: draft.time)
        }
    }

    private var startTime: Binding<DateComponents?> {
        Binding {
            draft.time
        } set: {
            draft.moveStart(day: draft.day, time: $0)
        }
    }

    private var endRow: some View {
        HStack {
            Text("Ends")
            Spacer()
            if draft.start != nil, errors.isDisjoint(with: [.endsBeforeStart, .missingStart, .missingEnd]) {
                Text(EventDraft.durationText(draft.minutes)).foregroundStyle(.secondary)
            }
            DateField(
                label: "End date", text: draft.endDayText, day: $draft.endDay, earliest: draft.start ?? .now,
                calendar: draft.calendar)
            TimeField(
                label: "End time", text: draft.endTimeText, time: $draft.endTime,
                calendar: draft.calendar
            ) {
                draft.endTimeChoices.map { ($0.time, EventDraft.durationText($0.minutes)) }
            }
        }
        .disabled(draft.start == nil)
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

private struct DateField: View {
    let label: String
    let text: String?
    @Binding var day: DateComponents?
    /// Days before this one can't be picked.
    let earliest: Date
    let calendar: Calendar

    var body: some View {
        PickerField(label: label, prompt: "Date", text: text, width: 150) { close in
            // The calendar edits a date, but the draft keeps only its day.
            let selection = Binding {
                day.flatMap(calendar.date(from:)) ?? earliest
            } set: {
                day = calendar.dateComponents([.year, .month, .day], from: $0)
                close()
            }
            DatePicker(
                label, selection: selection, in: calendar.startOfDay(for: earliest)..., displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .labelsHidden()
            .padding()
        }
    }
}

private struct TimeField: View {
    let label: String
    let text: String?
    @Binding var time: DateComponents?
    let calendar: Calendar
    /// Called only when the list opens, because working out the end times on every redraw is wasteful.
    let choices: () -> [TimeChoices.Choice]

    var body: some View {
        PickerField(label: label, prompt: "Time", text: text, width: 76) { close in
            TimeChoices(choices: choices(), selected: time, calendar: calendar) {
                time = $0
                close()
            }
        }
    }
}

/// Shows the value, or a prompt while there is none. Clicking opens the choices.
private struct PickerField<Choices: View>: View {
    let label: String
    let prompt: String
    let text: String?
    let width: CGFloat
    @ViewBuilder let choices: (_ close: @escaping () -> Void) -> Choices
    @State private var isChoosing = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            isChoosing = true
        } label: {
            HStack {
                Text(text ?? prompt)
                    .monospacedDigit()
                    .foregroundStyle(text == nil ? .secondary : .primary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(width: width, height: 28)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 7, style: .continuous))
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(text ?? "Not set")
        .popover(isPresented: $isChoosing) {
            choices { isChoosing = false }
        }
    }
}

/// A list for the usual times, and a field for the ones between them.
private struct TimeChoices: View {
    /// The length is shown beside an end time.
    typealias Choice = (time: DateComponents, length: String?)

    let choices: [Choice]
    let selected: DateComponents?
    let calendar: Calendar
    let choose: (DateComponents) -> Void
    @State private var typed: Date
    @State private var hovered: DateComponents?

    /// Starts at the next full hour while nothing is selected.
    init(
        choices: [Choice], selected: DateComponents?, calendar: Calendar, choose: @escaping (DateComponents) -> Void
    ) {
        self.choices = choices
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
        .frame(width: 190, height: 280)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(choices, id: \.time) { time, length in
                        Button {
                            choose(time)
                        } label: {
                            HStack {
                                Text(calendar.timeText(time))
                                    .monospacedDigit()
                                    .fontWeight(time == selected ? .bold : .regular)
                                if let length {
                                    Spacer()
                                    Text(length).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 8)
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
