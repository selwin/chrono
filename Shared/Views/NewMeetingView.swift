import SwiftData
import SwiftUI

/// The card for writing a meeting, in the place of the details card.
struct NewMeetingView: View {
    @Bindable var viewModel: NewMeetingViewModel
    let addressBook: AddressBook
    let close: () -> Void
    @Query(sort: \Account.email) private var accounts: [Account]
    @State private var people: [AddressBook.Person] = []

    var body: some View {
        let errors = viewModel.draft.errors()
        let accountKey = viewModel.sender(from: accounts)?.key
        VStack(alignment: .leading, spacing: 0) {
            MeetingForm(
                draft: $viewModel.draft,
                accountKey: Binding(get: { accountKey }, set: { viewModel.pickedAccountKey = $0 }),
                accounts: accounts, people: people, errors: errors
            )
            .disabled(viewModel.state != .editing)
            .opacity(viewModel.state == .editing ? 1 : 0.55)
            if let errorMessage = viewModel.errorMessage { notice(errorMessage) }
            footer(accountKey: accountKey, errors: errors)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 18)
        .frame(width: 400)
        .panel(cornerRadius: 20, whiteOpacity: (0.93, 0.86))
        // Otherwise Tab goes from the title to the list of meetings, which is beside it.
        .focusSection()
        // A new draft means this one was created or discarded, even if the form was reopened meanwhile.
        .onChange(of: viewModel.draft.id) { close() }
        .task { people = await addressBook.loadPeople() }
        .task(id: viewModel.draft.sentence) { await viewModel.fillFromSentence() }
    }

    private func notice(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.noticeText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.noticeBackground, in: .rect(cornerRadius: 11, style: .continuous))
            .padding(.top, 18)
    }

    private func footer(accountKey: String?, errors: Set<EventDraft.Error>) -> some View {
        HStack(spacing: 8) {
            // The message above already explains an unconfirmed meeting.
            if viewModel.state != .unconfirmed, let note = viewModel.draft.footerNote(errors) {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(.heading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Group {
                // Once it is sent, this only hides the form, so "Cancel" would promise too much.
                Button(viewModel.state == .editing ? "Cancel" : "Close", action: close)
                    .buttonStyle(.formSecondary())
                    .keyboardShortcut(.cancelAction)
                if viewModel.state == .unconfirmed {
                    Button("Discard draft", role: .destructive) { viewModel.discardDraft() }
                        .buttonStyle(.formSecondary(.destructive))
                }
                createButton(accountKey: accountKey, errors: errors)
            }
            .font(.body.weight(.medium))
            .fixedSize()
        }
        .padding(.top, 20)
    }

    private func createButton(accountKey: String?, errors: Set<EventDraft.Error>) -> some View {
        Button {
            Task { await viewModel.create(from: accountKey) }
        } label: {
            HStack(spacing: 7) {
                switch viewModel.state {
                case .editing:
                    Text("Create")
                    Text("⌘↩").fontWeight(.regular).opacity(0.8)
                case .creating:
                    ProgressView().controlSize(.small)
                    Text("Creating…")
                case .unconfirmed:
                    Text("Try again")
                }
            }
        }
        .buttonStyle(.formPrimary)
        .accessibilityLabel(createLabel)
        // Plain Return in a text field would send the invite by accident.
        .keyboardShortcut(.return, modifiers: .command)
        // The start may pass before an unconfirmed meeting is settled.
        .disabled(viewModel.state == .creating || viewModel.state == .editing && !errors.isEmpty)
    }

    private var createLabel: String {
        switch viewModel.state {
        case .editing: "Create"
        case .creating: "Creating"
        case .unconfirmed: "Try again"
        }
    }
}

private struct MeetingForm: View {
    @Binding var draft: EventDraft
    @Binding var accountKey: String?
    let accounts: [Account]
    let people: [AddressBook.Person]
    let errors: Set<EventDraft.Error>
    @FocusState private var isEditingSentence: Bool
    @FocusState private var isEditingTitle: Bool
    @FocusState private var isEditingGuests: Bool
    @State private var removalFailed = false

    /// The width of the time zone and the length, so that the fields beside them line up.
    private static let trailingWidth: CGFloat = 74

    var body: some View {
        // While an address is being typed, the suggestions help more than an error.
        let invalidGuests = isEditingGuests ? draft.invalidFinishedGuests : draft.invalidGuests
        VStack(alignment: .leading, spacing: 8) {
            senderRow
            sentenceBox.padding(.bottom, 6)
            FormRow("Title") {
                TextField("Title", text: title, prompt: Text("Shown in the invitation").foregroundStyle(.secondaryInk))
                    .focused($isEditingTitle)
                    .onChange(of: isEditingTitle) { if !isEditingTitle { draft.restoreTitleIfCleared() } }
                    .fieldBackground(focus: $isEditingTitle)
            }
            startRow
            endRow
            if let text = draft.timeErrorText(errors) { ProblemText(text) }
            FormRow("Guests") {
                GuestsField(
                    draft: $draft, accountKey: accountKey, people: people, isEditing: $isEditingGuests,
                    removalFailed: $removalFailed
                )
                .onChange(of: draft.guestText) { removalFailed = false }
                .fieldBackground(focus: $isEditingGuests)
            }
            if removalFailed {
                ProblemText("Couldn't remove this suggestion.")
            } else if !invalidGuests.isEmpty {
                ProblemText("Not an email address: \(invalidGuests.joined(separator: ", "))")
            }
        }
        .font(.body)
        .foregroundStyle(.ink)
        .textFieldStyle(.plain)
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

    private var senderRow: some View {
        HStack(spacing: 5) {
            Text("From").foregroundStyle(.heading).accessibilityHidden(true)
            ChoiceMenu(label: "From", text: senderText) {
                Picker("From", selection: $accountKey) {
                    if accountKey == nil { Text(senderText).tag(String?.none) }
                    ForEach(accounts) { Text(name($0)).tag(Optional($0.key)) }
                }
            }
        }
        .font(.callout)
        .frame(height: 20)
    }

    private var senderText: String {
        accounts.first { $0.key == accountKey }.map(name) ?? "No connected account"
    }

    private func name(_ account: Account) -> String {
        account.state == .needsReconnect ? "\(account.email) (needs reconnecting)" : account.email
    }

    private var sentenceBox: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        // Grows with the text, but Return doesn't add a line.
        return TextField(
            "Describe the meeting", text: $draft.sentence,
            prompt: Text("Design sync tomorrow at 14").foregroundStyle(.secondaryInk), axis: .vertical
        )
        // Longer text scrolls, so the buttons stay inside the smallest window.
        .lineLimit(1...5)
        .font(.title3)
        .focused($isEditingSentence)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 46)
        .background {
            shape.fill(.white)
                .stroke(.pine.opacity(isEditingSentence ? 0.62 : 0.24), lineWidth: isEditingSentence ? 2 : 1)
                .shadow(color: .black.opacity(isEditingSentence ? 0.08 : 0), radius: 6, y: 3)
        }
        .contentShape(shape)
        .onTapGesture { isEditingSentence = true }
    }

    private var title: Binding<String> {
        Binding {
            draft.title
        } set: {
            draft.setManualTitle($0)
        }
    }

    private var startRow: some View {
        FormRow("Starts") {
            DateField(
                label: "Start date", text: draft.startDayText(),
                day: startDay, earliest: .now, calendar: draft.calendar)
            TimeField(
                label: "Start time", text: draft.startTimeText,
                time: startTime, calendar: draft.calendar
            ) {
                DateComponents.quarterHours.map { ($0, nil) }
            }
            ChoiceMenu(label: "Time zone", text: draft.timeZoneText()) {
                Picker("Time zone", selection: $draft.timeZone) {
                    ForEach(timeZones, id: \.self) { Text($0.displayIdentifier).tag($0) }
                }
            }
            .font(.subheadline)
            .foregroundStyle(.heading)
            .help(draft.timeZone.displayIdentifier)
            .frame(width: Self.trailingWidth, alignment: .leading)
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
        FormRow("Ends") {
            Group {
                DateField(
                    label: "End date", text: draft.endDayText(), day: $draft.endDay, earliest: draft.start ?? .now,
                    calendar: draft.calendar)
                TimeField(
                    label: "End time", text: draft.endTimeText, time: $draft.endTime,
                    calendar: draft.calendar
                ) {
                    draft.endTimeChoices.map { ($0.time, EventDraft.durationText($0.minutes)) }
                }
            }
            .disabled(draft.start == nil)
            Text(lengthText)
                .font(.subheadline)
                .foregroundStyle(.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: Self.trailingWidth, alignment: .leading)
        }
    }

    private var lengthText: String {
        guard draft.start != nil, errors.isDisjoint(with: [.endsBeforeStart, .missingStart, .missingEnd]) else {
            return ""
        }
        return EventDraft.durationText(draft.minutes)
    }

    private var timeZones: [TimeZone] {
        Set(TimeZone.knownTimeZoneIdentifiers + [draft.timeZone.identifier]).sorted()
            .compactMap(TimeZone.init(identifier:))
    }
}

/// A label, and fields that start at the same position in every row.
private struct FormRow<Content: View>: View {
    private let label: String
    private let content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 8) {
            // Hidden because each field has its own label.
            Text(label).font(.callout).foregroundStyle(.heading).accessibilityHidden(true)
                .frame(width: 50, alignment: .leading)
            content
        }
        .frame(height: 34)
    }
}

/// Unlike `.plain`, doesn't fade a disabled button, because a locked form already fades as a whole.
private struct FieldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == FieldButtonStyle {
    fileprivate static var field: FieldButtonStyle { FieldButtonStyle() }
}

/// Plain text and a chevron. Clicking opens the choices.
private struct ChoiceMenu<Choices: View>: View {
    let label: String
    let text: String
    @ViewBuilder let choices: Choices

    var body: some View {
        Menu {
            choices.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 3) {
                Text(text).monospacedDigit().lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondaryInk)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.field)
        .accessibilityLabel(label)
        .accessibilityValue(text)
    }
}

extension View {
    /// The gray box of a text field. Clicking its padding also starts editing.
    fileprivate func fieldBackground(focus: FocusState<Bool>.Binding) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34)
            .background { shape.fill(.grayFill).stroke(.pine.opacity(focus.wrappedValue ? 0.62 : 0), lineWidth: 2) }
            .contentShape(shape)
            .onTapGesture { focus.wrappedValue = true }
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
        TextField("Guests", text: $draft.guestText, prompt: Text("Name or email").foregroundStyle(.secondaryInk))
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
        PickerField(label: label, prompt: "Date", text: text) { close in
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
    /// Nil fills the space that is left.
    var width: CGFloat?
    @ViewBuilder let choices: (_ close: @escaping () -> Void) -> Choices
    @State private var isChoosing = false

    var body: some View {
        Button {
            isChoosing = true
        } label: {
            HStack(spacing: 3) {
                Text(text ?? prompt)
                    .monospacedDigit()
                    .foregroundStyle(text == nil ? .secondaryInk : .ink)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondaryInk)
            }
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(maxWidth: width ?? .infinity)
            .frame(height: 34)
            .background(.grayFill, in: .rect(cornerRadius: 9, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.field)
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

/// What is wrong with the field above, lined up with it.
private struct ProblemText: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.problemText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 58)
            .padding(.bottom, 2)
    }
}
