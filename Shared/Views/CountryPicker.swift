import SwiftUI

/// Shows the chosen countries. Clicking opens the list of all of them below it.
struct CountryPicker: View {
    let chosen: [Country]
    let downloadStates: [String: PublicHolidayService.DownloadState]
    let toggle: (Country) -> Void
    @State private var isChoosing = false

    var body: some View {
        let texts = CountryList.buttonTexts(for: chosen)
        // As wide as its text, up to the width of the menu for video calls.
        ViewThatFits(in: .horizontal) {
            ForEach(texts, id: \.self) { button($0) }
            // Too long, so it is shortened. Without its own width, the text takes the button's margins too.
            button(texts.last ?? "", textWidth: 192).buttonSizing(.flexible).frame(width: 220)
        }
        // A click while the list is open already closes it. The button would open it again.
        .allowsHitTesting(!isChoosing)
        .frame(maxWidth: 220, alignment: .trailing)
        // A popover, because the list reaches past the bottom of the window. It points at a fixed place, so that it
        // doesn't move when a choice changes the button's width.
        .popover(
            isPresented: $isChoosing, attachmentAnchor: .point(UnitPoint(x: 0.82, y: 1)), arrowEdge: .bottom
        ) {
            CountryChoices(
                chosen: chosen, downloadStates: downloadStates, toggle: toggle, close: { isChoosing = false })
        }
    }

    /// Looks like the menu for video calls.
    private func button(_ text: String, textWidth: CGFloat? = nil) -> some View {
        Button {
            isChoosing.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(text)
                    .lineLimit(1)
                    // Shortens a long name instead of "and 2 more".
                    .truncationMode(chosen.count > 1 ? .middle : .tail)
                Image(systemName: "chevron.up.chevron.down").fontWeight(.medium).padding(.trailing, -4)
            }
            .frame(width: textWidth, alignment: .trailing)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 9))
        .accessibilityLabel("Show holidays in")
        .accessibilityValue(chosen.isEmpty ? "None" : chosen.map(\.name).formatted())
    }
}

/// A search field, and a row for each country found.
struct CountryChoices: View {
    let chosen: [Country]
    let downloadStates: [String: PublicHolidayService.DownloadState]
    let toggle: (Country) -> Void
    let close: () -> Void
    @State private var searchText: String
    /// The countries under "Chosen". Kept until the search text changes, so the rows stay in place while you click.
    @State private var listedAsChosen: [Country]
    /// Return clears the search before the new choice arrives here, so `listedAsChosen` then has to follow it.
    @State private var awaitsChoice = false
    /// The one reached with the arrow keys.
    @State private var movedTo: Country?
    @State private var hovered: Country?
    @FocusState private var isSearchFieldFocused: Bool

    private static let rowHeight: CGFloat = 28

    init(
        chosen: [Country], downloadStates: [String: PublicHolidayService.DownloadState], searchText: String = "",
        toggle: @escaping (Country) -> Void, close: @escaping () -> Void
    ) {
        self.chosen = chosen
        self.downloadStates = downloadStates
        self.toggle = toggle
        self.close = close
        _searchText = State(initialValue: searchText)
        _listedAsChosen = State(initialValue: chosen)
    }

    private var list: CountryList { CountryList(chosen: listedAsChosen, searchText: searchText) }

    var body: some View {
        let list = list
        VStack(spacing: 0) {
            searchField.padding(8)
            if list.countries.isEmpty {
                Text("No country called “\(searchText.trimmingCharacters(in: .whitespaces))”")
                    .foregroundStyle(.heading)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                Spacer(minLength: 0)
            } else {
                rows(list)
            }
        }
        .font(.body)
        .foregroundStyle(.ink)
        // Just wide enough for the longest name, Falkland Islands (Islas Malvinas).
        .frame(width: 258, height: 330)
        .background(.popupBackground)
        .tint(.pine)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Countries")
        .onAppear { isSearchFieldFocused = true }
        .onChange(of: searchText) { search() }
        .onChange(of: chosen) {
            guard awaitsChoice else { return }
            awaitsChoice = false
            listedAsChosen = chosen
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").imageScale(.small).foregroundStyle(.secondaryInk)
            TextField(
                "Search countries", text: $searchText,
                prompt: Text("Search countries").foregroundStyle(.secondaryInk)
            )
            .textFieldStyle(.plain)
            .focused($isSearchFieldFocused)
            .onSubmit(toggleHighlighted)
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.escape) {
                if searchText.isEmpty { close() } else { searchText = "" }
                return .handled
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .background(.grayFill, in: .rect(cornerRadius: 8, style: .continuous))
    }

    /// The one reached with the arrow keys, or else the best match.
    private func highlighted(in list: CountryList) -> Country? {
        movedTo ?? (list.isSearching ? list.countries.first : nil)
    }

    private func rows(_ list: CountryList) -> some View {
        let highlighted = highlighted(in: list)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(list.sections, id: \.heading) { section in
                        if let heading = section.heading {
                            Text(heading)
                                .font(.callout)
                                .foregroundStyle(.secondaryInk)
                                .padding(.leading, 34)
                                .frame(height: Self.rowHeight)
                                .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(section.countries) { button(for: $0, isHighlighted: $0 == highlighted) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            // A new list starts at the top. SwiftUI also stops updating a row that moves to the other section.
            .id([searchText] + listedAsChosen.map(\.code))
            .onChange(of: movedTo) { if let movedTo { proxy.scrollTo(movedTo.id) } }
        }
    }

    private func button(for country: Country, isHighlighted: Bool) -> some View {
        let isChosen = chosen.contains(country)
        let state = downloadStates[country.code]
        let fill: Color = isHighlighted ? .selectedRow : country == hovered ? .grayFill : .clear
        return Button {
            toggle(country)
        } label: {
            HStack(spacing: 0) {
                Image(systemName: "checkmark")
                    .imageScale(.small)
                    .fontWeight(.semibold)
                    .foregroundStyle(.pine)
                    .opacity(isChosen ? 1 : 0)
                    .frame(width: 24, alignment: .leading)
                Text(country.name)
                Spacer(minLength: 8)
                if let state {
                    if state.showsProgress {
                        DownloadingLabel()
                    } else {
                        Text("Couldn’t download").font(.callout).foregroundStyle(.problemText).fixedSize()
                    }
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .background(fill, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.field)
        .onHover { isInside in
            if isInside { hovered = country } else if hovered == country { hovered = nil }
        }
        .accessibilityLabel(country.name)
        .accessibilityValue(state.map { $0.showsProgress ? "Downloading" : "Couldn’t download" } ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func search() {
        listedAsChosen = chosen
        movedTo = nil
        let list = list
        guard list.isSearching else { return }
        let count = list.countries.count
        // The keyboard stays in the field, so VoiceOver wouldn't notice the results.
        announce(
            (["\(count) \(count == 1 ? "result" : "results")"] + [list.countries.first?.name].compactMap(\.self))
                .formatted())
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        let list = list
        let countries = list.countries
        guard !countries.isEmpty else { return .ignored }
        // Without a highlight, either arrow starts at the first country.
        let current = highlighted(in: list).flatMap(countries.firstIndex) ?? -1
        let country = countries[min(max(current + step, 0), countries.count - 1)]
        movedTo = country
        announce(spokenText(country, isChosen: chosen.contains(country)))
        return .handled
    }

    /// Clears the search, so the next country can be typed at once.
    private func toggleHighlighted() {
        let list = list
        guard let highlighted = highlighted(in: list) else { return }
        announce(spokenText(highlighted, isChosen: !chosen.contains(highlighted)))
        awaitsChoice = list.isSearching
        toggle(highlighted)
        searchText = ""
    }

    private func spokenText(_ country: Country, isChosen: Bool) -> String {
        "\(country.name), \(isChosen ? "selected" : "not selected")"
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}

struct DownloadingLabel: View {
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text("Downloading…").font(.callout).foregroundStyle(.secondaryInk)
        }
        .fixedSize()
    }
}
