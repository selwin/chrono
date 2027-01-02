import SwiftUI

/// The upcoming public holidays, drawn from what `HolidaysView` loads, so previews can show every state. Nothing in the
/// list can be selected.
struct HolidaysScreen: View {
    let holidays: [PublicHoliday]
    /// The chosen ones.
    let countries: [Country]
    let now: Date
    var downloadStates: [String: PublicHolidayService.DownloadState] = [:]
    var isDownloading = false
    var chooseCountries: () -> Void = {}
    var tryAgain: () -> Void = {}
    /// Whether the list takes the arrow keys when it appears.
    var takesFocus = true
    @FocusState private var isListFocused: Bool
    @Environment(\.timeZone) private var timeZone

    private static let rowHeight: CGFloat = 34

    var body: some View {
        let today = PlainDay.text(for: now, in: timeZone)
        let list = HolidayList(
            holidays, in: countries, today: today, downloadStates: downloadStates, isDownloading: isDownloading)
        VStack(spacing: 0) {
            SectionTitle(text: AppSection.holidays.title) {}
            if let holiday = list.upNext {
                upNextCard(holiday, today: today)
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
            }
            content(list)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func upNextCard(_ holiday: HolidayList.Row, today: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(holiday.upNextText(today: today)).font(.callout).foregroundStyle(.secondaryInk)
            Text(holiday.title).font(.title2.bold())
            Text(holiday.dateText()).font(.body.weight(.semibold))
        }
        .foregroundStyle(.ink)
        .lineLimit(1)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .upNextCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func content(_ list: HolidayList) -> some View {
        switch list.status {
        case .holidays: months(list)
        case .noCountries:
            emptyState("No holidays", "Choose a country to\nsee its public holidays.") {
                Button("Choose countries", action: chooseCountries)
            }
        case .starting: EmptyView()
        case .downloading: spinner.frame(maxHeight: .infinity)
        case .failed(let isRetrying):
            emptyState("Couldn’t load holidays", "chrono tries again when\nyou’re back online.") {
                if isRetrying {
                    spinner
                } else {
                    Button("Try again", action: tryAgain)
                        // Not dimmed, because that would flicker during a quick attempt.
                        .buttonStyle(TintedButtonStyle(isDimmedWhenDisabled: false))
                        .disabled(downloadStates.values.contains(.retrying))
                }
            }
        case .noneLeft:
            emptyState("No holidays", "They appear here once\nthe dates are announced.") {}
        }
    }

    private func months(_ list: HolidayList) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(list.months) { month in
                    VStack(alignment: .leading, spacing: 0) {
                        ListHeading(text: month.heading())
                        ForEach(month.rows, content: row)
                    }
                    // The same as between the days in Events.
                    .padding(.bottom, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
        // Takes the arrow keys, which only scroll, so it needs no focus ring.
        .focusable()
        .focused($isListFocused)
        .focusEffectDisabled()
        // Outside the focus, or it wouldn't get the keys.
        .modifier(KeyboardScrolling(lineHeight: Self.rowHeight))
        .onAppear { if takesFocus { isListFocused = true } }
    }

    private func row(_ holiday: HolidayList.Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(holiday.dayText()).monospacedDigit().frame(width: 62, alignment: .leading)
            Text(holiday.title).frame(maxWidth: .infinity, alignment: .leading)
            if let text = holiday.countryText(chosenCount: countries.count) {
                Text(text).font(.callout).foregroundStyle(.secondaryInk)
                    .layoutPriority(1)
                    .help(holiday.countries.count > 1 ? holiday.countryNames : "")
            }
        }
        .font(.body)
        .foregroundStyle(.ink)
        .lineLimit(1)
        .frame(height: Self.rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(holiday.spokenText(chosenCount: countries.count))
    }

    private var spinner: some View {
        ProgressView().controlSize(.small).frame(height: 28).accessibilityLabel("Downloading holidays")
    }

    private func emptyState(_ title: String, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(.ink)
            Text(text).font(.body).foregroundStyle(.heading).multilineTextAlignment(.center)
            action()
                .font(.body.weight(.medium))
                .buttonStyle(.tinted)
                .padding(.top, 10)
        }
        .padding(.top, 150)
    }
}

/// Scrolls with the arrow keys, Page Up, Page Down, Home and End, which a focused `ScrollView` doesn't do by itself.
private struct KeyboardScrolling: ViewModifier {
    let lineHeight: CGFloat
    @State private var position = ScrollPosition()
    @State private var geometry: ScrollGeometry?

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollGeometry.self, of: \.self) { geometry = $1 }
            .onKeyPress(
                keys: [.upArrow, .downArrow, .pageUp, .pageDown, .home, .end], phases: [.down, .repeat]
            ) { press in
                guard let geometry else { return .ignored }
                // Keeps one line in view, to show where you were.
                let page = geometry.containerSize.height - lineHeight
                switch press.key {
                case .upArrow: scroll(by: -lineHeight, in: geometry)
                case .downArrow: scroll(by: lineHeight, in: geometry)
                case .pageUp: scroll(by: -page, in: geometry)
                case .pageDown: scroll(by: page, in: geometry)
                case .home: position.scrollTo(edge: .top)
                default: position.scrollTo(edge: .bottom)
                }
                return .handled
            }
    }

    private func scroll(by distance: CGFloat, in geometry: ScrollGeometry) {
        let end = max(geometry.contentSize.height - geometry.containerSize.height, 0)
        position.scrollTo(y: min(max(geometry.contentOffset.y + distance, 0), end))
    }
}
