/// Which events the list shows. The cases are in the order of their buttons.
enum EventFilter: CaseIterable {
    case all
    case meetings
    case otherEvents
    case birthdays

    func includes(_ event: CalendarEvent) -> Bool {
        let kind = event.kind ?? .meeting
        return switch self {
        case .all: true
        case .meetings: kind == .meeting
        case .otherEvents: kind == .other
        case .birthdays: kind == .birthday
        }
    }

    /// The header above the list.
    var title: String {
        switch self {
        case .all: "All Events"
        case .meetings: "Meetings"
        case .otherEvents: "Other Events"
        case .birthdays: "Birthdays"
        }
    }

    /// On the selected button.
    var label: String { self == .all ? "All" : title }

    /// Each also has a filled version.
    var systemImageName: String {
        switch self {
        case .all: "tray.full"
        case .meetings: "video"
        case .otherEvents: "clock"
        case .birthdays: "gift"
        }
    }

    var emptyTitle: String {
        switch self {
        case .all: "No events"
        case .meetings: "No meetings"
        case .otherEvents: "No other events"
        case .birthdays: "No birthdays"
        }
    }

    var emptyText: String {
        switch self {
        case .meetings: "Meetings you create or are\ninvited to appear here."
        case .all, .otherEvents, .birthdays: "They appear here when\nthey’re in your calendar."
        }
    }
}
