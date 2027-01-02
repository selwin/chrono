/// What the window shows. The cases are in the order of their icons.
enum AppSection: CaseIterable {
    case events
    case holidays

    var title: String {
        switch self {
        case .events: "Events"
        case .holidays: "Holidays"
        }
    }

    func systemImageName(isSelected: Bool) -> String {
        switch self {
        // Has no filled version.
        case .events: "list.bullet"
        case .holidays: isSelected ? "flag.fill" : "flag"
        }
    }
}
