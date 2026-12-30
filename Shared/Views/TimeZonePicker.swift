import SwiftUI

/// The offset on the meeting's day. Clicking opens a list of cities below it.
struct TimeZonePicker: View {
    let draft: EventDraft
    let recent: [TimeZone]
    let pick: (TimeZone) -> Void
    @State private var isChoosing = false

    var body: some View {
        Button {
            isChoosing = true
        } label: {
            ChoiceLabel(text: draft.timeZoneText())
        }
        .buttonStyle(.field)
        .help(draft.timeZone.displayIdentifier)
        .accessibilityLabel("Time zone")
        .accessibilityValue("\(draft.timeZone.cityName), \(draft.timeZoneText())")
        .frame(maxWidth: .infinity, alignment: .leading)
        // Not a popover, because its arrow doesn't fit the design.
        .overlay(alignment: .topTrailing) {
            if isChoosing {
                ZStack(alignment: .topTrailing) {
                    // Covers the window, so a click anywhere else only closes the list.
                    Color.clear.contentShape(.rect).frame(width: 6000, height: 6000)
                        .onTapGesture { isChoosing = false }
                        .accessibilityHidden(true)
                        .frame(width: 0, height: 0)
                    TimeZoneChoices(
                        list: TimeZoneList(selected: draft.timeZone, recent: recent, date: draft.offsetDate()),
                        selected: draft.timeZone,
                        offsetText: { draft.timeZoneText(in: $0) }, pick: pick, close: { isChoosing = false }
                    )
                    .font(.body)
                    .foregroundStyle(.ink)
                }
                .offset(y: 25)
            }
        }
    }
}

/// A search field, and a row for each offset or city found.
struct TimeZoneChoices: View {
    let list: TimeZoneList
    let selected: TimeZone
    let offsetText: (TimeZone) -> String
    let pick: (TimeZone) -> Void
    let close: () -> Void
    @State private var searchText = ""
    /// The one reached with the arrow keys.
    @State private var movedTo: TimeZoneList.Row?
    @State private var hovered: TimeZoneList.Row?
    @FocusState private var isSearching: Bool

    private static let rowHeight: CGFloat = 28
    private static let separatorHeight: CGFloat = 9

    var body: some View {
        let rows = rows
        VStack(spacing: 6) {
            searchField
            if rows.isEmpty {
                Text("No matching city").font(.callout).foregroundStyle(.secondaryInk).frame(height: Self.rowHeight)
            } else {
                scrollingList(rows)
            }
        }
        .padding(6)
        .frame(width: 250)
        .popupBackground()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Time zones")
        .task {
            // SwiftUI drops this while the field is still being set up, and the prompt would keep the keyboard.
            for _ in 0..<20 where !isSearching {
                isSearching = true
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
        // Such as after Tab.
        .onChange(of: isSearching) { if !isSearching { close() } }
        // The keyboard stays in the field, so VoiceOver wouldn't notice the highlight.
        .onChange(of: highlighted) {
            guard let highlighted else { return }
            AccessibilityNotification.Announcement(spokenText(highlighted)).post()
        }
    }

    private var rows: [TimeZoneList.Row] { list.matches(for: searchText) }

    /// The selected one until the user types, then the best match.
    private var highlighted: TimeZoneList.Row? {
        let rows = rows
        if let movedTo, rows.contains(movedTo) { return movedTo }
        return searchText.isEmpty ? rows.first { $0.timeZone == selected } : rows.first
    }

    private func spokenText(_ row: TimeZoneList.Row) -> String {
        "\(row.cities.map(\.cityName).formatted()), \(offsetText(row.timeZone))"
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").imageScale(.small).foregroundStyle(.secondaryInk)
            TextField(
                "Search time zones", text: $searchText,
                prompt: Text("City or country").foregroundStyle(.secondaryInk)
            )
            .focused($isSearching)
            .onSubmit { if let highlighted { choose(highlighted) } }
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.escape) {
                close()
                return .handled
            }
            .onChange(of: searchText) { movedTo = nil }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .background(.grayFill, in: .rect(cornerRadius: 8, style: .continuous))
    }

    /// Such as "+7", because "GMT" on every row is clutter. VoiceOver still says it.
    private func shortOffsetText(_ row: TimeZoneList.Row) -> String {
        // A real minus matches the plus, unlike the shorter hyphen.
        offsetText(row.timeZone).replacing("GMT", with: "").replacing("-", with: "\u{2212}")
    }

    private func scrollingList(_ rows: [TimeZoneList.Row]) -> some View {
        // Search results are one list, with the best match first.
        let own = searchText.isEmpty ? list.own : []
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(own, id: \.self) { button(for: $0) }
                    if !own.isEmpty {
                        Divider().padding(.horizontal, 10).frame(height: Self.separatorHeight)
                    }
                    ForEach(rows.dropFirst(own.count), id: \.self) { button(for: $0) }
                }
            }
            // The half row shows that there are more.
            .frame(
                height: min(CGFloat(rows.count), 7.5) * Self.rowHeight + (own.isEmpty ? 0 : Self.separatorHeight)
            )
            .onChange(of: searchText) { if let first = rows.first { proxy.scrollTo(first) } }
            .onChange(of: movedTo) { if let movedTo { proxy.scrollTo(movedTo) } }
        }
    }

    private func button(for row: TimeZoneList.Row) -> some View {
        let isSelected = row.timeZone == selected
        let fill: Color = row == highlighted ? .selectedRow : row == hovered ? .grayFill : .clear
        return Button {
            choose(row)
        } label: {
            HStack(spacing: 6) {
                Text(row.cities.map(\.cityName).joined(separator: "/"))
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .pine : .ink)
                if isSelected {
                    Image(systemName: "checkmark").imageScale(.small).fontWeight(.semibold).foregroundStyle(.pine)
                }
                Spacer(minLength: 0)
                Text(shortOffsetText(row)).font(.subheadline).monospacedDigit().foregroundStyle(.secondaryInk)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .background(fill, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.field)
        .onHover { isInside in
            if isInside { hovered = row } else if hovered == row { hovered = nil }
        }
        .help(row.timeZone.displayIdentifier)
        .accessibilityLabel(spokenText(row))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        let rows = rows
        guard let current = rows.firstIndex(where: { $0 == highlighted }) else { return .ignored }
        movedTo = rows[min(max(current + step, 0), rows.count - 1)]
        return .handled
    }

    private func choose(_ row: TimeZoneList.Row) {
        pick(row.timeZone)
        close()
    }
}
