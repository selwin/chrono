import SwiftData
import SwiftUI

/// The guests, and a field to add them. Quick suggestions are below the field, and matches cover them while typing.
struct GuestsField: View {
    @Binding var draft: EventDraft
    let accountKey: String?
    let people: AddressBook.People
    // The key keeps guests of the same meeting in a steady order.
    @Query(sort: [SortDescriptor(\Contact.lastInvitedAt, order: .reverse), SortDescriptor(\Contact.key)])
    private var contacts: [Contact]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isEditing: Bool
    /// The match picked with the arrow keys.
    @State private var highlightedMatchEmail: String?
    /// Whether Escape closed the matches. Typing opens them again.
    @State private var areMatchesClosed = false
    @State private var removalFailed = false

    private static let rejectedText = "Not an email address"

    var body: some View {
        let matches = matches
        VStack(alignment: .leading, spacing: 8) {
            FormRow("Guests") {
                field
                    .overlay(alignment: .top) {
                        if !matches.isEmpty {
                            // Closes at once, because the suggestions reappear under it.
                            matchList(matches).offset(y: 39).transition(.identity)
                        }
                    }
            }
            .zIndex(1)
            if removalFailed { ProblemText("Couldn't remove this suggestion.") }
            if draft.hasRejectedGuest {
                ProblemText(Self.rejectedText)
            } else {
                let isTyping = !draft.typedGuest.isEmpty
                QuickSuggestions(
                    guests: draft.guests, accountKey: accountKey, people: people, add: { draft.pickGuest($0) },
                    forget: forget
                )
                .equatable()
                // Hidden rather than removed, so the guests below stay in place while typing.
                .opacity(isTyping ? 0 : 1)
                .disabled(isTyping)
                .accessibilityHidden(isTyping)
            }
            if !draft.guests.isEmpty { guestList.padding(.top, -3).transition(.guestRow) }
        }
        // The keyboard stays in the field, so VoiceOver wouldn't notice the highlight.
        .onChange(of: highlighted(in: matches)) { _, highlighted in
            if let highlighted { AccessibilityNotification.Announcement(highlighted.nameAndEmail).post() }
        }
    }

    private var suggester: GuestSuggester {
        // Query results can still contain deleted models, and reading one crashes.
        GuestSuggester(
            contacts: contacts.filter { $0.modelContext != nil }, senderAccountKey: accountKey, people: people)
    }

    private var matches: [GuestSuggestion] {
        isEditing && !areMatchesClosed && !draft.hasRejectedGuest ? suggester.matches(for: draft) : []
    }

    private func highlighted(in matches: [GuestSuggestion]) -> GuestSuggestion? {
        matches.first { $0.email == highlightedMatchEmail }
            ?? GuestSuggester.preselected(from: matches, for: draft.typedGuest)
    }

    // MARK: Field

    /// Its actions look up the matches again, because they can run with values from an earlier redraw, and that could
    /// invite the wrong person.
    private var field: some View {
        let placeholder = draft.guests.isEmpty ? "Name or email" : "Add another"
        return TextField("Guests", text: $draft.guestText, prompt: Text(placeholder).foregroundStyle(.secondaryInk))
            .focused($isEditing)
            // Afterwards, because a field that is cleared while it submits can keep showing the old text.
            .onSubmit { Task { if !pickHighlighted() { draft.addTypedGuests() } } }
            .onKeyPress(.tab) { pickHighlighted() ? .handled : .ignored }
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.escape) {
                guard !matches.isEmpty else { return .ignored }
                areMatchesClosed = true
                return .handled
            }
            // The Backspace key sends U+007F, which isn't SwiftUI's `.delete`.
            .onKeyPress("\u{7F}") {
                guard draft.guestText.isEmpty, let last = draft.guests.last else { return .ignored }
                draft.removeGuest(last)
                return .handled
            }
            .fieldBackground(focus: $isEditing)
            .onChange(of: draft.guestText) { oldText, _ in
                highlightedMatchEmail = nil
                areMatchesClosed = false
                removalFailed = false
                draft.addFinishedGuests(since: oldText)
            }
            .onChange(of: isEditing) { if !isEditing { draft.addTypedGuests() } }
            .onChange(of: draft.hasRejectedGuest) {
                if draft.hasRejectedGuest { AccessibilityNotification.Announcement(Self.rejectedText).post() }
            }
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        let matches = matches
        guard !matches.isEmpty else { return .ignored }
        let current = matches.firstIndex { $0 == highlighted(in: matches) }
        let next = current.map { $0 + step } ?? 0
        highlightedMatchEmail = matches[min(max(next, 0), matches.count - 1)].email
        return .handled
    }

    /// False if no match is highlighted.
    private func pickHighlighted() -> Bool {
        guard let match = highlighted(in: matches) else { return false }
        draft.pickGuest(match.email)
        return true
    }

    // MARK: Matches

    private func matchList(_ matches: [GuestSuggestion]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(matches, id: \.email) { match in
                MatchRow(
                    match: match, isHighlighted: match == highlighted(in: matches),
                    add: { draft.pickGuest(match.email) },
                    forget: { forget(match.email) })
            }
        }
        .padding(6)
        .background {
            shape.fill(.popupBackground)
                .stroke(.black.opacity(0.14), lineWidth: 0.5)
                .shadow(color: .black.opacity(0.2), radius: 18, y: 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Matching people")
    }

    private func forget(_ email: String) {
        do {
            try withAnimation(reduceMotion ? nil : .guestChange) { try modelContext.forgetGuest(email) }
            removalFailed = false
        } catch {
            removalFailed = true
        }
    }

    // MARK: Guests

    /// Scrolls after five guests, or sooner in a small window.
    private var guestList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(draft.guests, id: \.self) { guest in
                        GuestRow(
                            email: guest, name: people.person(withEmail: guest.lowercased())?.name ?? "",
                            remove: { draft.removeGuest(guest) }
                        )
                        .transition(.guestRow)
                    }
                }
            }
            .frame(minHeight: GuestRow.height, maxHeight: min(CGFloat(draft.guests.count) * GuestRow.height, 204))
            // The list grows more slowly than a new row slides in, so up to five may reach into the gap below it.
            .scrollClipDisabled()
            .mask { Rectangle().padding(.bottom, draft.guests.count > 5 ? 0 : -18) }
            // Otherwise a guest added below the visible ones seems to be missing. The height still animates after the
            // scroll, and the anchor follows it to the end, which only works while something observes the geometry.
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.contentSize.height
            } action: { oldHeight, height in
                if oldHeight > 0, height > oldHeight, let newest = draft.guests.last { proxy.scrollTo(newest) }
            }
        }
        .padding(.leading, 67)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Invited guests")
    }
}

extension Animation {
    /// Moves the guests, the suggestions and the rest of the form together.
    static let guestChange = Animation.smooth(duration: 0.3)
}

extension AnyTransition {
    /// Slides down into place, and back up. Leaves faster, so the row that takes its place doesn't cover it.
    fileprivate static var guestRow: AnyTransition {
        let slideDown = offset(y: -10).combined(with: .opacity)
        return asymmetric(insertion: slideDown, removal: slideDown.animation(.easeOut(duration: 0.12)))
    }

    /// Appears once the other buttons have made room.
    fileprivate static var suggestionButton: AnyTransition {
        asymmetric(
            insertion: opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
            removal: opacity.animation(.easeOut(duration: 0.12)))
    }
}

extension GuestSuggestion {
    fileprivate var label: String { givenName ?? name ?? email }
    fileprivate var nameAndEmail: String { [name, email].compactMap(\.self).joined(separator: ", ") }
}

/// Separate from the field and compared by what it shows, so typing doesn't rank everyone again.
private struct QuickSuggestions: View, Equatable {
    let guests: [String]
    let accountKey: String?
    let people: AddressBook.People
    let add: (String) -> Void
    let forget: (String) -> Void
    // The key keeps guests of the same meeting in a steady order.
    @Query(sort: [SortDescriptor(\Contact.lastInvitedAt, order: .reverse), SortDescriptor(\Contact.key)])
    private var contacts: [Contact]
    @Query private var pastInvites: [PastInvite]

    /// Leaves out the actions, which can't be compared and always do the same.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.guests == b.guests && a.accountKey == b.accountKey && a.people == b.people
    }

    var body: some View {
        // Query results can still contain deleted models, and reading one crashes.
        let suggester = GuestSuggester(
            contacts: contacts.filter { $0.modelContext != nil }, senderAccountKey: accountKey, people: people)
        let suggestions = suggester.quickSuggestions(
            invitedWith: guests, pastInvites: pastInvites.filter { $0.modelContext != nil })
        if !suggestions.isEmpty { buttons(suggestions).transition(.guestRow) }
    }

    /// As many as the window has room for, so that Create never leaves the smallest one.
    private func buttons(_ suggestions: [GuestSuggestion]) -> some View {
        ViewThatFits(in: .vertical) {
            // By how many are left out, so the buttons stay the same views, and can move, when there are fewer people.
            ForEach(0..<suggestions.count, id: \.self) { hiddenCount in
                buttonRows(suggestions.dropLast(hiddenCount))
            }
        }
    }

    private func buttonRows(_ suggestions: [GuestSuggestion]) -> some View {
        let labels = suggestions.map(\.label)
        return FlowLayout(spacing: 14, lineSpacing: 2) {
            ForEach(suggestions, id: \.email) { suggestion in
                let hasDuplicateLabel = labels.count { $0 == suggestion.label } > 1
                Button {
                    add(suggestion.email)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text(hasDuplicateLabel ? suggestion.email : suggestion.label)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .frame(height: 24)
                    .contentShape(.rect)
                }
                .buttonStyle(.field)
                .help(suggestion.nameAndEmail)
                .accessibilityLabel("Add \(suggestion.nameAndEmail)")
                .contextMenu { Button("Forget \(suggestion.email)") { forget(suggestion.email) } }
                // The keyboard can't open the menu.
                .onDeleteCommand { forget(suggestion.email) }
                .accessibilityAction(named: "Forget") { forget(suggestion.email) }
                .transition(.suggestionButton)
            }
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.pine)
        .padding(.leading, 59)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggested guests")
    }
}

private struct MatchRow: View {
    let match: GuestSuggestion
    let isHighlighted: Bool
    let add: () -> Void
    let forget: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: add) {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle").font(.system(size: 18)).foregroundStyle(.secondaryInk)
                    if let name = match.name {
                        // The name matters more, so the address is shortened first.
                        Text(name).layoutPriority(1)
                        Text(match.email).font(.subheadline).foregroundStyle(.secondaryInk)
                    } else {
                        Text(match.email)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.field)
            .help(match.nameAndEmail)
            .accessibilityLabel("Add \(match.nameAndEmail)")
            .accessibilityAddTraits(isHighlighted ? .isSelected : [])
            .accessibilityActions { if match.isPastGuest { Button("Forget", action: forget) } }
            if match.isPastGuest {
                Button(action: forget) {
                    Image(systemName: "xmark").font(.system(size: 12)).foregroundStyle(.secondaryInk)
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.field)
                .help("Forget \(match.email)")
                // The row has this as an action, so it isn't a second stop for every match.
                .accessibilityHidden(true)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .frame(height: 34)
        .background(isHighlighted ? Color.selectedRow : .clear, in: .rect(cornerRadius: 8, style: .continuous))
    }
}

private struct GuestRow: View {
    static let height: CGFloat = 40

    let email: String
    /// Empty without one.
    let name: String
    let remove: () -> Void

    var body: some View {
        let label = name.isEmpty ? email : name
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle").font(.system(size: 20)).foregroundStyle(.secondaryInk)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                    if !name.isEmpty { Text(email).font(.subheadline).foregroundStyle(.secondaryInk) }
                }
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .help(email)
            .accessibilityElement(children: .combine)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 13)).foregroundStyle(.secondaryInk)
                    .frame(width: 30, height: 30)
                    .contentShape(.rect)
            }
            .buttonStyle(.field)
            .help("Remove \(label)")
            .accessibilityLabel("Remove \(label)")
        }
        .frame(height: Self.height)
    }
}
